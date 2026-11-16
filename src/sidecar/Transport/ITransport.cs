namespace DeltaCoop.Sidecar.Transport;

/// <summary>
/// A datagram link to the single peer (PoC = star of 2; host has one client).
/// Unreliable, unordered, message-framed. Gameplay never touches this directly —
/// NetSession is the only consumer, so the transport can be swapped (InMemory for
/// tests, UDP for loopback/LAN, Steam P2P later) without changing sync code.
/// </summary>
public interface ITransport : IDisposable
{
    /// <summary>Send one datagram to the peer. Fire-and-forget; loss is allowed.</summary>
    void Send(byte[] data);

    /// <summary>Non-blocking poll for one received datagram. Returns false if none ready.</summary>
    bool TryReceive(out byte[] data);

    /// <summary>Human-readable description for logs.</summary>
    string Description { get; }
}
