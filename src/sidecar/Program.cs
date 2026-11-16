using DeltaCoop.Sidecar.Diagnostics;
using DeltaCoop.Sidecar.GameLink;
using DeltaCoop.Sidecar.Protocol;
using DeltaCoop.Sidecar.Steam;
using DeltaCoop.Sidecar.Session;
using DeltaCoop.Sidecar.Transport;
using System.Diagnostics;

// DeltaCoop Phase 1 sidecar.
//   selftest [profile] [--long]   offline sync validation (no game, no Steam)
//   host  --peer-port P --game-port G                    run host bridge (UDP peer transport)
//   join  --host HOST --peer-port P --game-port G         run client bridge (UDP peer transport)
// Steam P2P transport replaces UDP in a later step (same ITransport).

if (args.Length == 0 || args[0] is "-h" or "--help" or "help")
{
    Console.WriteLine("""
    DeltaCoop sidecar (Phase 1 PoC)
      selftest [perfect|lan|goodwan|poorwan|all] [--long]
                               run offline sync self-test (default: all, 12s each)
      linktest                 real-UDP end-to-end test: 2 sidecars + 2 fake games
      idemtest                 handshake test: repeated HELLO -> one player id
      host --peer-port <p> --game-port <g>
                               host: UDP peer link on <p>, game bridge on 127.0.0.1:<g>
      join --host <addr> --peer-port <p> --game-port <g>
                               client: connect to host <addr>:<p>, game bridge on :<g>
      steamhost --game-port <g>
                               host over Steam P2P: create a lobby, print its id
      steamjoin --lobby <id> --game-port <g>
                               client over Steam P2P: join lobby <id>
                               (needs Steam running + steam_appid.txt + steam_api64.dll)
      steammenu --game-port <g>
                               Steam P2P driven by the IN-GAME lobby menu: the game
                               tells the sidecar to host or join at runtime
    """);
    return 0;
}

switch (args[0])
{
    case "selftest":  return RunSelfTest(args);
    case "linktest":  return LinkTest.Run();
    case "idemtest":  return RunIdemTest();
    case "host":      return RunRuntime(Role.Host, args);
    case "join":      return RunRuntime(Role.Client, args);
    case "steamhost": return RunSteam(Role.Host, args);
    case "steamjoin": return RunSteam(Role.Client, args);
    case "steammenu": return RunSteamMenu(args);
    case "steamprobe": return RunSteamProbe();
    default:
        Console.Error.WriteLine($"unknown command '{args[0]}' (try --help)");
        return 2;
}

// Regression guard for the two-machine bug: repeated HELLOs from the SAME client
// (the Steam client resends until WELCOME arrives) must all map to ONE player id,
// not 2,3,4,... Drives a host+client session over the in-memory transport.
static int RunIdemTest()
{
    double t = 0; Func<double> now = () => t;
    var (ha, cb) = InMemoryTransport.CreatePair(now, LinkProfile.Perfect);
    var cfg = new SessionConfig();
    var host = new NetSession(Role.Host, ha, cfg, now, 0);
    var client = new NetSession(Role.Client, cb, cfg, now, 0xDEADBEEFUL); // fixed stable token
    int welcomeCount = 0;
    host.OnLog = m => { if (m.Contains("accepted client")) welcomeCount++; };

    for (int i = 0; i < 10; i++)   // client re-HELLOs 10 times
    {
        client.Start();
        t += 0.01; host.Update();     // host drains HELLO, may WELCOME
        t += 0.01; client.Update();   // client drains WELCOME
    }

    string ids = string.Join(",", host.Remotes.Keys);
    bool pass = host.Remotes.Count == 1 && host.Remotes.ContainsKey(2) && client.LocalId == 2 && welcomeCount == 1;
    Console.WriteLine("=== DeltaCoop idempotent-HELLO test ===");
    Console.WriteLine($"  10 HELLOs from one client token");
    Console.WriteLine($"  host remotes     : {host.Remotes.Count}  ids=[{ids}]   (expect 1, [2])");
    Console.WriteLine($"  new-accepts      : {welcomeCount}                 (expect 1)");
    Console.WriteLine($"  client local id  : {client.LocalId}                 (expect 2)");
    Console.WriteLine(pass ? "IDEMPOTENT HELLO: PASS" : "IDEMPOTENT HELLO: FAIL");
    return pass ? 0 : 1;
}

static int RunSelfTest(string[] args)
{
    bool longRun = args.Contains("--long");
    double dur = longRun ? 600 : 12;
    string which = args.Length > 1 && !args[1].StartsWith("--") ? args[1].ToLowerInvariant() : "all";

    var profiles = new List<(string name, LinkProfile p)>();
    void Add(string n, LinkProfile p) => profiles.Add((n, p));
    switch (which)
    {
        case "perfect": Add("perfect", LinkProfile.Perfect); break;
        case "lan":     Add("lan", LinkProfile.Lan); break;
        case "goodwan": Add("goodwan", LinkProfile.GoodWan); break;
        case "poorwan": Add("poorwan", LinkProfile.PoorWan); break;
        default:
            Add("perfect", LinkProfile.Perfect); Add("lan", LinkProfile.Lan);
            Add("goodwan", LinkProfile.GoodWan); Add("poorwan", LinkProfile.PoorWan); break;
    }

    Console.WriteLine($"=== DeltaCoop sync self-test ({dur:F0}s/profile) ===\n");
    bool allPass = true;
    foreach (var (name, prof) in profiles)
    {
        var sw = Stopwatch.StartNew();
        var r = SelfTest.Run(prof, name, dur);
        sw.Stop();
        allPass &= r.Passed;
        Console.WriteLine($"[{name}]  {(r.Passed ? "PASS" : "FAIL")}   (sim {dur:F0}s in {sw.ElapsedMilliseconds}ms wall)");
        Console.WriteLine($"    update rate recvd : {r.MeasuredUpdateHz,6:F1} Hz   (target 20)");
        Console.WriteLine($"    measured RTT      : {r.MeasuredRttMs,6:F0} ms");
        Console.WriteLine($"    visual lag error  : {r.MeanVisualLagErrorPx,6:F1} px  (incl. latency+100ms interp)");
        Console.WriteLine($"    max frame jump    : {r.MaxTrackingJumpPx,6:F1} px  (smoothness; teleport if high)");
        Console.WriteLine($"    disconnect detect : {r.DisconnectDetectSeconds,6:F2} s");
        Console.WriteLine($"    version reject    : {(r.VersionRejectWorks ? "ok" : "FAILED")}");
        Console.WriteLine($"    packets A s/r/rej : {r.ASent}/{r.ARecv}/{r.ARej}   B s/r: {r.BSent}/{r.BRecv}");
        if (!r.Passed) foreach (var f in r.Failures) Console.WriteLine($"      - FAIL: {f}");
        Console.WriteLine();
    }
    Console.WriteLine(allPass ? "ALL PROFILES PASSED" : "SOME PROFILES FAILED");
    return allPass ? 0 : 1;
}

static int RunRuntime(Role role, string[] args)
{
    int peerPort = IntArg(args, "--peer-port", role == Role.Host ? 27050 : 0);
    int gamePort = IntArg(args, "--game-port", role == Role.Host ? 27060 : 27061);
    string hostAddr = StrArg(args, "--host", "127.0.0.1");

    var logDir = Path.Combine(AppContext.BaseDirectory, "logs");
    var log = new Log($"sidecar-{role}", Path.Combine(logDir, $"sidecar_{role}_{DateTime.Now:yyyyMMdd_HHmmss}.log"));
    log.Info($"starting role={role} peerPort={peerPort} gamePort={gamePort} host={hostAddr}");
    log.Warn("UDP peer transport (loopback/LAN). Steam P2P transport is a later step.");

    var sw = Stopwatch.StartNew();
    Func<double> now = () => sw.Elapsed.TotalSeconds;

    ITransport transport = role == Role.Host ? UdpTransport.Host(peerPort) : UdpTransport.Client(hostAddr, peerPort);
    log.Info($"peer transport: {transport.Description}");

    using var bridge = new GameBridge(gamePort);
    var cfg = new SessionConfig();
    var session = new NetSession(role, transport, cfg, now);
    session.OnLog = m => log.Info(m);
    session.OnPeerJoined = id => { log.Info($"peer {id} joined"); };
    session.OnPeerLeft = (id, reason) => { log.Warn($"peer {id} left: {reason}"); bridge.SendRemove(id); };
    session.Start();

    bool welcomed = false;
    Console.CancelKeyPress += (_, e) => { e.Cancel = true; session.SendBye(DisconnectReason.UserQuit); Environment.Exit(0); };
    log.Info("running. Ctrl+C to quit.");

    const double upsertHz = 60.0;           // game-bound update cadence
    double lastUpsert = 0;
    bool gameSeen = false; int stateLogged = 0;
    while (true)
    {
        double t = now();
        bool gotState = bridge.Pump();
        if (!gameSeen && bridge.GameConnected) { gameSeen = true; log.Info(">>> GAME CONNECTED (first packet from DELTARUNE instance received)"); }
        if (gotState && bridge.HasLocal)
        {
            session.SubmitLocalState(bridge.LatestLocal);
            if (stateLogged < 5)
            {
                stateLogged++; var s = bridge.LatestLocal;
                log.Info($">>> GAME STATE recv #{stateLogged}: pos=({s.X:F0},{s.Y:F0}) room={s.RoomId}"
                    + (stateLogged == 1 ? " — runtime network_* WORKS" : "")
                    + (stateLogged == 5 ? " (positions should be changing as you move)" : ""));
            }
        }
        session.Update();

        // Tell the local game its player id once it (a) is connected to this
        // sidecar and (b) for a client, has completed the peer handshake.
        if (!welcomed && bridge.GameConnected && (role == Role.Host || session.Connected))
        {
            bridge.SendWelcome(session.LocalId);
            welcomed = true;
            log.Info($"sent WELCOME to game (local id {session.LocalId})");
        }

        if (t - lastUpsert >= 1.0 / upsertHz)
        {
            lastUpsert = t;
            foreach (var kv in session.Remotes)
                if (session.TryGetRemoteRender(kv.Key, out var st, out bool online))
                    bridge.SendUpsert(kv.Key, online, st);
        }

        Thread.Sleep(1); // service loop; peer cadence rate-limited in the session, game cadence throttled above
    }
}

static int RunSteam(Role role, string[] args)
{
    int gamePort = IntArg(args, "--game-port", role == Role.Host ? 27060 : 27061);
    ulong lobbyId = 0;
    { int i = Array.IndexOf(args, "--lobby"); if (i >= 0 && i + 1 < args.Length) ulong.TryParse(args[i + 1], out lobbyId); }
    if (role == Role.Client && lobbyId == 0) { Console.Error.WriteLine("steamjoin needs --lobby <id>"); return 2; }

    var logDir = Path.Combine(AppContext.BaseDirectory, "logs");
    var log = new Log($"steam-{role}", Path.Combine(logDir, $"steam_{role}_{DateTime.Now:yyyyMMdd_HHmmss}.log"));

    using var mgr = new SteamManager { OnLog = m => log.Info("[steam] " + m) };
    if (!mgr.Init()) return 3;
    if (role == Role.Host) mgr.HostLobby(); else mgr.JoinLobby(lobbyId);

    var sw = System.Diagnostics.Stopwatch.StartNew();
    Func<double> now = () => sw.Elapsed.TotalSeconds;
    ITransport transport = new SteamP2PTransport(mgr);
    using var bridge = new GameBridge(gamePort);
    var cfg = new SessionConfig();
    // Client: use our SteamID as the stable join token so repeated HELLOs (resent
    // until WELCOME arrives) are idempotent and get the SAME player id, not 2,3,4...
    ulong token = role == Role.Client ? mgr.LocalSteamId.m_SteamID : 0;
    var session = new NetSession(role, transport, cfg, now, token);
    session.OnLog = m => log.Info(m);
    session.OnPeerJoined = id => log.Info($"peer {id} joined");
    session.OnPeerLeft = (id, reason) => { log.Warn($"peer {id} left: {reason}"); bridge.SendRemove(id); };

    bool started = false, welcomed = false, gameSeen = false; int stateLogged = 0;
    double lastUpsert = 0, lastHello = 0;
    Console.CancelKeyPress += (_, e) => { e.Cancel = true; session.SendBye(DisconnectReason.UserQuit); Environment.Exit(0); };
    log.Info("running steam mode. Ctrl+C to quit.");

    while (true)
    {
        double t = now();
        mgr.RunCallbacks();

        // Start the session once the peer is resolvable (client: lobby owner known;
        // host: begins listening immediately). Resend HELLO until connected.
        if (!started && (role == Role.Host || mgr.Peer != Steamworks.CSteamID.Nil))
        { session.Start(); started = true; lastHello = t; }
        if (started && role == Role.Client && !session.Connected && t - lastHello > 0.5)
        { session.Start(); lastHello = t; }   // re-HELLO until welcomed

        bool gotState = bridge.Pump();
        if (!gameSeen && bridge.GameConnected) { gameSeen = true; log.Info(">>> GAME CONNECTED (first packet from DELTARUNE instance received)"); }
        if (gotState && bridge.HasLocal)
        {
            session.SubmitLocalState(bridge.LatestLocal);
            if (stateLogged < 5)
            {
                stateLogged++; var s = bridge.LatestLocal;
                log.Info($">>> GAME STATE recv #{stateLogged}: pos=({s.X:F0},{s.Y:F0}) room={s.RoomId}"
                    + (stateLogged == 1 ? " — runtime network_* WORKS" : "")
                    + (stateLogged == 5 ? " (positions should be changing as you move)" : ""));
            }
        }
        session.Update();

        if (!welcomed && bridge.GameConnected && (role == Role.Host || session.Connected))
        { bridge.SendWelcome(session.LocalId); welcomed = true; log.Info($"sent WELCOME to game (local id {session.LocalId})"); }

        if (t - lastUpsert >= 1.0 / 60.0)
        {
            lastUpsert = t;
            foreach (var kv in session.Remotes)
                if (session.TryGetRemoteRender(kv.Key, out var st, out bool online))
                    bridge.SendUpsert(kv.Key, online, st);
        }
        Thread.Sleep(1);
    }
}

// Research probe (Step B): does the Steam overlay work from this separate sidecar
// process, and can we enumerate friends + invite by SteamID without the overlay?
static int RunSteamProbe()
{
    using var mgr = new DeltaCoop.Sidecar.Steam.SteamManager { OnLog = m => Console.WriteLine("[steam] " + m) };
    if (!mgr.Init()) return 3;

    bool overlayEnabled = Steamworks.SteamUtils.IsOverlayEnabled();
    Console.WriteLine($"[probe] IsOverlayEnabled() = {overlayEnabled}  (false => the overlay cannot render in this process)");

    // Create a lobby and TRY to open the overlay invite dialog from the sidecar.
    mgr.HostLobby();
    var swp = System.Diagnostics.Stopwatch.StartNew();
    while (mgr.Lobby == Steamworks.CSteamID.Nil && swp.Elapsed.TotalSeconds < 5) { mgr.RunCallbacks(); Thread.Sleep(50); }
    if (mgr.Lobby != Steamworks.CSteamID.Nil)
    {
        Console.WriteLine($"[probe] lobby {mgr.Lobby.m_SteamID}; calling ActivateGameOverlayInviteDialog...");
        Steamworks.SteamFriends.ActivateGameOverlayInviteDialog(mgr.Lobby);
        for (int i = 0; i < 20; i++) { mgr.RunCallbacks(); Thread.Sleep(50); }
        Console.WriteLine("[probe] called. If no overlay window appeared, the overlay does not work from the sidecar.");
    }
    else Console.WriteLine("[probe] lobby not created in time.");

    // Enumerate friends (this does NOT need the overlay).
    int fc = Steamworks.SteamFriends.GetFriendCount(Steamworks.EFriendFlags.k_EFriendFlagImmediate);
    Console.WriteLine($"[probe] friend count (immediate) = {fc}");
    int shown = 0;
    for (int i = 0; i < fc && shown < 8; i++)
    {
        var fid = Steamworks.SteamFriends.GetFriendByIndex(i, Steamworks.EFriendFlags.k_EFriendFlagImmediate);
        var st = Steamworks.SteamFriends.GetFriendPersonaState(fid);
        Console.WriteLine($"[probe]   friend: {Steamworks.SteamFriends.GetFriendPersonaName(fid)}  state={st}  id={fid.m_SteamID}");
        shown++;
    }
    Console.WriteLine("[probe] InviteUserToLobby(lobby, friendId) is available and does NOT require the overlay.");
    return 0;
}

// Steam P2P where the IN-GAME lobby menu drives everything: the sidecar inits Steam,
// connects to the game, and waits for the game to ask it to CREATE or JOIN a lobby.
// The role (host/client) is decided at runtime, not on the command line.
static int RunSteamMenu(string[] args)
{
    int gamePort = IntArg(args, "--game-port", 27060);
    var logDir = Path.Combine(AppContext.BaseDirectory, "logs");
    var log = new Log("steam-menu", Path.Combine(logDir, $"steammenu_{DateTime.Now:yyyyMMdd_HHmmss}.log"));

    using var mgr = new SteamManager { OnLog = m => log.Info("[steam] " + m) };
    if (!mgr.Init()) return 3;
    log.Info($"steam menu mode: persona '{mgr.LocalName}'. Waiting for the in-game menu to host/join.");

    var sw = System.Diagnostics.Stopwatch.StartNew();
    Func<double> now = () => sw.Elapsed.TotalSeconds;
    using var bridge = new GameBridge(gamePort);
    var cfg = new SessionConfig();

    NetSession? session = null;
    Role? role = null;
    string lobbyIdStr = "";
    bool welcomed = false, gameSeen = false; int stateLogged = 0;
    double lastUpsert = 0, lastHello = 0, lastLobbyPush = 0, lastFriendsPush = 0;

    void Wire(NetSession s)
    {
        s.OnLog = m => log.Info(m);
        s.OnPeerJoined = id => log.Info($"peer {id} joined");
        s.OnPeerLeft = (id, reason) => { log.Warn($"peer {id} left: {reason}"); bridge.SendRemove(id); };
    }

    Console.CancelKeyPress += (_, e) => { e.Cancel = true; session?.SendBye(DisconnectReason.UserQuit); Environment.Exit(0); };
    log.Info("running steam menu mode. Ctrl+C to quit.");

    while (true)
    {
        double t = now();
        mgr.RunCallbacks();

        bool gotState = bridge.Pump();
        if (!gameSeen && bridge.GameConnected) { gameSeen = true; log.Info(">>> GAME CONNECTED (first packet from DELTARUNE instance received)"); }
        if (gotState && bridge.HasLocal)
        {
            if (session != null) session.SubmitLocalState(bridge.LatestLocal);
            if (stateLogged < 5)
            {
                stateLogged++; var s = bridge.LatestLocal;
                log.Info($">>> GAME STATE recv #{stateLogged}: pos=({s.X:F0},{s.Y:F0}) room={s.RoomId}"
                    + (stateLogged == 1 ? " — runtime network_* WORKS" : ""));
            }
        }

        // --- menu commands: decide the role once ---
        if (role is null)
        {
            var invited = mgr.TakePendingJoin();  // accepted a Steam invite
            if (invited != Steamworks.CSteamID.Nil)
            { role = Role.Client; mgr.JoinLobby(invited.m_SteamID); log.Info($"menu: JOIN via accepted invite, lobby {invited.m_SteamID}"); }
            else if (bridge.TakeCreateLobby()) { role = Role.Host; mgr.HostLobby(); log.Info("menu: HOST requested"); }
            else if (bridge.TryTakeJoin(out var jid))
            {
                if (ulong.TryParse(jid.Trim(), out var lid) && lid != 0) { role = Role.Client; mgr.JoinLobby(lid); log.Info($"menu: JOIN lobby {lid} requested"); }
                else log.Warn($"menu: ignoring invalid lobby id '{jid}'");
            }
        }

        // Invite a friend to our lobby by SteamID (host only; no overlay needed).
        if (bridge.TryTakeInvite(out var fidStr) && role == Role.Host && ulong.TryParse(fidStr.Trim(), out var fid))
            mgr.InviteToLobby(new Steamworks.CSteamID(fid));
        bridge.TakeRefreshFriends();  // friends are pushed periodically regardless

        // Host: create the session as soon as the lobby exists.
        if (role == Role.Host && session is null && mgr.LobbyReady)
        {
            lobbyIdStr = mgr.Lobby.m_SteamID.ToString();
            session = new NetSession(Role.Host, new SteamP2PTransport(mgr), cfg, now, 0, mgr.LocalName);
            Wire(session);
            log.Info($"menu: hosting; lobby id {lobbyIdStr}");
        }
        // Client: create the session once the host peer is known, then handshake.
        if (role == Role.Client && session is null && mgr.Peer != Steamworks.CSteamID.Nil)
        {
            lobbyIdStr = mgr.Lobby.m_SteamID.ToString();
            session = new NetSession(Role.Client, new SteamP2PTransport(mgr), cfg, now, mgr.LocalSteamId.m_SteamID, mgr.LocalName);
            Wire(session);
            session.Start(); lastHello = t;
            log.Info("menu: joining; sent HELLO");
        }
        if (session != null && role == Role.Client && !session.Connected && t - lastHello > 0.5)
        { session.Start(); lastHello = t; }

        // Readiness toggled from the menu.
        if (bridge.TryTakeReady(out var rdy) && session != null) session.SetLocalReady(rdy);

        session?.Update();

        // Tell the game its local id once.
        if (!welcomed && session != null && bridge.GameConnected && (role == Role.Host || session.Connected))
        { bridge.SendWelcome(session.LocalId); welcomed = true; log.Info($"sent WELCOME to game (local id {session.LocalId})"); }

        // Remote avatars to the game.
        if (session != null && t - lastUpsert >= 1.0 / 60.0)
        {
            lastUpsert = t;
            foreach (var kv in session.Remotes)
                if (session.TryGetRemoteRender(kv.Key, out var st, out bool online))
                    bridge.SendUpsert(kv.Key, online, st);
        }

        // Push lobby status to the game ~5 Hz for the menu to render.
        if (bridge.GameConnected && t - lastLobbyPush >= 0.2)
        {
            lastLobbyPush = t;
            byte roleb = role is null ? (byte)0 : (role == Role.Host ? (byte)1 : (byte)2);
            byte selfId = session?.LocalId ?? (role == Role.Host ? (byte)1 : (byte)0);
            bool selfReady = session?.LocalReady ?? false;
            byte phase = ComputePhase(role, session, mgr);

            var members = new List<GameBridge.LobbyMember> { new(selfId, true, selfReady, mgr.LocalName) };
            if (session != null)
                foreach (var kv in session.Remotes)
                    members.Add(new(kv.Key, kv.Value.Online, kv.Value.Ready, kv.Value.Name));

            bridge.SendLobbyState(lobbyIdStr, roleb, phase, selfReady, selfId, mgr.LocalName, members);
        }

        // Host: push the online-friends list so the menu can invite by click (~1 Hz).
        if (role == Role.Host && bridge.GameConnected && t - lastFriendsPush >= 1.0)
        {
            lastFriendsPush = t;
            var fr = mgr.GetOnlineFriends(12)
                .Select(f => new GameBridge.Friend(f.id.m_SteamID.ToString(), f.name, f.online))
                .ToList();
            bridge.SendFriends(fr);
        }

        Thread.Sleep(1);
    }
}

// 0 idle, 1 creating, 2 hosting (lobby up, no peer), 3 joining, 4 connected.
static byte ComputePhase(Role? role, NetSession? session, DeltaCoop.Sidecar.Steam.SteamManager mgr)
{
    if (role is null) return 0;
    if (role == Role.Host)
    {
        if (!mgr.LobbyReady) return 1;
        return (session != null && session.Remotes.Count > 0) ? (byte)4 : (byte)2;
    }
    // client
    return (session != null && session.Connected) ? (byte)4 : (byte)3;
}

static int IntArg(string[] a, string key, int def)
{ int i = Array.IndexOf(a, key); return i >= 0 && i + 1 < a.Length && int.TryParse(a[i + 1], out var v) ? v : def; }

static string StrArg(string[] a, string key, string def)
{ int i = Array.IndexOf(a, key); return i >= 0 && i + 1 < a.Length ? a[i + 1] : def; }
