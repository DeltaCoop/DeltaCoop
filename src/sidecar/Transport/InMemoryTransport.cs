namespace DeltaCoop.Sidecar.Transport;

/// <summary>Tunable link characteristics for the in-memory network (tests).</summary>
public sealed record LinkProfile(double OneWayLatencyMs, double JitterMs, double LossProbability)
{
    public static readonly LinkProfile Perfect = new(0, 0, 0);
    public static readonly LinkProfile Lan     = new(2, 1, 0.0);
    public static readonly LinkProfile GoodWan = new(35, 8, 0.01);   // ~70ms RTT, 1% loss
    public static readonly LinkProfile PoorWan = new(90, 40, 0.05);  // ~180ms RTT, 5% loss
    public static readonly LinkProfile Awful   = new(150, 80, 0.20); // stress: 20% loss, reordering
}

/// <summary>
/// In-memory datagram network for tests: any number of nodes, simulated latency,
/// jitter (=> reordering), loss and duplication against a shared virtual clock.
/// Single-threaded by design (the test loop drives every node).
/// </summary>
public sealed class InMemoryHub
{
    private sealed class Pending { public double DueAt; public ulong From; public byte[] Data = Array.Empty<byte>(); }

    private readonly Func<double> _clock;
    private readonly LinkProfile _profile;
    private readonly Random _rng;
    private readonly Dictionary<ulong, List<Pending>> _inboxes = new();
    public double DuplicateProbability = 0;

    public InMemoryHub(Func<double> clock, LinkProfile profile, int seed = 12345)
    { _clock = clock; _profile = profile; _rng = new Random(seed); }

    public ITransport CreateNode(ulong id)
    {
        _inboxes[id] = new List<Pending>();
        return new Node(this, id);
    }

    /// <summary>Simulate a node vanishing (its packets stop flowing both ways).</summary>
    public void Kill(ulong id) => _inboxes.Remove(id);

    private void Deliver(ulong from, ulong to, byte[] data)
    {
        if (!_inboxes.ContainsKey(from) || !_inboxes.TryGetValue(to, out var inbox)) return;
        int copies = _rng.NextDouble() < DuplicateProbability ? 2 : 1;
        for (int c = 0; c < copies; c++)
        {
            if (_rng.NextDouble() < _profile.LossProbability) continue;
            double jitter = (_rng.NextDouble() * 2 - 1) * _profile.JitterMs;
            double delay = Math.Max(0, _profile.OneWayLatencyMs + jitter) / 1000.0;
            inbox.Add(new Pending { DueAt = _clock() + delay, From = from, Data = (byte[])data.Clone() });
        }
    }

    private bool TryTake(ulong id, out ulong from, out byte[] data)
    {
        from = 0; data = Array.Empty<byte>();
        if (!_inboxes.TryGetValue(id, out var inbox)) return false;
        double now = _clock();
        int best = -1;
        for (int i = 0; i < inbox.Count; i++)
            if (inbox[i].DueAt <= now && (best < 0 || inbox[i].DueAt < inbox[best].DueAt)) best = i;
        if (best < 0) return false;
        from = inbox[best].From; data = inbox[best].Data; inbox.RemoveAt(best);
        return true;
    }

    private sealed class Node : ITransport
    {
        private readonly InMemoryHub _hub; private readonly ulong _id;
        public Node(InMemoryHub hub, ulong id) { _hub = hub; _id = id; }
        public string Description => $"InMemory(node {_id})";
        public void Send(ulong peer, byte[] data) => _hub.Deliver(_id, peer, data);
        public bool TryReceive(out ulong peer, out byte[] data) => _hub.TryTake(_id, out peer, out data);
        public void Dispose() { }
    }
}
