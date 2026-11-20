using DeltaCoop.Sidecar.Diagnostics;
using DeltaCoop.Sidecar.GameLink;
using DeltaCoop.Sidecar.Protocol;
using DeltaCoop.Sidecar.Session;
using DeltaCoop.Sidecar.Steam;

namespace DeltaCoop.Sidecar.Runtime;

/// <summary>
/// The sidecar's service loop. It owns nothing gameplay-related: it turns game
/// commands (create/join lobby, pick a character, ready, start, send a message)
/// into session calls and pushes session state (lobby, remote players, messages)
/// back to the game. The same loop serves the Steam and the UDP backends, and it
/// keeps running across the launcher -> chapter switch.
/// </summary>
public sealed class CoopRuntime
{
    private readonly ILobbyBackend _backend;
    private readonly GameBridge _bridge;
    private readonly Log _log;
    private readonly SessionConfig _cfg = new();
    private readonly System.Diagnostics.Stopwatch _sw = System.Diagnostics.Stopwatch.StartNew();

    private CoopSession? _session;
    private Role? _role;
    private string _status = "";
    private byte _welcomedPid;
    private int _seenHello;
    private double _lastUpsert, _lastLobbyPush, _lastFriendsPush, _lastDiagPush;
    private bool _lobbyPushDue = true, _gameSeen;
    private int _stateLogged;
    private byte _lastPhase = 255;

    public CoopRuntime(ILobbyBackend backend, GameBridge bridge, Log log) { _backend = backend; _bridge = bridge; _log = log; }

    private double Now => _sw.Elapsed.TotalSeconds;

    public void RunForever()
    {
        Console.CancelKeyPress += (_, e) => { e.Cancel = true; _session?.SendBye(DisconnectReason.UserQuit); Environment.Exit(0); };
        _log.Info($"running ({_backend.Kind} backend) as '{_backend.LocalName}'. Waiting for the game. Ctrl+C to quit.");
        while (true) { Tick(); Thread.Sleep(1); }
    }

    public void Tick()
    {
        double t = Now;
        _backend.Tick();

        bool gotState = _bridge.Pump();
        if (!_gameSeen && _bridge.GameConnected) { _gameSeen = true; _log.Info("game connected"); }
        if (_bridge.HelloCount != _seenHello)
        {
            // A (new) game context announced itself: launcher, or a chapter after game_change.
            _seenHello = _bridge.HelloCount; _welcomedPid = 0; _lobbyPushDue = true; _stateLogged = 0;
            _log.Info($"game context: {(_bridge.GameContext == 0 ? "launcher" : "chapter " + _bridge.GameChapter)}");
            _bridge.SendPrefs(Prefs.Load());
            if (_session != null) foreach (var kv in _session.Remotes) if (kv.Value.Online) _bridge.SendPeerEvent(kv.Key, true);
        }
        if (gotState && _bridge.HasLocal)
        {
            _session?.SubmitLocalState(_bridge.LatestLocal);
            if (_stateLogged < 3)
            {
                _stateLogged++; var s = _bridge.LatestLocal;
                _log.Info($"game state #{_stateLogged}: pos=({s.X:F0},{s.Y:F0}) room={s.RoomId} scale=({s.XScale:0.#},{s.YScale:0.#})");
            }
        }

        while (_bridge.Commands.Count > 0) Handle(_bridge.Commands.Dequeue());

        // An accepted Steam invite joins that lobby (only when we are not in one).
        if (_role is null) { string inv = _backend.TakePendingInvite(); if (inv.Length > 0) BeginJoin(inv, "invite"); }

        // Create the session once the backend is ready for our role.
        if (_role is not null && _session is null)
        {
            if (_backend.Failed) { _status = _role == Role.Host ? "could not create the lobby" : "could not join that lobby"; _log.Warn(_status); LeaveInternal(keepStatus: true); }
            else if (_backend.Ready)
            {
                _session = new CoopSession(_role.Value, _backend.Transport, _cfg, () => Now, _backend.LocalToken, _backend.LocalName);
                Wire(_session);
                if (_role == Role.Client) _session.ConnectTo(_backend.HostKey);
                _log.Info(_role == Role.Host ? $"hosting; lobby id {_backend.LobbyId}" : "joining; handshake started");
                _lobbyPushDue = true;
            }
        }

        if (_session != null)
        {
            _session.Update();
            if (_session.Role == Role.Client && _session.RejectReason != DisconnectReason.None)
            {
                _status = _session.RejectReason == DisconnectReason.VersionMismatch
                    ? "host runs a different DeltaCoop version" : "lobby is full";
                LeaveInternal(keepStatus: true);
            }
        }

        if (_session != null && _session.LocalId != 0 && _welcomedPid != _session.LocalId && _bridge.GameConnected)
        { _welcomedPid = _session.LocalId; _bridge.SendWelcome(_welcomedPid); _log.Info($"told the game it is P{_welcomedPid}"); }

        if (_session != null && t - _lastUpsert >= 1.0 / 60.0)
        {
            _lastUpsert = t;
            foreach (var kv in _session.Remotes)
                if (_session.TryGetRemoteRender(kv.Key, out var st, out bool online))
                    _bridge.SendUpsert(kv.Key, online, st);
        }

        byte phase = Phase();
        if (phase != _lastPhase) { _lastPhase = phase; _lobbyPushDue = true; }
        if (_bridge.GameConnected && (_lobbyPushDue || t - _lastLobbyPush >= 0.5))
        {
            _lobbyPushDue = false; _lastLobbyPush = t;
            byte roleb = _role is null ? (byte)0 : (_role == Role.Host ? (byte)1 : (byte)2);
            var lobby = _session?.Lobby ?? new LobbyModel();
            _bridge.SendLobby(_backend.LobbyId, roleb, phase, _session?.LocalId ?? 0, _status, _backend.Kind, lobby);
        }

        if (_role == Role.Host && _bridge.GameConnected && _bridge.GameContext == 0 && t - _lastFriendsPush >= 2.0)
        { _lastFriendsPush = t; _bridge.SendFriends(_backend.Friends()); }

        // the in-game debug overlay (F3): measured values only
        if (_bridge.GameConnected && t - _lastDiagPush >= 1.0)
        {
            _lastDiagPush = t;
            var peers = new List<(byte, string)>();
            if (_session != null)
                foreach (var kv in _session.Remotes)
                    peers.Add((kv.Key, !kv.Value.Online ? "offline"
                        : _session.TryGetDirectKey(kv.Key, out var key) ? _backend.PeerLink(key) : "through the host"));
            int rtt = _session is null || _session.RttMs < 0 ? -1 : (int)Math.Round(_session.RttMs);
            _bridge.SendDiag(rtt, _backend.Kind, _backend.LocalIdText, peers);
        }
    }

    // 0 idle, 1 creating, 2 hosting, 3 joining, 4 connected (client), 5 host lost
    private byte Phase()
    {
        if (_role is null) return 0;
        if (_role == Role.Host) return _session is null ? (byte)1 : (byte)2;
        if (_session is null) return 3;
        if (_session.HostLost) return 5;
        return _session.Connected ? (byte)4 : (byte)3;
    }

    private void Handle(GameBridge.Command c)
    {
        switch (c.Op)
        {
            case GameBridge.GCreate:
                if (_role is not null) break;
                _role = Role.Host; _status = ""; _backend.Host(); _log.Info("game: CREATE lobby");
                break;
            case GameBridge.GJoin: BeginJoin(c.Text, "game"); break;
            case GameBridge.GLeave: if (_role is not null) { _log.Info("game: LEAVE lobby"); LeaveInternal(keepStatus: false); } break;
            case GameBridge.GPickChar: _session?.PickCharacter(c.A); _lobbyPushDue = true; break;
            case GameBridge.GReady: _session?.SetReady(c.A != 0); _lobbyPushDue = true; break;
            case GameBridge.GConfig:
                _session?.SetConfig(c.A, unchecked((sbyte)c.B), c.Text, c.C, c.D, c.E); _lobbyPushDue = true;
                break;
            case GameBridge.GStart:
                if (_session is null) break;
                _status = _session.Start();
                if (_status.Length > 0) _log.Info("start refused: " + _status);
                _lobbyPushDue = true;
                break;
            case GameBridge.GUnstart: _session?.Unstart(); _lobbyPushDue = true; break;
            case GameBridge.GInvite:
                if (_role == Role.Host) _backend.Invite(c.Text);
                break;
            case GameBridge.GMsg: _session?.SendGameMsg(c.A != 0, c.B, c.Data); break;
            case GameBridge.GPrefs: Prefs.Save(c.Text, _log); break;
            case GameBridge.GLog: _log.Info("[game] " + c.Text); break;
        }
    }

    private void BeginJoin(string lobbyId, string source)
    {
        if (_role is not null || lobbyId.Trim().Length == 0) return;
        _role = Role.Client; _status = "";
        _backend.Join(lobbyId);
        _log.Info($"{source}: JOIN lobby {lobbyId.Trim()}");
    }

    private void LeaveInternal(bool keepStatus)
    {
        if (_session != null)
        {
            _session.SendBye(DisconnectReason.UserQuit);
            foreach (var pid in _session.Remotes.Keys) _bridge.SendRemove(pid);
        }
        _backend.Leave();
        _session = null; _role = null; _welcomedPid = 0; _lobbyPushDue = true;
        if (!keepStatus) _status = "";
    }

    private void Wire(CoopSession s)
    {
        s.OnLog = m => _log.Info(m);
        s.OnLobbyChanged = () => _lobbyPushDue = true;
        s.OnPeerJoined = id => { _bridge.SendPeerEvent(id, true); _lobbyPushDue = true; if (s.Role == Role.Client) _status = ""; };
        s.OnPeerLeft = (id, reason) =>
        {
            _log.Warn($"P{id} left: {reason}");
            _bridge.SendRemove(id); _bridge.SendPeerEvent(id, false); _lobbyPushDue = true;
            if (s.Role == Role.Client) _status = "lost connection to the host (retrying)";
        };
        s.OnGameMsg = (from, payload) => _bridge.SendGameMsg(from, payload);
    }
}
