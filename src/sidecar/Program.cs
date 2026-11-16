using DeltaCoop.Sidecar.Diagnostics;
using DeltaCoop.Sidecar.GameLink;
using DeltaCoop.Sidecar.Runtime;
using DeltaCoop.Sidecar.Session;
using DeltaCoop.Sidecar.Steam;

// DeltaCoop sidecar: Steam/UDP networking + lobby authority for the DELTARUNE co-op mod.
// The game (launcher and chapters) talks to it over loopback UDP; see docs/PROTOCOL.md.

if (args.Length == 0 || args[0] is "-h" or "--help" or "help")
{
    Console.WriteLine("""
    DeltaCoop sidecar
      run [--backend steam|udp] [--game-port <g>] [--peer-port <p>] [--name <n>]
            Serve the game on 127.0.0.1:<g> (default 27060). The game's lobby menu
            decides whether to host or join. backend steam (default): Steam lobby +
            P2P. backend udp: plain UDP on <p> (default 27050); lobby id = ip:port.
      selftest
            Offline tests of the session layer (no game, no Steam).
      steamprobe
            Report Steam overlay availability and friend enumeration.
    """);
    return 0;
}

switch (args[0])
{
    case "selftest": return SelfTests.RunAll();
    case "run": return Run(args);
    case "steammenu": return Run(args);          // old name, kept for existing launch scripts
    case "steamprobe": return RunSteamProbe();
    default:
        Console.Error.WriteLine($"unknown command '{args[0]}' (try --help)");
        return 2;
}

static int Run(string[] args)
{
    string kind = StrArg(args, "--backend", "steam");
    int gamePort = IntArg(args, "--game-port", 27060);
    var logDir = Path.Combine(AppContext.BaseDirectory, "logs");
    var log = new Log("sidecar", Path.Combine(logDir, $"sidecar_{kind}_{DateTime.Now:yyyyMMdd_HHmmss}_{gamePort}.log"));

    ILobbyBackend backend;
    if (kind == "udp")
    {
        backend = new UdpBackend(IntArg(args, "--peer-port", 27050), StrArg(args, "--name", Environment.UserName));
    }
    else
    {
        var mgr = new SteamManager { OnLog = m => log.Info("[steam] " + m) };
        if (!mgr.Init()) return 3;
        backend = new SteamBackend(mgr);
    }

    GameBridge bridge;
    try { bridge = new GameBridge(gamePort); }
    catch (System.Net.Sockets.SocketException)
    {
        log.Err($"port {gamePort} is already in use — another sidecar is probably running. Exiting.");
        return 4;
    }
    using (backend) using (bridge)
        new CoopRuntime(backend, bridge, log).RunForever();
    return 0;
}

// Research probe: does the Steam overlay work from this separate process, and can
// we enumerate friends + invite by SteamID without it? (Answer recorded in
// docs/phase1/STEAM_INVITES.md: overlay no, friends/invites yes.)
static int RunSteamProbe()
{
    using var mgr = new SteamManager { OnLog = m => Console.WriteLine("[steam] " + m) };
    if (!mgr.Init()) return 3;
    Console.WriteLine($"[probe] IsOverlayEnabled() = {Steamworks.SteamUtils.IsOverlayEnabled()}");
    Console.WriteLine($"[probe] online friends visible: {mgr.GetOnlineFriends(100).Count}");
    return 0;
}

static int IntArg(string[] a, string key, int def)
{ int i = Array.IndexOf(a, key); return i >= 0 && i + 1 < a.Length && int.TryParse(a[i + 1], out var v) ? v : def; }

static string StrArg(string[] a, string key, string def)
{ int i = Array.IndexOf(a, key); return i >= 0 && i + 1 < a.Length ? a[i + 1] : def; }
