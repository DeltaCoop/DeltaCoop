using DeltaCoop.Sidecar.Protocol;
using DeltaCoop.Sidecar.Transport;

namespace DeltaCoop.Sidecar.Session;

public enum Role { Host, Client }

public sealed class SessionConfig
{
    public double StateSendHz = 20;          // position snapshots per second
    public double PingHz = 2;                 // RTT probes per second
    public double TimeoutSeconds = 3.0;       // mark remote offline after this silence
    public double InterpolationDelaySeconds = 0.10;
    public byte MaxPlayers = 3;               // PoC uses 2; registry supports 3
}

/// <summary>A remote participant as seen locally.</summary>
public sealed class RemotePlayer
{
    public byte Id;
    public bool Online;
    public bool Ready;            // lobby readiness
    public string Name = "";      // Steam persona name (if known)
    public double LastRecvTime;
    public readonly SnapshotInterpolator Interp;
    public int SnapshotsReceived;
    public RemotePlayer(byte id, double interpDelay) { Id = id; Interp = new SnapshotInterpolator(interpDelay); }
}

/// <summary>
/// Transport-agnostic multiplayer session for the PoC. Owns the player registry,
/// handshake, RTT estimation, outbound local-state cadence, inbound snapshot
/// routing, and timeout-based disconnect detection. Gameplay-agnostic.
/// </summary>
public sealed class NetSession
{
    private readonly ITransport _transport;
    private readonly SessionConfig _cfg;
    private readonly Func<double> _now;        // seconds
    public Role Role { get; }

    public byte LocalId { get; private set; }
    public bool Connected { get; private set; }
    public double RttMs { get; private set; } = -1;
    private double _rttSmoothed = -1;

    private readonly Dictionary<byte, RemotePlayer> _remotes = new();
    private PlayerState _localState;
    private bool _hasLocalState;

    private ushort _seq;
    private double _lastStateSend, _lastPing;
    private byte _nextAssignId = 2;            // host assigns 2, then 3

    // Stable identity of THIS node, sent in HELLO (client) so the host can make the
    // join idempotent. For Steam this is the SteamID; otherwise a random per-process
    // value. Host side: maps a client token -> the id it was first assigned.
    private readonly ulong _localToken;
    private readonly Dictionary<ulong, byte> _idByToken = new();

    // Lobby identity + readiness.
    private readonly string _localName;
    public string LocalName => _localName;
    public bool LocalReady { get; private set; }
    private double _lastReadySend;

    // Diagnostics counters
    public int PacketsSent { get; private set; }
    public int PacketsReceived { get; private set; }
    public int PacketsRejected { get; private set; }

    public Action<string>? OnLog;
    public Action<byte>? OnPeerJoined;
    public Action<byte, DisconnectReason>? OnPeerLeft;

    public NetSession(Role role, ITransport transport, SessionConfig cfg, Func<double> nowSeconds, ulong localToken = 0, string localName = "")
    {
        Role = role; _transport = transport; _cfg = cfg; _now = nowSeconds;
        _localName = localName ?? "";
        // A non-zero stable token identifies the client across retries. 0 => generate one.
        _localToken = localToken != 0 ? localToken : unchecked((ulong)Random.Shared.NextInt64() | 1UL);
        LocalId = role == Role.Host ? (byte)1 : (byte)0; // client id assigned on Welcome
        if (role == Role.Host) { LocalId = 1; Connected = true; }
    }

    public IReadOnlyDictionary<byte, RemotePlayer> Remotes => _remotes;

    /// <summary>Client: begin handshake. Host: no-op (waits for Hello).</summary>
    public void Start()
    {
        if (Role == Role.Client)
        {
            Send(MsgType.Hello, w => { w.U16(Wire.ProtocolVersion); w.U64(_localToken); w.Str(_localName); });
            Log("client: sent HELLO");
        }
        else Log("host: listening for client HELLO");
    }

    /// <summary>Game feeds its latest local player state here each frame.</summary>
    public void SubmitLocalState(in PlayerState s) { _localState = s; _hasLocalState = true; }

    /// <summary>Latest interpolated view of a remote for rendering, if any.</summary>
    public bool TryGetRemoteRender(byte id, out PlayerState s, out bool online)
    {
        s = default; online = false;
        if (!_remotes.TryGetValue(id, out var r)) return false;
        s = r.Interp.Sample(_now(), out bool has, out _);
        online = r.Online;
        return has;
    }

    public void Update()
    {
        double now = _now();
        DrainInbound(now);

        // Outbound cadence
        if (_hasLocalState && (Role == Role.Client ? Connected : _remotes.Count > 0))
        {
            if (now - _lastStateSend >= 1.0 / _cfg.StateSendHz)
            {
                _lastStateSend = now;
                var st = _localState; st.TickStamp = (uint)Math.Round(now * 1000);
                Send(MsgType.PlayerState, w => st.Write(w));
            }
        }

        if (Connected && now - _lastPing >= 1.0 / _cfg.PingHz)
        {
            _lastPing = now;
            Send(MsgType.Ping, w => w.U32((uint)Math.Round(now * 1000)));
        }

        // Re-send readiness every ~1s so it survives packet loss on the unreliable link.
        if (Connected && _remotes.Count > 0 && now - _lastReadySend >= 1.0)
        {
            _lastReadySend = now;
            Send(MsgType.Ready, w => w.U8(LocalReady ? (byte)1 : (byte)0));
        }

        // Timeout detection
        foreach (var r in _remotes.Values)
        {
            if (r.Online && now - r.LastRecvTime > _cfg.TimeoutSeconds)
            {
                r.Online = false;
                Log($"remote {r.Id} TIMED OUT (no packet {_cfg.TimeoutSeconds}s)");
                OnPeerLeft?.Invoke(r.Id, DisconnectReason.Timeout);
            }
        }
    }

    private void DrainInbound(double now)
    {
        while (_transport.TryReceive(out var data))
        {
            PacketsReceived++;
            if (!Packet.TryReadHeader(data, out var h, out var version, out int off))
            { PacketsRejected++; continue; }
            if (version != Wire.ProtocolVersion)
            {
                PacketsRejected++;
                if (h.Type == MsgType.Hello && Role == Role.Host)
                    Send(MsgType.Reject, w => w.U8((byte)DisconnectReason.VersionMismatch));
                Log($"rejected packet: version {version} != {Wire.ProtocolVersion}");
                continue;
            }

            try { Dispatch(h, data.AsSpan(off), now); }
            catch (FormatException) { PacketsRejected++; Log("rejected malformed packet body"); }
        }
    }

    private void Dispatch(Header h, ReadOnlySpan<byte> body, double now)
    {
        var r = new ByteReader(body);
        switch (h.Type)
        {
            case MsgType.Hello:
            {
                if (Role != Role.Host) return;
                _ = r.U16();              // protocol (already checked against header)
                ulong token = r.U64();    // stable client identity
                string cname = r.Str();   // client persona name

                // Idempotent: a repeat HELLO from the same client gets the SAME id.
                if (_idByToken.TryGetValue(token, out byte existing))
                {
                    var rpx = RegisterRemote(existing, now);   // refresh liveness (no new id)
                    if (cname.Length > 0) rpx.Name = cname;
                    Send(MsgType.Welcome, w => { w.U8(existing); w.U32((uint)Math.Round(now * 1000)); w.Str(_localName); });
                    Log($"host: repeat HELLO (token {token:X}) -> re-WELCOME existing player {existing}");
                    break;
                }

                // New client. Capacity is counted by DISTINCT assigned clients (+1 host).
                if (_idByToken.Count + 2 > _cfg.MaxPlayers)
                { Send(MsgType.Reject, w => w.U8((byte)DisconnectReason.SessionFull)); Log($"host: rejected token {token:X} (session full)"); return; }

                byte assigned = _nextAssignId++;
                _idByToken[token] = assigned;
                var rp2 = RegisterRemote(assigned, now);
                if (cname.Length > 0) rp2.Name = cname;
                Send(MsgType.Welcome, w => { w.U8(assigned); w.U32((uint)Math.Round(now * 1000)); w.Str(_localName); });
                Log($"host: accepted client (token {token:X}, name '{cname}') as player {assigned}");
                break;
            }
            case MsgType.Welcome:
            {
                if (Role != Role.Client) return;
                LocalId = r.U8();
                _ = r.U32(); // host clock (clock-sync hook)
                string hname = r.Str();  // host persona name
                Connected = true;
                var host = RegisterRemote(1, now); // the host is player 1
                if (hname.Length > 0) host.Name = hname;
                Log($"client: WELCOME, assigned id {LocalId}, host '{hname}'");
                break;
            }
            case MsgType.Reject:
            {
                var reason = (DisconnectReason)r.U8();
                Connected = false;
                Log($"REJECTED by host: {reason}");
                break;
            }
            case MsgType.PlayerState:
            {
                var st = PlayerState.Read(ref r);
                var rp = GetOrAdd(h.SenderId, now);
                rp.LastRecvTime = now;
                if (!rp.Online) { rp.Online = true; OnPeerJoined?.Invoke(rp.Id); }
                rp.Interp.Add(now, st);
                rp.SnapshotsReceived++;
                break;
            }
            case MsgType.Ping:
            {
                uint t = r.U32();
                Send(MsgType.Pong, w => w.U32(t));
                var rp = GetOrAdd(h.SenderId, now); rp.LastRecvTime = now;
                break;
            }
            case MsgType.Pong:
            {
                uint echoed = r.U32();
                double rtt = now * 1000 - echoed;
                _rttSmoothed = _rttSmoothed < 0 ? rtt : _rttSmoothed * 0.8 + rtt * 0.2;
                RttMs = _rttSmoothed;
                var rp = GetOrAdd(h.SenderId, now); rp.LastRecvTime = now;
                break;
            }
            case MsgType.Ready:
            {
                bool ready = r.U8() != 0;
                var rp = GetOrAdd(h.SenderId, now); rp.LastRecvTime = now; rp.Ready = ready;
                Log($"remote {h.SenderId} ready={ready}");
                break;
            }
            case MsgType.Bye:
            {
                var reason = (DisconnectReason)r.U8();
                if (_remotes.TryGetValue(h.SenderId, out var rp) && rp.Online)
                { rp.Online = false; Log($"remote {h.SenderId} said BYE ({reason})"); OnPeerLeft?.Invoke(h.SenderId, reason); }
                break;
            }
        }
    }

    public void SendBye(DisconnectReason reason) => Send(MsgType.Bye, w => w.U8((byte)reason));

    /// <summary>Set local lobby readiness and notify the peer (resent periodically too).</summary>
    public void SetLocalReady(bool ready)
    {
        LocalReady = ready;
        Send(MsgType.Ready, w => w.U8(ready ? (byte)1 : (byte)0));
    }

    private RemotePlayer RegisterRemote(byte id, double now)
    {
        var rp = GetOrAdd(id, now);
        if (!rp.Online) { rp.Online = true; rp.LastRecvTime = now; OnPeerJoined?.Invoke(id); }
        return rp;
    }

    private RemotePlayer GetOrAdd(byte id, double now)
    {
        if (!_remotes.TryGetValue(id, out var rp))
        { rp = new RemotePlayer(id, _cfg.InterpolationDelaySeconds) { LastRecvTime = now }; _remotes[id] = rp; }
        return rp;
    }

    private void Send(MsgType type, Action<ByteWriter> body)
    {
        var bytes = Packet.Write(type, LocalId, _seq++, body);
        _transport.Send(bytes);
        PacketsSent++;
    }

    private void Log(string m) => OnLog?.Invoke(m);
}
