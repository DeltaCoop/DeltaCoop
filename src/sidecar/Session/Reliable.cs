namespace DeltaCoop.Sidecar.Session;

/// <summary>
/// One direction-pair of a reliable, ordered, de-duplicated message stream on top of
/// an unreliable datagram link (one instance per remote peer).
///
///  - every message gets a 16-bit sequence number and is retransmitted until acked;
///  - the receiver delivers strictly in order, buffers what arrives early, drops
///    duplicates, and answers every packet with a cumulative ack;
///  - messages larger than one datagram are split into fragments that share the
///    ordered stream (flag bit0 = "more fragments follow"), so reassembly is trivial.
///
/// Transport-agnostic and clock-injected so it can be tested deterministically.
/// </summary>
public sealed class ReliableChannel
{
    public const int MaxFragment = 1000;      // payload bytes per datagram (Steam unreliable limit is 1200)
    private const int SendWindow = 48;        // max unacked fragments in flight
    private const int RecvWindow = 512;       // how far ahead of "expected" we buffer

    private sealed class Out { public ushort Seq; public byte Flags; public byte Inner; public byte[] Data = Array.Empty<byte>(); public double LastSent = -1; public int Sends; }

    private readonly Queue<Out> _pending = new();           // not yet in flight
    private readonly List<Out> _flight = new();             // sent, unacked (ordered by seq)
    private ushort _nextSeq;                                 // next seq to assign
    private ushort _expected;                                // next seq we want to deliver
    private readonly Dictionary<ushort, (byte flags, byte inner, byte[] data)> _early = new();
    private readonly List<byte> _assembly = new();           // fragments of the message being reassembled
    private bool _ackDue;

    public double Rto = 0.25;                                // retransmit timeout (seconds); caller may tune from RTT
    public int Retransmits { get; private set; }
    public int DuplicatesDropped { get; private set; }
    public int Backlog => _pending.Count + _flight.Count;

    /// <summary>Queue a message (any size) for reliable ordered delivery.</summary>
    public void Enqueue(byte inner, ReadOnlySpan<byte> payload)
    {
        int off = 0;
        do
        {
            int n = Math.Min(MaxFragment, payload.Length - off);
            bool more = off + n < payload.Length;
            _pending.Enqueue(new Out { Seq = _nextSeq++, Flags = (byte)(more ? 1 : 0), Inner = inner, Data = payload.Slice(off, n).ToArray() });
            off += n;
        } while (off < payload.Length);
    }

    /// <summary>Emit datagrams that are due (new + retransmissions) and a pending ack.</summary>
    public void Flush(double now, Action<ushort, byte, byte, byte[]> sendRel, Action<ushort> sendAck)
    {
        while (_flight.Count < SendWindow && _pending.Count > 0) _flight.Add(_pending.Dequeue());
        foreach (var o in _flight)
        {
            if (o.LastSent >= 0 && now - o.LastSent < Rto) continue;
            if (o.Sends > 0) Retransmits++;
            o.LastSent = now; o.Sends++;
            sendRel(o.Seq, o.Flags, o.Inner, o.Data);
        }
        if (_ackDue) { _ackDue = false; sendAck(unchecked((ushort)(_expected - 1))); }
    }

    /// <summary>Peer acknowledged everything up to and including <paramref name="seq"/>.</summary>
    public void OnAck(ushort seq)
    {
        _flight.RemoveAll(o => !After(o.Seq, seq));
    }

    /// <summary>A reliable datagram arrived; complete in-order messages are handed to <paramref name="deliver"/>.</summary>
    public void OnRel(ushort seq, byte flags, byte inner, byte[] data, Action<byte, byte[]> deliver)
    {
        _ackDue = true;                                       // always (re)ack, even duplicates
        if (seq != _expected)
        {
            if (After(seq, _expected) && Distance(_expected, seq) < RecvWindow) _early[seq] = (flags, inner, data);
            else DuplicatesDropped++;
            return;
        }
        Accept(flags, inner, data, deliver);
        while (_early.Remove(_expected, out var e)) Accept(e.flags, e.inner, e.data, deliver);
    }

    private void Accept(byte flags, byte inner, byte[] data, Action<byte, byte[]> deliver)
    {
        _expected++;
        _assembly.AddRange(data);
        if ((flags & 1) != 0) return;                         // more fragments follow
        var msg = _assembly.ToArray(); _assembly.Clear();
        deliver(inner, msg);
    }

    private static int Distance(ushort from, ushort to) => unchecked((ushort)(to - from));
    private static bool After(ushort a, ushort b) => a != b && Distance(b, a) < 32768;   // a is after b (wrap-safe)
}
