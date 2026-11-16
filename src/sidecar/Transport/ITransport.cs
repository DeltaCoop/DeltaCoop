namespace DeltaCoop.Sidecar.Transport;

/// <summary>
/// Datagram transport addressed by an opaque 64-bit peer key (a SteamID for Steam,
/// an endpoint id for UDP, a node id in memory). Unreliable and unordered: the
/// session layer adds reliability where it needs it. One host talks to N clients
/// through the same transport; a client only ever talks to the host.
/// </summary>
public interface ITransport : IDisposable
{
    void Send(ulong peer, byte[] data);
    bool TryReceive(out ulong peer, out byte[] data);
    string Description { get; }
}
