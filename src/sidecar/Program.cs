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
      host --peer-port <p> --game-port <g>
                               host: UDP peer link on <p>, game bridge on 127.0.0.1:<g>
      join --host <addr> --peer-port <p> --game-port <g>
                               client: connect to host <addr>:<p>, game bridge on :<g>
      steamhost --game-port <g>
                               host over Steam P2P: create a lobby, print its id
      steamjoin --lobby <id> --game-port <g>
                               client over Steam P2P: join lobby <id>
                               (needs Steam running + steam_appid.txt + steam_api64.dll)
    """);
    return 0;
}

switch (args[0])
{
    case "selftest":  return RunSelfTest(args);
    case "linktest":  return LinkTest.Run();
    case "host":      return RunRuntime(Role.Host, args);
    case "join":      return RunRuntime(Role.Client, args);
    case "steamhost": return RunSteam(Role.Host, args);
    case "steamjoin": return RunSteam(Role.Client, args);
    default:
        Console.Error.WriteLine($"unknown command '{args[0]}' (try --help)");
        return 2;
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
    bool gameSeen = false, stateSeen = false;
    while (true)
    {
        double t = now();
        bool gotState = bridge.Pump();
        if (!gameSeen && bridge.GameConnected) { gameSeen = true; log.Info(">>> GAME CONNECTED (first packet from DELTARUNE instance received)"); }
        if (gotState && bridge.HasLocal)
        {
            session.SubmitLocalState(bridge.LatestLocal);
            if (!stateSeen) { stateSeen = true; var s = bridge.LatestLocal; log.Info($">>> GAME STATE recv: pos=({s.X:F0},{s.Y:F0}) room={s.RoomId} — runtime network_* WORKS"); }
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
    var session = new NetSession(role, transport, cfg, now);
    session.OnLog = m => log.Info(m);
    session.OnPeerLeft = (id, reason) => { log.Warn($"peer {id} left: {reason}"); bridge.SendRemove(id); };

    bool started = false, welcomed = false;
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

        if (bridge.Pump() && bridge.HasLocal) session.SubmitLocalState(bridge.LatestLocal);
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

static int IntArg(string[] a, string key, int def)
{ int i = Array.IndexOf(a, key); return i >= 0 && i + 1 < a.Length && int.TryParse(a[i + 1], out var v) ? v : def; }

static string StrArg(string[] a, string key, string def)
{ int i = Array.IndexOf(a, key); return i >= 0 && i + 1 < a.Length ? a[i + 1] : def; }
