using System.Net;
using System.Net.Sockets;

namespace DeltaCoop.Sidecar.Transport;

/// <summary>
/// Plain UDP transport (loopback / LAN / port-forwarded). Peer key = IPv4 address
/// in the high 32 bits, port in the low 16. Used for development and as a
/// Steam-free fallback; the session layer is identical to the Steam path.
/// </summary>
public sealed class UdpTransport : ITransport
{
    private readonly UdpClient _udp;
    public string Description { get; }
    public int LocalPort => ((IPEndPoint)_udp.Client.LocalEndPoint!).Port;

    public UdpTransport(int localPort)
    {
        _udp = new UdpClient(new IPEndPoint(IPAddress.Any, localPort));
        _udp.Client.Blocking = false;
        // Windows: ignore ICMP "port unreachable" resets so a dead peer can't kill the socket.
        try { _udp.Client.IOControl(unchecked((int)0x9800000C), new byte[] { 0 }, null); } catch { }
        Description = $"UDP :{LocalPort}";
    }

    public static ulong Key(IPEndPoint ep)
    {
        var b = ep.Address.MapToIPv4().GetAddressBytes();
        ulong ip = ((ulong)b[0] << 24) | ((ulong)b[1] << 16) | ((ulong)b[2] << 8) | b[3];
        return (ip << 16) | (ushort)ep.Port;
    }

    public static IPEndPoint EndPoint(ulong key)
    {
        uint ip = (uint)(key >> 16);
        var addr = new IPAddress(new[] { (byte)(ip >> 24), (byte)(ip >> 16), (byte)(ip >> 8), (byte)ip });
        return new IPEndPoint(addr, (int)(key & 0xFFFF));
    }

    /// <summary>Parse "host:port" (or "host", default port) into a peer key.</summary>
    public static bool TryParseKey(string s, int defaultPort, out ulong key)
    {
        key = 0;
        s = s.Trim();
        string host = s; int port = defaultPort;
        int c = s.LastIndexOf(':');
        if (c > 0) { host = s[..c]; if (!int.TryParse(s[(c + 1)..], out port)) return false; }
        if (!IPAddress.TryParse(host, out var addr))
        {
            try { addr = Dns.GetHostAddresses(host).FirstOrDefault(a => a.AddressFamily == AddressFamily.InterNetwork); }
            catch { addr = null; }
            if (addr is null) return false;
        }
        key = Key(new IPEndPoint(addr, port));
        return true;
    }

    public void Send(ulong peer, byte[] data)
    {
        try { _udp.Send(data, data.Length, EndPoint(peer)); }
        catch (SocketException) { /* best-effort */ }
    }

    public bool TryReceive(out ulong peer, out byte[] data)
    {
        peer = 0; data = Array.Empty<byte>();
        try
        {
            if (_udp.Available <= 0) return false;
            IPEndPoint? from = null;
            data = _udp.Receive(ref from);
            if (from is null) return false;
            peer = Key(from);
            return true;
        }
        catch (SocketException) { return false; }
    }

    public void Dispose() => _udp.Dispose();
}
