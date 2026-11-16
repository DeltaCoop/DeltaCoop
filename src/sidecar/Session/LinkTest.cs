using System.Net;
using System.Net.Sockets;
using DeltaCoop.Sidecar.GameLink;
using DeltaCoop.Sidecar.Protocol;
using DeltaCoop.Sidecar.Transport;

namespace DeltaCoop.Sidecar.Session;

/// <summary>
/// End-to-end runtime test of the REAL data path over loopback:
///   fakeGameA &lt;-UDP-&gt; sidecarHost &lt;-UDP-&gt; sidecarClient &lt;-UDP-&gt; fakeGameB
/// Exercises UdpTransport (real sockets), GameBridge (real sockets + local
/// protocol), and NetSession/interpolation. The ONLY thing not covered is the GML
/// running inside the actual game — which is what the two "fake games" stand in for
/// here by speaking the exact game-link protocol obj_mp_net uses.
/// </summary>
public static class LinkTest
{
    private const int PeerPort = 27050, GamePortA = 27060, GamePortB = 27061;

    public static int Run()
    {
        Console.WriteLine("=== DeltaCoop link test (real UDP, host+client sidecars + 2 fake games) ===");
        using var stop = new CancellationTokenSource();

        var hostStack = new SidecarStack(Role.Host, UdpTransport.Host(PeerPort), GamePortA);
        var clientStack = new SidecarStack(Role.Client, UdpTransport.Client("127.0.0.1", PeerPort), GamePortB);

        var tHost = new Thread(() => hostStack.Loop(stop.Token)) { IsBackground = true };
        var tClient = new Thread(() => clientStack.Loop(stop.Token)) { IsBackground = true };
        tHost.Start(); tClient.Start();

        // Fake games: A static, B moving on a known path. Each sends LOCAL_STATE at
        // 20 Hz and records the remote positions it receives via UPSERT.
        using var gameA = new FakeGame(GamePortA);
        using var gameB = new FakeGame(GamePortB);
        gameA.Hello(); gameB.Hello();

        var sw = System.Diagnostics.Stopwatch.StartNew();
        double lastSend = 0; int sends = 0;
        while (sw.Elapsed.TotalSeconds < 5.0)
        {
            double t = sw.Elapsed.TotalSeconds;
            gameA.Poll(); gameB.Poll();
            if (t - lastSend >= 1.0 / 20)
            {
                lastSend = t; sends++;
                gameA.SendState(160, 120);                                  // A stays put
                gameB.SendState((float)(320 + 80 * Math.Cos(1.5 * t)),      // B moves
                                (float)(240 + 60 * Math.Sin(1.5 * t)));
            }
            Thread.Sleep(2);
        }
        stop.Cancel();
        Thread.Sleep(50);

        // Assertions: A must have received a moving remote (B); B must have received A.
        bool ok = true;
        var failures = new List<string>();

        if (gameA.GotWelcome == false) { failures.Add("fake game A never got WELCOME from sidecar"); ok = false; }
        if (gameB.GotWelcome == false) { failures.Add("fake game B never got WELCOME from sidecar"); ok = false; }
        if (gameA.UpsertCount < 10) { failures.Add($"A got only {gameA.UpsertCount} upserts"); ok = false; }
        if (gameB.UpsertCount < 10) { failures.Add($"B got only {gameB.UpsertCount} upserts"); ok = false; }

        // A should see B moving: its observed remote X should vary over time.
        double spanA = gameA.MaxRemoteX - gameA.MinRemoteX;
        if (spanA < 60) { failures.Add($"A's view of remote B barely moved (x span {spanA:F1}px)"); ok = false; }
        // B should see A roughly static near (160,120).
        double bErr = Math.Abs(gameB.LastRemoteX - 160) + Math.Abs(gameB.LastRemoteY - 120);
        if (gameB.UpsertCount > 0 && bErr > 40) { failures.Add($"B's view of static A off by {bErr:F1}px"); ok = false; }

        Console.WriteLine($"  sends/side        : {sends}");
        Console.WriteLine($"  A upserts / Bmove : {gameA.UpsertCount} / x-span {spanA:F1}px");
        Console.WriteLine($"  B upserts / Astat : {gameB.UpsertCount} / last ({gameB.LastRemoteX:F0},{gameB.LastRemoteY:F0})");
        Console.WriteLine($"  host pkts s/r     : {hostStack.Session.PacketsSent}/{hostStack.Session.PacketsReceived}");
        Console.WriteLine($"  client pkts s/r   : {clientStack.Session.PacketsSent}/{clientStack.Session.PacketsReceived}");
        foreach (var f in failures) Console.WriteLine($"    - FAIL: {f}");
        Console.WriteLine(ok ? "LINK TEST PASSED" : "LINK TEST FAILED");
        return ok ? 0 : 1;
    }

    /// <summary>One sidecar's runtime stack + service loop (mirrors Program.RunRuntime).</summary>
    private sealed class SidecarStack
    {
        public readonly NetSession Session;
        private readonly GameBridge _bridge;
        private readonly Role _role;
        private readonly System.Diagnostics.Stopwatch _sw = System.Diagnostics.Stopwatch.StartNew();

        public SidecarStack(Role role, ITransport transport, int gamePort)
        {
            _role = role;
            _bridge = new GameBridge(gamePort);
            Session = new NetSession(role, transport, new SessionConfig(), () => _sw.Elapsed.TotalSeconds);
            Session.OnPeerLeft = (id, _) => _bridge.SendRemove(id);
            Session.Start();
        }

        public void Loop(CancellationToken ct)
        {
            double lastUpsert = 0;
            while (!ct.IsCancellationRequested)
            {
                double t = _sw.Elapsed.TotalSeconds;
                if (_bridge.Pump() && _bridge.HasLocal) Session.SubmitLocalState(_bridge.LatestLocal);
                Session.Update();
                if (_role == Role.Host && _bridge.GameConnected) _bridge.SendWelcome(Session.LocalId);
                if (_role == Role.Client && Session.Connected) _bridge.SendWelcome(Session.LocalId);
                if (t - lastUpsert >= 1.0 / 60)
                {
                    lastUpsert = t;
                    foreach (var kv in Session.Remotes)
                        if (Session.TryGetRemoteRender(kv.Key, out var st, out bool online))
                            _bridge.SendUpsert(kv.Key, online, st);
                }
                Thread.Sleep(1);
            }
            _bridge.Dispose();
        }
    }

    /// <summary>Stand-in for the GML obj_mp_net: speaks the exact game-link protocol.</summary>
    private sealed class FakeGame : IDisposable
    {
        private readonly UdpClient _udp;
        private readonly IPEndPoint _sidecar;
        public bool GotWelcome;
        public int UpsertCount;
        public double MinRemoteX = double.MaxValue, MaxRemoteX = double.MinValue;
        public double LastRemoteX, LastRemoteY;

        public FakeGame(int sidecarPort)
        {
            _udp = new UdpClient(0); _udp.Client.Blocking = false;
            _sidecar = new IPEndPoint(IPAddress.Loopback, sidecarPort);
        }

        public void Hello()
        {
            var w = new ByteWriter(); w.U8(GameBridge.GHello); w.U8(GameBridge.LocalProtoVersion);
            var b = w.ToArray(); _udp.Send(b, b.Length, _sidecar);
        }

        public void SendState(float x, float y)
        {
            var w = new ByteWriter();
            w.U8(GameBridge.GState);
            // x, y, room, facing, move, sprite, image, xscale, yscale, hp
            w.F32(x); w.F32(y); w.U16(1); w.U8(0); w.U8(1); w.U16(0); w.F32(0); w.F32(2); w.F32(2); w.U16(92);
            var b = w.ToArray(); _udp.Send(b, b.Length, _sidecar);
        }

        public void Poll()
        {
            try
            {
                while (_udp.Available > 0)
                {
                    IPEndPoint? from = null;
                    var data = _udp.Receive(ref from);
                    if (data.Length < 1) continue;
                    var r = new ByteReader(data.AsSpan(1));
                    switch (data[0])
                    {
                        case GameBridge.SWelcome: GotWelcome = true; break;
                        case GameBridge.SUpsert:
                            _ = r.U8(); _ = r.U8();               // pid, online
                            double x = r.F32(), y = r.F32();
                            UpsertCount++; LastRemoteX = x; LastRemoteY = y;
                            if (x < MinRemoteX) MinRemoteX = x;
                            if (x > MaxRemoteX) MaxRemoteX = x;
                            break;
                    }
                }
            }
            catch (SocketException) { }
        }

        public void Dispose() => _udp.Dispose();
    }
}
