using DeltaCoop.Sidecar.Protocol;
using DeltaCoop.Sidecar.Transport;

namespace DeltaCoop.Sidecar.Session;

/// <summary>
/// Offline, deterministic validation of the sync layer using two in-process
/// NetSessions joined by an in-memory link with simulated latency/jitter/loss.
/// Validates: handshake, update rate, RTT, interpolation accuracy/continuity,
/// timeout-based disconnect detection, and protocol-version rejection.
///
/// This is a REAL test with REAL numbers — it does NOT involve the game or Steam.
/// It proves the networking/sync math; the game↔sidecar and Steam links are
/// validated separately (they need the patched game / Steam running).
/// </summary>
public static class SelfTest
{
    public sealed class Result
    {
        public bool Passed;
        public string Profile = "";
        public double DurationSeconds;
        public double MeasuredUpdateHz;
        public double MeasuredRttMs;
        public double MeanVisualLagErrorPx;   // |shown - true(now)| : includes latency+interp (expected > 0)
        public double MaxTrackingJumpPx;       // largest per-sample jump in shown pos (smoothness; teleports = bad)
        public double DisconnectDetectSeconds;
        public bool VersionRejectWorks;
        public int ASent, ARecv, ARej, BSent, BRecv;
        public List<string> Failures = new();
    }

    // Ground-truth path the "remote game" (B) walks, as a function of virtual time.
    private static (double x, double y) Truth(double t)
        => (320 + 80 * Math.Cos(1.5 * t), 240 + 60 * Math.Sin(1.5 * t));

    public static Result Run(LinkProfile profile, string profileName, double durationSeconds)
    {
        var res = new Result { Profile = profileName, DurationSeconds = durationSeconds };

        double clock = 0;
        Func<double> now = () => clock;
        var (ta, tb) = InMemoryTransport.CreatePair(now, profile);

        var cfg = new SessionConfig { StateSendHz = 20, PingHz = 4, TimeoutSeconds = 2.0, InterpolationDelaySeconds = 0.10 };
        var host = new NetSession(Role.Host, ta, cfg, now);
        var client = new NetSession(Role.Client, tb, cfg, now);
        host.Start(); client.Start();

        const double dt = 0.005; // 200 Hz sim step
        double lastSample = 0; int sampleCount = 0;
        double errSum = 0; double maxJump = 0;
        (double x, double y) prevShown = (double.NaN, double.NaN);
        double warmup = 1.0; // let handshake settle

        int steps = (int)(durationSeconds / dt);
        for (int i = 0; i < steps; i++)
        {
            clock += dt;

            // B's game produces ground-truth motion; A stands still at a fixed spot.
            var (tx, ty) = Truth(clock);
            client.SubmitLocalState(new PlayerState { X = (float)tx, Y = (float)ty, RoomId = 1, MoveState = 1, Hp = 92 });
            host.SubmitLocalState(new PlayerState { X = 160, Y = 120, RoomId = 1, Hp = 92 });

            host.Update();
            client.Update();

            // Sample A's view of remote B (player id 2) every 50 ms after warmup.
            if (clock >= warmup && clock - lastSample >= 0.05)
            {
                lastSample = clock;
                if (host.TryGetRemoteRender(2, out var shown, out _))
                {
                    var (trueNowX, trueNowY) = Truth(clock);
                    double err = Dist(shown.X, shown.Y, trueNowX, trueNowY);
                    errSum += err; sampleCount++;
                    if (!double.IsNaN(prevShown.x))
                    {
                        double jump = Dist(shown.X, shown.Y, prevShown.x, prevShown.y);
                        if (jump > maxJump) maxJump = jump;
                    }
                    prevShown = (shown.X, shown.Y);
                }
            }
        }

        res.MeasuredUpdateHz = host.Remotes.TryGetValue(2, out var rp) ? rp.SnapshotsReceived / (durationSeconds - warmup) : 0;
        res.MeasuredRttMs = host.RttMs;
        res.MeanVisualLagErrorPx = sampleCount > 0 ? errSum / sampleCount : double.NaN;
        res.MaxTrackingJumpPx = maxJump;
        res.ASent = host.PacketsSent; res.ARecv = host.PacketsReceived; res.ARej = host.PacketsRejected;
        res.BSent = client.PacketsSent; res.BRecv = client.PacketsReceived;

        // --- Disconnect detection: B goes silent; only A keeps running. ---
        bool detected = false; double detectStart = clock;
        for (int i = 0; i < (int)(5.0 / dt); i++)
        {
            clock += dt;
            host.Update(); // client NOT updated -> no packets from B
            if (host.Remotes.TryGetValue(2, out var r2) && !r2.Online) { detected = true; break; }
        }
        res.DisconnectDetectSeconds = detected ? clock - detectStart : -1;

        // --- Protocol version rejection: craft a HELLO with a bad version. ---
        res.VersionRejectWorks = VersionRejectTest();

        // --- Assertions ---
        double oneWay = profile.OneWayLatencyMs;
        // visual lag ~ speed * (RTT + interp). Path max speed ~ 150px/s. Allow generous bound + loss slack.
        double maxExpectedLag = 150.0 * ((2 * oneWay) / 1000.0 + cfg.InterpolationDelaySeconds) + 25;
        if (res.MeasuredUpdateHz < cfg.StateSendHz * 0.7) res.Failures.Add($"update rate {res.MeasuredUpdateHz:F1}Hz < 70% of {cfg.StateSendHz}");
        if (res.MeasuredRttMs < 0) res.Failures.Add("RTT not measured");
        else if (Math.Abs(res.MeasuredRttMs - 2 * oneWay) > Math.Max(25, oneWay)) res.Failures.Add($"RTT {res.MeasuredRttMs:F0}ms far from expected {2*oneWay:F0}ms");
        if (double.IsNaN(res.MeanVisualLagErrorPx)) res.Failures.Add("no remote samples captured");
        else if (res.MeanVisualLagErrorPx > maxExpectedLag) res.Failures.Add($"visual lag {res.MeanVisualLagErrorPx:F1}px > bound {maxExpectedLag:F1}px");
        if (res.MaxTrackingJumpPx > 60) res.Failures.Add($"tracking jump {res.MaxTrackingJumpPx:F1}px suggests teleport/discontinuity");
        if (res.DisconnectDetectSeconds < 0) res.Failures.Add("disconnect not detected");
        else if (res.DisconnectDetectSeconds > cfg.TimeoutSeconds + 0.5) res.Failures.Add($"disconnect detect {res.DisconnectDetectSeconds:F2}s too slow");
        if (!res.VersionRejectWorks) res.Failures.Add("version mismatch not rejected");

        res.Passed = res.Failures.Count == 0;
        return res;
    }

    private static bool VersionRejectTest()
    {
        double clock = 0; Func<double> now = () => clock;
        var (ta, tb) = InMemoryTransport.CreatePair(now, LinkProfile.Perfect);
        var cfg = new SessionConfig();
        var host = new NetSession(Role.Host, ta, cfg, now);

        // Hand-craft a HELLO with a WRONG protocol version directly onto the wire.
        var w = new ByteWriter();
        w.U8(Wire.Magic0); w.U8(Wire.Magic1);
        w.U16((ushort)(Wire.ProtocolVersion + 99)); // bad version
        w.U8((byte)MsgType.Hello); w.U8(0); w.U8(0); w.U16(0);
        w.U16(9999); w.Str("bad");
        tb.Send(w.ToArray()); // tb delivers into ta's inbox

        bool rejected = false;
        host.OnLog = m => { if (m.Contains("rejected", StringComparison.OrdinalIgnoreCase)) rejected = true; };
        for (int i = 0; i < 10; i++) { clock += 0.01; host.Update(); }
        return rejected && host.PacketsRejected > 0;
    }

    private static double Dist(double ax, double ay, double bx, double by)
        => Math.Sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by));
}
