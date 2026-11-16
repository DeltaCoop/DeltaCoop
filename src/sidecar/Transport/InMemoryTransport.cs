namespace DeltaCoop.Sidecar.Transport;

/// <summary>Tunable link characteristics for the in-memory transport (tests).</summary>
public sealed record LinkProfile(double OneWayLatencyMs, double JitterMs, double LossProbability)
{
    public static readonly LinkProfile Perfect = new(0, 0, 0);
    public static readonly LinkProfile Lan     = new(2, 1, 0.0);
    public static readonly LinkProfile GoodWan = new(35, 8, 0.01);   // ~70ms RTT, 1% loss
    public static readonly LinkProfile PoorWan = new(90, 40, 0.05);  // ~180ms RTT, 5% loss
}

/// <summary>
/// Deterministic-ish in-memory transport pair used by the self-test. Simulates
/// one-way latency, jitter and packet loss against a shared virtual clock.
/// Not thread-safe by design: the self-test drives both ends from one loop.
/// </summary>
public sealed class InMemoryTransport : ITransport
{
    private sealed class Pending { public double DueAt; public byte[] Data = Array.Empty<byte>(); }

    private readonly Func<double> _clockSeconds;
    private readonly LinkProfile _profile;
    private readonly Random _rng;
    private readonly Queue<Pending> _inbox = new();
    private InMemoryTransport? _peer;

    public string Description { get; }

    private InMemoryTransport(string name, Func<double> clock, LinkProfile profile, int seed)
    {
        Description = $"InMemory({name}, {profile.OneWayLatencyMs}ms±{profile.JitterMs}, loss={profile.LossProbability:P0})";
        _clockSeconds = clock; _profile = profile; _rng = new Random(seed);
    }

    /// <summary>Create a connected A/B pair sharing one virtual clock.</summary>
    public static (InMemoryTransport a, InMemoryTransport b) CreatePair(Func<double> clock, LinkProfile profile, int seed = 12345)
    {
        var a = new InMemoryTransport("A", clock, profile, seed);
        var b = new InMemoryTransport("B", clock, profile, seed + 1);
        a._peer = b; b._peer = a;
        return (a, b);
    }

    public void Send(byte[] data)
    {
        if (_peer is null) return;
        if (_rng.NextDouble() < _profile.LossProbability) return; // dropped in flight
        double jitter = (_rng.NextDouble() * 2 - 1) * _profile.JitterMs;
        double delayMs = Math.Max(0, _profile.OneWayLatencyMs + jitter);
        _peer._inbox.Enqueue(new Pending { DueAt = _clockSeconds() + delayMs / 1000.0, Data = (byte[])data.Clone() });
    }

    public bool TryReceive(out byte[] data)
    {
        if (_inbox.Count > 0 && _inbox.Peek().DueAt <= _clockSeconds())
        {
            data = _inbox.Dequeue().Data;
            return true;
        }
        data = Array.Empty<byte>();
        return false;
    }

    public void Dispose() { _inbox.Clear(); _peer = null; }
}
