using DeltaCoop.Sidecar.Transport;
using Steamworks;

namespace DeltaCoop.Sidecar.Steam;

/// <summary>
/// Steam lobby + P2P manager. Host creates a lobby and learns the client from the
/// first P2P session request; client joins a lobby by id and targets the owner.
/// Uses the classic ISteamNetworking P2P API (stable, simple) for the PoC; a later
/// pass can move to ISteamNetworkingSockets/SDR behind the same ITransport.
///
/// Requires: Steam running, steam_appid.txt (e.g. 480) + steam_api64.dll beside the
/// sidecar exe. Call RunCallbacks() every service tick.
/// </summary>
public sealed class SteamManager : IDisposable
{
    private Callback<P2PSessionRequest_t>? _cbP2P;
    private Callback<GameLobbyJoinRequested_t>? _cbJoinReq;
    private CallResult<LobbyCreated_t>? _crCreate;
    private CallResult<LobbyEnter_t>? _crEnter;

    /// <summary>Set when the user accepts a Steam invite; the menu runtime auto-joins it.</summary>
    public CSteamID PendingJoinLobby { get; private set; } = CSteamID.Nil;
    public CSteamID TakePendingJoin() { var v = PendingJoinLobby; PendingJoinLobby = CSteamID.Nil; return v; }

    public bool Initialized { get; private set; }
    public bool IsHost { get; private set; }
    public CSteamID LocalSteamId { get; private set; } = CSteamID.Nil;
    public CSteamID Lobby { get; private set; } = CSteamID.Nil;
    public CSteamID Peer { get; private set; } = CSteamID.Nil;
    public bool LobbyReady { get; private set; }

    public Action<string>? OnLog;

    public string LocalName => Initialized ? SteamFriends.GetPersonaName() : "";
    public string PeerName => (Initialized && Peer != CSteamID.Nil) ? SteamFriends.GetFriendPersonaName(Peer) : "";

    public bool Init()
    {
        if (!SteamAPI.Init())
        {
            OnLog?.Invoke("SteamAPI.Init() FAILED (is Steam running? steam_appid.txt + steam_api64.dll present?)");
            return false;
        }
        Initialized = true;
        LocalSteamId = SteamUser.GetSteamID();
        _cbP2P = Callback<P2PSessionRequest_t>.Create(r =>
        {
            // Accept any inbound session; lock the peer if we don't have one yet.
            SteamNetworking.AcceptP2PSessionWithUser(r.m_steamIDRemote);
            if (Peer == CSteamID.Nil) { Peer = r.m_steamIDRemote; OnLog?.Invoke($"P2P session from {r.m_steamIDRemote} accepted"); }
        });
        // A friend accepting our Steam invite (or launching with +connect_lobby) raises this.
        _cbJoinReq = Callback<GameLobbyJoinRequested_t>.Create(r =>
        {
            PendingJoinLobby = r.m_steamIDLobby;
            OnLog?.Invoke($"invite accepted -> join lobby {r.m_steamIDLobby.m_SteamID}");
        });
        OnLog?.Invoke($"Steam initialized as {SteamFriends.GetPersonaName()} ({SteamUser.GetSteamID()})");
        return true;
    }

    /// <summary>Online friends (Steamworks, no overlay needed), most-available first.</summary>
    public List<(CSteamID id, string name, bool online)> GetOnlineFriends(int max = 12)
    {
        var list = new List<(CSteamID, string, bool)>();
        if (!Initialized) return list;
        int fc = SteamFriends.GetFriendCount(EFriendFlags.k_EFriendFlagImmediate);
        for (int i = 0; i < fc; i++)
        {
            var fid = SteamFriends.GetFriendByIndex(i, EFriendFlags.k_EFriendFlagImmediate);
            var st = SteamFriends.GetFriendPersonaState(fid);
            if (st == EPersonaState.k_EPersonaStateOffline) continue;
            list.Add((fid, SteamFriends.GetFriendPersonaName(fid), true));
            if (list.Count >= max) break;
        }
        return list;
    }

    /// <summary>Invite a friend to our lobby by SteamID (no overlay required).</summary>
    public bool InviteToLobby(CSteamID friend)
    {
        if (Lobby == CSteamID.Nil) return false;
        bool ok = SteamMatchmaking.InviteUserToLobby(Lobby, friend);
        OnLog?.Invoke($"InviteUserToLobby({friend.m_SteamID}) -> {ok}");
        return ok;
    }

    public void HostLobby(int maxMembers = 3)
    {
        IsHost = true;
        _crCreate = CallResult<LobbyCreated_t>.Create((e, fail) =>
        {
            if (fail || e.m_eResult != EResult.k_EResultOK) { OnLog?.Invoke($"CreateLobby failed: {e.m_eResult}"); return; }
            Lobby = new CSteamID(e.m_ulSteamIDLobby);
            LobbyReady = true;
            SteamMatchmaking.SetLobbyData(Lobby, "deltacoop", "1");
            OnLog?.Invoke($"LOBBY CREATED id={Lobby.m_SteamID}  (share this id for the client to join)");
        });
        var call = SteamMatchmaking.CreateLobby(ELobbyType.k_ELobbyTypeFriendsOnly, maxMembers);
        _crCreate.Set(call);
        OnLog?.Invoke("creating lobby...");
    }

    public void JoinLobby(ulong lobbyId)
    {
        IsHost = false;
        _crEnter = CallResult<LobbyEnter_t>.Create((e, fail) =>
        {
            if (fail) { OnLog?.Invoke("JoinLobby failed"); return; }
            Lobby = new CSteamID(e.m_ulSteamIDLobby);
            Peer = SteamMatchmaking.GetLobbyOwner(Lobby);   // host is the lobby owner
            LobbyReady = true;
            OnLog?.Invoke($"JOINED lobby {Lobby.m_SteamID}; host(peer)={Peer.m_SteamID}");
        });
        var call = SteamMatchmaking.JoinLobby(new CSteamID(lobbyId));
        _crEnter.Set(call);
        OnLog?.Invoke($"joining lobby {lobbyId}...");
    }

    public void NotePeer(CSteamID sender) { if (Peer == CSteamID.Nil) Peer = sender; }

    public void RunCallbacks() { if (Initialized) SteamAPI.RunCallbacks(); }

    public void Dispose() { if (Initialized) SteamAPI.Shutdown(); }
}

/// <summary>ITransport over Steam P2P (ISteamNetworking). Peer is resolved by SteamManager.</summary>
public sealed class SteamP2PTransport : ITransport
{
    private readonly SteamManager _mgr;
    public string Description => "SteamP2P";

    public SteamP2PTransport(SteamManager mgr) { _mgr = mgr; }

    public void Send(byte[] data)
    {
        var peer = _mgr.Peer;
        if (peer == CSteamID.Nil) return;
        SteamNetworking.SendP2PPacket(peer, data, (uint)data.Length, EP2PSend.k_EP2PSendUnreliable);
    }

    public bool TryReceive(out byte[] data)
    {
        data = Array.Empty<byte>();
        if (!SteamNetworking.IsP2PPacketAvailable(out uint size) || size == 0) return false;
        var buf = new byte[size];
        if (SteamNetworking.ReadP2PPacket(buf, size, out uint read, out CSteamID sender))
        {
            _mgr.NotePeer(sender);
            data = (read == (uint)buf.Length) ? buf : buf[..(int)read];
            return true;
        }
        return false;
    }

    public void Dispose() { }
}
