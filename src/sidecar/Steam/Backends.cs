using DeltaCoop.Sidecar.Transport;
using Steamworks;

namespace DeltaCoop.Sidecar.Steam;

/// <summary>
/// How players find each other. The runtime above it (lobby rules, session, game
/// link) is identical for every backend — Steam for real play, plain UDP for
/// development, tests and Steam-free LAN play.
/// </summary>
public interface ILobbyBackend : IDisposable
{
    string Kind { get; }
    string LocalName { get; }
    ulong LocalToken { get; }                 // stable identity for reconnects
    ITransport Transport { get; }
    string LobbyId { get; }                   // what the host shares (decimal Steam id or ip:port)
    void Host();
    void Join(string lobbyId);
    void Leave();
    bool Ready { get; }                       // host: lobby exists; client: host address known
    bool Failed { get; }
    ulong HostKey { get; }                    // client: transport key of the host
    void Tick();
    IReadOnlyList<(string id, string name, byte status)> Friends();
    bool Invite(string friendId);
    string TakePendingInvite();               // "" or a lobby id the user accepted an invite for
}

public sealed class SteamBackend : ILobbyBackend
{
    private readonly SteamManager _mgr;
    public SteamBackend(SteamManager mgr) { _mgr = mgr; Transport = new SteamP2PTransport(); }
    public string Kind => "steam";
    public string LocalName => _mgr.LocalName;
    public ulong LocalToken => _mgr.LocalSteamId.m_SteamID;
    public ITransport Transport { get; }
    public string LobbyId => _mgr.Lobby == CSteamID.Nil ? "" : _mgr.Lobby.m_SteamID.ToString();
    public void Host() => _mgr.HostLobby();
    public void Join(string lobbyId) { if (ulong.TryParse(lobbyId.Trim(), out var id) && id != 0) _mgr.JoinLobby(id); else FailedParse = true; }
    private bool FailedParse;
    public void Leave() { _mgr.LeaveLobby(); FailedParse = false; }
    public bool Ready => _mgr.LobbyReady;
    public bool Failed => _mgr.LobbyFailed || FailedParse;
    public ulong HostKey => _mgr.HostId.m_SteamID;
    public void Tick() => _mgr.RunCallbacks();
    public IReadOnlyList<(string id, string name, byte status)> Friends()
        => _mgr.GetFriends().Select(f => (f.id.m_SteamID.ToString(), f.name, f.status)).ToList();
    public bool Invite(string friendId) => ulong.TryParse(friendId.Trim(), out var id) && _mgr.InviteToLobby(new CSteamID(id));
    public string TakePendingInvite() { var l = _mgr.TakePendingJoin(); return l == CSteamID.Nil ? "" : l.m_SteamID.ToString(); }
    public void Dispose() { Transport.Dispose(); _mgr.Dispose(); }
}

/// <summary>Plain UDP: the "lobby id" is the host's ip:port.</summary>
public sealed class UdpBackend : ILobbyBackend
{
    private readonly UdpTransport _udp;
    private readonly int _port;
    private bool _ready, _failed; private ulong _hostKey; private string _lobbyId = "";
    public UdpBackend(int port, string name) { _port = port; _udp = new UdpTransport(port); LocalName = name; LocalToken = unchecked((ulong)Random.Shared.NextInt64() | 1UL); }
    public string Kind => "udp";
    public string LocalName { get; }
    public ulong LocalToken { get; }
    public ITransport Transport => _udp;
    public string LobbyId => _lobbyId;
    public void Host() { _lobbyId = $"127.0.0.1:{_udp.LocalPort}"; _ready = true; _failed = false; }
    public void Join(string lobbyId)
    {
        _failed = !UdpTransport.TryParseKey(lobbyId, 27050, out _hostKey);
        _ready = !_failed; _lobbyId = lobbyId.Trim();
    }
    public void Leave() { _ready = false; _failed = false; _lobbyId = ""; _hostKey = 0; }
    public bool Ready => _ready;
    public bool Failed => _failed;
    public ulong HostKey => _hostKey;
    public void Tick() { }
    public IReadOnlyList<(string id, string name, byte status)> Friends() => Array.Empty<(string, string, byte)>();
    public bool Invite(string friendId) => false;
    public string TakePendingInvite() => "";
    public void Dispose() => _udp.Dispose();
}
