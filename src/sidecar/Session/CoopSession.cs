using DeltaCoop.Sidecar.Protocol;
using DeltaCoop.Sidecar.Transport;

namespace DeltaCoop.Sidecar.Session;

public enum Role { Host, Client }

public sealed class SessionConfig
{
    public double StateSendHz = 20;          // position snapshots per second
    public double PingHz = 2;                 // RTT probes per second
    public double TimeoutSeconds = 5.0;       // mark a peer offline after this silence
    public double HelloRetrySeconds = 0.5;    // client re-sends HELLO this often until welcomed
    public double InterpolationDelaySeconds = 0.10;
}

/// <summary>A remote participant as seen locally (for rendering).</summary>
public sealed class RemotePlayer
{
    public byte Id;
    public bool Online;
    public double LastRecvTime;
    public readonly SnapshotInterpolator Interp;
    public int SnapshotsReceived;
    public RemotePlayer(byte id, double interpDelay) { Id = id; Interp = new SnapshotInterpolator(interpDelay); }
}

/// <summary>
/// The multiplayer session: a star of up to 4 players around one host.
///
/// Responsibilities (gameplay-agnostic — it never interprets game state):
///  - handshake + stable player ids (idempotent by client token, reconnect-safe);
///  - liveness (ping/pong RTT, timeout);
///  - the host-authoritative <see cref="LobbyModel"/> (character slots, ready, start);
///  - unreliable player-state relay with interpolation buffers;
///  - reliable ordered and unreliable OPAQUE game messages routed between players
///    (target: everyone else, the host, or one player). All gameplay synchronisation
///    is built on these in the game's own script layer.
/// </summary>
public sealed class CoopSession
{
    public const byte TargetOthers = 0, TargetHost = 255;
    public const byte HostPid = 1;

    private sealed class Peer
    {
        public ulong Key; public byte Pid; public ulong Token; public string Name = "";
        public bool Online = true; public double LastRecv;
        public ReliableChannel Rel = new();
        public bool VersionWarned;
    }

    private readonly ITransport _transport;
    private readonly SessionConfig _cfg;
    private readonly Func<double> _now;
    private readonly ulong _localToken;
    private readonly string _localName;

    public Role Role { get; }
    public byte LocalId { get; private set; }
    public bool Connected { get; private set; }          // host: always; client: welcomed and host alive
    public bool HostLost { get; private set; }           // client: the host timed out / said bye
    public DisconnectReason RejectReason { get; private set; }
    public double RttMs { get; private set; } = -1;
    public LobbyModel Lobby { get; private set; } = new();

    private readonly Dictionary<ulong, Peer> _peers = new();        // host: clients; client: just the host
    private readonly Dictionary<ulong, byte> _pidByToken = new();   // host: stable ids across reconnects
    private readonly Dictionary<byte, RemotePlayer> _remotes = new();
    private readonly HashSet<ulong> _versionWarned = new();
    private ulong _hostKey; private bool _hasHostKey;
    private byte _nextPid = 2;
    private ushort _seq;
    private PlayerState _localState; private bool _hasLocalState;
    private double _lastStateSend, _lastPing, _lastHello = -99;
    private bool _lobbyDirty;

    public int PacketsSent { get; private set; }
    public int PacketsReceived { get; private set; }
    public int PacketsRejected { get; private set; }
    public int Retransmits { get { int n = 0; foreach (var p in _peers.Values) n += p.Rel.Retransmits; return n; } }
    /// <summary>The transport key of the DIRECT link to player `pid` (the host's clients; a client's host), if any.</summary>
    public bool TryGetDirectKey(byte pid, out ulong key)
    {
        foreach (var p in _peers.Values) if (p.Pid == pid && p.Online) { key = p.Key; return true; }
        key = 0; return false;
    }

    public Action<string>? OnLog;
    public Action<byte>? OnPeerJoined;                    // a player became online (also on reconnect)
    public Action<byte, DisconnectReason>? OnPeerLeft;
    public Action? OnLobbyChanged;
    public Action<byte, byte[]>? OnGameMsg;               // (fromPid, payload)

    public CoopSession(Role role, ITransport transport, SessionConfig cfg, Func<double> nowSeconds, ulong localToken = 0, string localName = "")
    {
        Role = role; _transport = transport; _cfg = cfg; _now = nowSeconds;
        _localName = localName ?? "";
        _localToken = localToken != 0 ? localToken : unchecked((ulong)Random.Shared.NextInt64() | 1UL);
        if (role == Role.Host)
        {
            LocalId = HostPid; Connected = true;
            Lobby.AddOrRevive(HostPid, _localName);
        }
    }

    public IReadOnlyDictionary<byte, RemotePlayer> Remotes => _remotes;
    public string LocalName => _localName;

    /// <summary>Client: set the host's transport address and begin the handshake.</summary>
    public void ConnectTo(ulong hostKey)
    {
        if (Role != Role.Client) return;
        _hostKey = hostKey; _hasHostKey = true; HostLost = false;
        Log("client: connecting to host");
    }

    public void SubmitLocalState(in PlayerState s) { _localState = s; _hasLocalState = true; }

    public bool TryGetRemoteRender(byte id, out PlayerState s, out bool online)
    {
        s = default; online = false;
        if (!_remotes.TryGetValue(id, out var r)) return false;
        s = r.Interp.Sample(_now(), out bool has, out _);
        online = r.Online;
        return has;
    }

    // ------------------------------------------------------------------ lobby requests

    public void PickCharacter(byte c)
    {
        if (Role == Role.Host) { if (Lobby.Pick(LocalId, c)) _lobbyDirty = true; }
        else SendRelToHost(RelType.LobbyReq, w => { w.U8(1); w.U8(c); });
    }

    public void SetReady(bool ready)
    {
        if (Role == Role.Host) { if (Lobby.SetReady(LocalId, ready)) _lobbyDirty = true; }
        else SendRelToHost(RelType.LobbyReq, w => { w.U8(2); w.U8(ready ? (byte)1 : (byte)0); });
    }

    /// <summary>Host only: chapter, save and permissions for the session.
    /// perm: bit0 = Kris manages unowned characters, bits1+ = <see cref="LobbyModel.Options"/>.
    /// The permission/option bits may change during a running session; the rest only before the start.</summary>
    public void SetConfig(byte chapter, sbyte saveSlot, string saveLabel, byte charMask, byte partyMask, byte perm)
    {
        if (Role != Role.Host) return;
        Lobby.KrisCanEquip = (perm & 1) != 0; Lobby.Options = (byte)(perm >> 1);
        _lobbyDirty = true;
        if (Lobby.Started) return;
        Lobby.Chapter = chapter; Lobby.SaveSlot = saveSlot; Lobby.SaveLabel = saveLabel ?? "";
        Lobby.CharMask = charMask; Lobby.PartyMask = partyMask;
        Lobby.RevalidatePicks();
        _lobbyDirty = true;
    }

    /// <summary>Host only. Returns "" on success, otherwise the reason it cannot start.</summary>
    public string Start()
    {
        if (Role != Role.Host) return "only the host can start";
        string why = Lobby.StartBlocker(LocalId);
        if (why.Length > 0) return why;
        Lobby.Started = true; Lobby.StartNonce++;
        _lobbyDirty = true;
        Log("host: game STARTED");
        return "";
    }

    /// <summary>Host only: back to the lobby (e.g. everyone returned to chapter select).</summary>
    public void Unstart()
    {
        if (Role != Role.Host || !Lobby.Started) return;
        Lobby.Started = false;
        foreach (var m in Lobby.Members.ToArray()) { m.Ready = false; if (!m.Online) Lobby.Members.Remove(m); }
        _lobbyDirty = true;
    }

    // ------------------------------------------------------------------ game messages

    /// <summary>Send an opaque game message. target: 0 = all other players, 255 = host, else a pid.</summary>
    public void SendGameMsg(bool reliable, byte target, ReadOnlySpan<byte> payload)
    {
        if (LocalId == 0) return;
        Route(reliable, target, LocalId, payload.ToArray(), arrivedFrom: null);
    }

    // Deliver locally and/or forward, depending on our role and the target.
    private void Route(bool reliable, byte target, byte fromPid, byte[] payload, Peer? arrivedFrom)
    {
        if (Role == Role.Client)
        {
            if (arrivedFrom is not null) { OnGameMsg?.Invoke(fromPid, payload); return; }   // host -> us
            SendGame(HostPeer(), reliable, target, fromPid, payload);                        // us -> host (it routes)
            return;
        }
        // Host: we are both an endpoint and the router.
        bool toHost = target == TargetHost || target == HostPid;
        if (target == TargetOthers)
        {
            foreach (var p in _peers.Values)
                if (p.Online && p.Pid != fromPid) SendGame(p, reliable, target, fromPid, payload);
            if (fromPid != HostPid) OnGameMsg?.Invoke(fromPid, payload);
        }
        else if (toHost)
        {
            if (fromPid != HostPid) OnGameMsg?.Invoke(fromPid, payload);
        }
        else
        {
            foreach (var p in _peers.Values)
                if (p.Online && p.Pid == target) SendGame(p, reliable, target, fromPid, payload);
        }
    }

    private void SendGame(Peer? p, bool reliable, byte target, byte fromPid, byte[] payload)
    {
        if (p is null) return;
        if (reliable)
        {
            var w = new ByteWriter(payload.Length + 2); w.U8(target); w.U8(fromPid); w.Bytes(payload);
            p.Rel.Enqueue((byte)RelType.GameMsg, w.ToArray());
        }
        else SendRaw(p.Key, MsgType.GameMsgU, w => { w.U8(target); w.U8(fromPid); w.Bytes(payload); });
    }

    // ------------------------------------------------------------------ main loop

    public void Update()
    {
        double now = _now();
        DrainInbound(now);

        // Keep knocking until welcomed — also after losing the host, so a returning
        // host (or a healed link) reconnects us into the same player id.
        if (Role == Role.Client && _hasHostKey && !Connected && RejectReason == DisconnectReason.None
            && now - _lastHello >= _cfg.HelloRetrySeconds)
        {
            _lastHello = now;
            SendRaw(_hostKey, MsgType.Hello, w => { w.U64(_localToken); w.Str(_localName); });
        }

        if (Connected && _hasLocalState && now - _lastStateSend >= 1.0 / _cfg.StateSendHz)
        {
            _lastStateSend = now;
            var st = _localState; st.TickStamp = (uint)Math.Round(now * 1000);
            foreach (var p in _peers.Values)
                if (p.Online) SendRaw(p.Key, MsgType.PlayerState, w => { w.U8(LocalId); st.Write(w); });
        }

        if (Connected && now - _lastPing >= 1.0 / _cfg.PingHz)
        {
            _lastPing = now;
            foreach (var p in _peers.Values)
                if (p.Online) SendRaw(p.Key, MsgType.Ping, w => w.U32((uint)Math.Round(now * 1000)));
        }

        if (Role == Role.Host && _lobbyDirty) BroadcastLobby();

        foreach (var p in _peers.Values)
        {
            if (!p.Online) continue;
            if (RttMs > 0) p.Rel.Rto = Math.Clamp(RttMs * 2.5 / 1000.0, 0.12, 1.0);
            var peer = p;
            p.Rel.Flush(now,
                (seq, flags, inner, data) => SendRaw(peer.Key, MsgType.Rel, w => { w.U16(seq); w.U8(flags); w.U8(inner); w.Bytes(data); }),
                seq => SendRaw(peer.Key, MsgType.Ack, w => w.U16(seq)));
        }

        // Liveness.
        foreach (var p in _peers.Values.ToArray())
        {
            if (!p.Online || now - p.LastRecv <= _cfg.TimeoutSeconds) continue;
            Log($"peer P{p.Pid} TIMED OUT (no packet for {_cfg.TimeoutSeconds:F0}s)");
            Drop(p, DisconnectReason.Timeout);
        }
    }

    private void DrainInbound(double now)
    {
        while (_transport.TryReceive(out ulong from, out var data))
        {
            PacketsReceived++;
            if (!Packet.TryReadHeader(data, out var h, out var version, out int off)) { PacketsRejected++; continue; }
            if (version != Wire.ProtocolVersion)
            {
                PacketsRejected++;
                // Log an incompatible peer ONCE (a stale client can otherwise flood the log).
                if (_versionWarned.Add(from))
                {
                    Log($"incompatible peer {from:X}: protocol v{version}, we speak v{Wire.ProtocolVersion} — ignoring its packets (logged once)");
                    if (Role == Role.Host) SendRaw(from, MsgType.Reject, w => w.U8((byte)DisconnectReason.VersionMismatch));
                }
                continue;
            }
            try { Dispatch(from, h, data.AsSpan(off), now); }
            catch (FormatException) { PacketsRejected++; }
        }
    }

    private void Dispatch(ulong from, Header h, ReadOnlySpan<byte> body, double now)
    {
        var r = new ByteReader(body);
        _peers.TryGetValue(from, out var peer);

        if (h.Type == MsgType.Hello)
        {
            if (Role != Role.Host) return;
            ulong token = r.U64(); string name = r.Str();
            if (peer is null || peer.Token != token)
            {
                // New endpoint. Same token => the same player reconnecting (keeps its pid/character).
                if (!_pidByToken.TryGetValue(token, out byte pid))
                {
                    int online = 1; foreach (var q in _peers.Values) if (q.Online) online++;
                    if (online >= LobbyModel.MaxPlayers || (Lobby.Started && !AllowLateJoin))
                    { SendRaw(from, MsgType.Reject, w => w.U8((byte)DisconnectReason.SessionFull)); return; }
                    pid = _nextPid++; _pidByToken[token] = pid;
                }
                foreach (var old in _peers.Values.Where(q => q.Token == token).ToArray()) _peers.Remove(old.Key);
                peer = new Peer { Key = from, Pid = pid, Token = token, Name = name, LastRecv = now };
                _peers[from] = peer;
                Lobby.AddOrRevive(pid, name); _lobbyDirty = true;
                GetRemote(pid, now).Online = true;
                Log($"host: P{pid} '{name}' joined");
                OnPeerJoined?.Invoke(pid);
                // The reliable stream starts fresh for a (re)connected endpoint: send the lobby first.
                SendLobbyTo(peer);
            }
            else if (!peer.Online)
            {
                peer.Online = true; Lobby.AddOrRevive(peer.Pid, name); _lobbyDirty = true;
                GetRemote(peer.Pid, now).Online = true;
                OnPeerJoined?.Invoke(peer.Pid);
            }
            peer.LastRecv = now;
            byte assigned = peer.Pid;
            SendRaw(from, MsgType.Welcome, w => { w.U8(assigned); w.U32((uint)Math.Round(now * 1000)); w.Str(_localName); });
            return;
        }

        if (h.Type == MsgType.Welcome)
        {
            if (Role != Role.Client || !_hasHostKey || from != _hostKey) return;
            byte pid = r.U8(); _ = r.U32(); string hname = r.Str();
            if (!Connected)
            {
                LocalId = pid; Connected = true; HostLost = false;
                _peers[from] = new Peer { Key = from, Pid = HostPid, Name = hname, LastRecv = now };
                GetRemote(HostPid, now).Online = true;
                Log($"client: WELCOME — we are P{pid}, host is '{hname}'");
                OnPeerJoined?.Invoke(HostPid);
            }
            return;
        }

        if (h.Type == MsgType.Reject)
        {
            if (Role != Role.Client || Connected) return;
            var reason = (DisconnectReason)r.U8();
            if (RejectReason != reason) { RejectReason = reason; Log($"REJECTED by host: {reason}"); }
            return;
        }

        if (peer is null || !peer.Online) return;               // everything below needs an established peer
        peer.LastRecv = now;

        switch (h.Type)
        {
            case MsgType.PlayerState:
            {
                byte pid = r.U8();
                var st = PlayerState.Read(ref r);
                if (Role == Role.Host)
                {
                    pid = peer.Pid;                             // never trust the claimed id
                    foreach (var q in _peers.Values)            // relay to the other clients
                        if (q.Online && q != peer) SendRaw(q.Key, MsgType.PlayerState, w => { w.U8(pid); st.Write(w); });
                }
                if (pid == LocalId) break;
                var rp = GetRemote(pid, now);
                rp.LastRecvTime = now; rp.Online = true;
                rp.Interp.Add(now, st); rp.SnapshotsReceived++;
                break;
            }
            case MsgType.Ping: { uint t = r.U32(); SendRaw(from, MsgType.Pong, w => w.U32(t)); break; }
            case MsgType.Pong:
            {
                double rtt = now * 1000 - r.U32();
                RttMs = RttMs < 0 ? rtt : RttMs * 0.8 + rtt * 0.2;
                break;
            }
            case MsgType.Bye:
            {
                var reason = (DisconnectReason)r.U8();
                Log($"P{peer.Pid} said BYE ({reason})");
                Drop(peer, reason);
                break;
            }
            case MsgType.Ack: peer.Rel.OnAck(r.U16()); break;
            case MsgType.Rel:
            {
                ushort seq = r.U16(); byte flags = r.U8(); byte inner = r.U8();
                var data = r.Rest();
                var pr = peer;
                peer.Rel.OnRel(seq, flags, inner, data, (kind, msg) => OnReliable(pr, (RelType)kind, msg));
                break;
            }
            case MsgType.GameMsgU:
            {
                byte target = r.U8(); byte fromPid = r.U8();
                if (Role == Role.Host) fromPid = peer.Pid;
                Route(false, target, fromPid, r.Rest(), peer);
                break;
            }
        }
    }

    private void OnReliable(Peer peer, RelType kind, byte[] msg)
    {
        var r = new ByteReader(msg);
        switch (kind)
        {
            case RelType.LobbyState:
                if (Role != Role.Client) return;
                Lobby = LobbyModel.Read(ref r);
                OnLobbyChanged?.Invoke();
                break;
            case RelType.LobbyReq:
            {
                if (Role != Role.Host) return;
                byte what = r.U8(); byte val = r.U8();
                bool ok = what == 1 ? Lobby.Pick(peer.Pid, val) : what == 2 && Lobby.SetReady(peer.Pid, val != 0);
                // Always answer: on refusal the requester gets the authoritative state back.
                if (ok) _lobbyDirty = true; else SendLobbyTo(peer);
                break;
            }
            case RelType.GameMsg:
            {
                byte target = r.U8(); byte fromPid = r.U8();
                if (Role == Role.Host) fromPid = peer.Pid;
                Route(true, target, fromPid, r.Rest(), peer);
                break;
            }
        }
    }

    /// <summary>Host: allow brand-new players to join after the game started (default: yes).</summary>
    public bool AllowLateJoin = true;

    private void Drop(Peer p, DisconnectReason reason)
    {
        p.Online = false;
        if (_remotes.TryGetValue(p.Pid, out var rp)) rp.Online = false;
        if (Role == Role.Host)
        {
            Lobby.MarkOffline(p.Pid); _lobbyDirty = true;
            _peers.Remove(p.Key);                               // a reconnect starts a fresh reliable stream
        }
        else
        {
            Connected = false; HostLost = true;
            foreach (var x in _remotes.Values) x.Online = false;
            _peers.Clear();
            Log("client: lost the host");
        }
        OnPeerLeft?.Invoke(p.Pid, reason);
    }

    /// <summary>Tell everyone we are leaving (best effort).</summary>
    public void SendBye(DisconnectReason reason)
    {
        foreach (var p in _peers.Values) for (int i = 0; i < 3; i++) SendRaw(p.Key, MsgType.Bye, w => w.U8((byte)reason));
    }

    private void BroadcastLobby()
    {
        _lobbyDirty = false;
        foreach (var p in _peers.Values) if (p.Online) SendLobbyTo(p);
        OnLobbyChanged?.Invoke();
    }

    private void SendLobbyTo(Peer p)
    {
        var w = new ByteWriter(128); Lobby.Write(w);
        p.Rel.Enqueue((byte)RelType.LobbyState, w.ToArray());
    }

    private void SendRelToHost(RelType kind, Action<ByteWriter> body)
    {
        var p = HostPeer(); if (p is null) return;
        var w = new ByteWriter(); body(w);
        p.Rel.Enqueue((byte)kind, w.ToArray());
    }

    private Peer? HostPeer() => Role == Role.Client && _hasHostKey && _peers.TryGetValue(_hostKey, out var p) ? p : null;

    private RemotePlayer GetRemote(byte pid, double now)
    {
        if (!_remotes.TryGetValue(pid, out var rp))
        { rp = new RemotePlayer(pid, _cfg.InterpolationDelaySeconds) { LastRecvTime = now }; _remotes[pid] = rp; }
        return rp;
    }

    private void SendRaw(ulong peerKey, MsgType type, Action<ByteWriter> body)
    {
        _transport.Send(peerKey, Packet.Write(type, LocalId, _seq++, body));
        PacketsSent++;
    }

    private void Log(string m) => OnLog?.Invoke(m);
}
