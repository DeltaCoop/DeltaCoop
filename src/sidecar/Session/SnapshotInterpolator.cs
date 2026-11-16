namespace DeltaCoop.Sidecar.Session;

/// <summary>
/// Buffers remote PlayerState snapshots and produces a smoothed position for a
/// render time that is deliberately ~interpolationDelay behind the newest snapshot.
/// This hides jitter/loss: we always interpolate between two real snapshots.
///
/// NOTE: The game (GML) runs the authoritative copy of this logic at render time.
/// This C# implementation is the reference + what the self-test validates, and is
/// used when the sidecar is asked to hand ready-to-render positions to the game.
/// </summary>
public sealed class SnapshotInterpolator
{
    private readonly struct Snap
    {
        public readonly double RecvTime;   // local clock when received (seconds)
        public readonly PlayerState State;
        public Snap(double t, PlayerState s) { RecvTime = t; State = s; }
    }

    private readonly List<Snap> _buf = new();
    private readonly double _delay;        // seconds behind newest to render (e.g. 0.10)
    private readonly int _maxBuffer;

    public SnapshotInterpolator(double interpolationDelaySeconds = 0.10, int maxBuffer = 64)
    {
        _delay = interpolationDelaySeconds;
        _maxBuffer = maxBuffer;
    }

    public int Count => _buf.Count;
    public double NewestRecvTime => _buf.Count == 0 ? 0 : _buf[^1].RecvTime;

    public void Add(double now, PlayerState s)
    {
        // Drop out-of-order/duplicate snapshots by TickStamp (older or equal to newest held).
        if (_buf.Count > 0 && s.TickStamp != 0 && s.TickStamp <= _buf[^1].State.TickStamp)
            return;
        _buf.Add(new Snap(now, s));
        if (_buf.Count > _maxBuffer) _buf.RemoveRange(0, _buf.Count - _maxBuffer);
    }

    /// <summary>
    /// Returns the interpolated state for the current clock, or the latest known
    /// state if we cannot interpolate (too few snapshots). hasData=false if empty.
    /// </summary>
    public PlayerState Sample(double now, out bool hasData, out bool extrapolated)
    {
        extrapolated = false;
        if (_buf.Count == 0) { hasData = false; return default; }
        hasData = true;

        double renderTime = now - _delay;

        // Before the oldest snapshot: clamp to oldest.
        if (renderTime <= _buf[0].RecvTime) return _buf[0].State;

        // After the newest: hold newest (we choose NOT to extrapolate position to
        // avoid overshoot artifacts; mark it so callers can detect a stale remote).
        if (renderTime >= _buf[^1].RecvTime) { extrapolated = true; return _buf[^1].State; }

        // Find the bracketing pair [a,b] with a.RecvTime <= renderTime < b.RecvTime.
        for (int i = _buf.Count - 1; i >= 1; i--)
        {
            if (_buf[i - 1].RecvTime <= renderTime)
            {
                var a = _buf[i - 1]; var b = _buf[i];
                double span = b.RecvTime - a.RecvTime;
                double t = span <= 0 ? 0 : (renderTime - a.RecvTime) / span;
                return Lerp(a.State, b.State, (float)t);
            }
        }
        return _buf[0].State;
    }

    private static PlayerState Lerp(PlayerState a, PlayerState b, float t)
    {
        // Only interpolate continuous fields across the SAME room; snap discrete ones.
        bool sameRoom = a.RoomId == b.RoomId;
        // Start from the NEWER snapshot so every discrete field (sprite, scale, room,
        // facing, hp, ...) is carried automatically, then blend only the position.
        // (Listing fields by hand here once dropped image_xscale/yscale, which made
        // remote players render at half size in the Dark World.)
        var r = b;
        if (sameRoom)
        {
            r.X = a.X + (b.X - a.X) * t;
            r.Y = a.Y + (b.Y - a.Y) * t;
        }
        return r;
    }
}
