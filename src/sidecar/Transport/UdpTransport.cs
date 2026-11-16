using System.Net;
using System.Net.Sockets;

namespace DeltaCoop.Sidecar.Transport;

/// <summary>
/// Real UDP transport for loopback (two sidecars on one machine) and LAN testing.
/// For the PoC star-of-2, the host binds a local port and learns the client's
/// endpoint from its first HELLO; the client sends to a known host endpoint.
///
/// This is the stand-in for Steam P2P: when Steam is enabled, a SteamP2PTransport
/// implementing ITransport replaces this with identical semantics.
/// </summary>
public sealed class UdpTransport : ITransport
{
    private readonly UdpClient _udp;
    private IPEndPoint? _peer;             // locked after first receive (host) or set at ctor (client)
    private readonly bool _lockPeerOnReceive;

    public string Description { get; }

    private UdpTransport(UdpClient udp, IPEndPoint? peer, bool lockOnReceive, string desc)
    {
        _udp = udp; _peer = peer; _lockPeerOnReceive = lockOnReceive; Description = desc;
        _udp.Client.Blocking = false;
    }

    /// <summary>Host side: bind localPort, wait to learn the peer from its first packet.</summary>
    public static UdpTransport Host(int localPort)
    {
        var udp = new UdpClient(new IPEndPoint(IPAddress.Any, localPort));
        return new UdpTransport(udp, null, lockOnReceive: true, $"UDP host :{localPort}");
    }

    /// <summary>Client side: send to a known host endpoint.</summary>
    public static UdpTransport Client(string hostAddr, int hostPort)
    {
        var udp = new UdpClient(0); // ephemeral local port
        var ep = new IPEndPoint(IPAddress.Parse(hostAddr), hostPort);
        return new UdpTransport(udp, ep, lockOnReceive: false, $"UDP client -> {hostAddr}:{hostPort}");
    }

    public void Send(byte[] data)
    {
        if (_peer is null) return; // host hasn't learned the client yet
        try { _udp.Send(data, data.Length, _peer); }
        catch (SocketException) { /* transient; UDP is best-effort */ }
    }

    public bool TryReceive(out byte[] data)
    {
        data = Array.Empty<byte>();
        try
        {
            if (_udp.Available <= 0) return false;
            IPEndPoint? from = null;
            data = _udp.Receive(ref from);
            if (_lockPeerOnReceive && from is not null) _peer = from; // learn/refresh client endpoint
            return true;
        }
        catch (SocketException) { return false; }
    }

    public void Dispose() => _udp.Dispose();
}
