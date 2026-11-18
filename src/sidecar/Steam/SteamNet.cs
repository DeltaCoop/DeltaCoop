using System.Linq;
using DeltaCoop.Sidecar.Session;
using DeltaCoop.Sidecar.Transport;
using Steamworks;

namespace DeltaCoop.Sidecar.Steam;

/// <summary>
/// Steam lobby + P2P manager (classic ISteamNetworking P2P, which the two-machine
/// tests proved stable). Host creates a lobby; clients join it by id or by accepting
/// an invite and address the lobby owner. Peer key = SteamID.
///
/// Requires Steam running, steam_appid.txt + a flat-API steam_api64.dll beside the exe.
/// </summary>
public sealed class SteamManager : IDisposable
{
    private Callback<P2PSessionRequest_t>? _cbP2P;
    private Callback<GameLobbyJoinRequested_t>? _cbJoinReq;
    private CallResult<LobbyCreated_t>? _crCreate;
    private CallResult<LobbyEnter_t>? _crEnter;

    public bool Initialized { get; private set; }
    public CSteamID LocalSteamId { get; private set; } = CSteamID.Nil;
    public CSteamID Lobby { get; private set; } = CSteamID.Nil;
    public CSteamID HostId { get; private set; } = CSteamID.Nil;     // lobby owner (client side)
    public bool LobbyReady { get; private set; }
    public bool LobbyFailed { get; private set; }
    public CSteamID PendingJoinLobby { get; private set; } = CSteamID.Nil;

    public Action<string>? OnLog;
    public string LocalName => Initialized ? SteamFriends.GetPersonaName() : "";

    public bool Init()
    {
        try
        {
            if (!SteamAPI.Init())
            {
                OnLog?.Invoke("SteamAPI.Init() FAILED (is Steam running? steam_appid.txt + steam_api64.dll present?)");
                return false;
            }
        }
        catch (Exception e)
        {
            OnLog?.Invoke("SteamAPI.Init() threw: " + e.GetType().Name + ": " + e.Message);
            return false;
        }
        Initialized = true;
        LocalSteamId = SteamUser.GetSteamID();
        _cbP2P = Callback<P2PSessionRequest_t>.Create(r =>
        {
            SteamNetworking.AcceptP2PSessionWithUser(r.m_steamIDRemote);
            OnLog?.Invoke($"P2P session from {r.m_steamIDRemote} accepted");
        });
        _cbJoinReq = Callback<GameLobbyJoinRequested_t>.Create(r =>
        {
            PendingJoinLobby = r.m_steamIDLobby;
            OnLog?.Invoke($"invite accepted -> lobby {r.m_steamIDLobby.m_SteamID}");
        });
        OnLog?.Invoke($"Steam initialized as {LocalName} ({LocalSteamId})");
        return true;
    }

    public CSteamID TakePendingJoin() { var v = PendingJoinLobby; PendingJoinLobby = CSteamID.Nil; return v; }

    public void HostLobby(int maxMembers = LobbyModel.MaxPlayers)
    {
        LobbyReady = false; LobbyFailed = false;
        _crCreate = CallResult<LobbyCreated_t>.Create((e, fail) =>
        {
            if (fail || e.m_eResult != EResult.k_EResultOK) { LobbyFailed = true; OnLog?.Invoke($"CreateLobby failed: {e.m_eResult}"); return; }
            Lobby = new CSteamID(e.m_ulSteamIDLobby);
            HostId = LocalSteamId;
            LobbyReady = true;
            SteamMatchmaking.SetLobbyData(Lobby, "deltacoop", "1");
            OnLog?.Invoke($"LOBBY CREATED id={Lobby.m_SteamID}");
        });
        _crCreate.Set(SteamMatchmaking.CreateLobby(ELobbyType.k_ELobbyTypeFriendsOnly, maxMembers));
        OnLog?.Invoke("creating lobby...");
    }

    public void JoinLobby(ulong lobbyId)
    {
        LobbyReady = false; LobbyFailed = false;
        _crEnter = CallResult<LobbyEnter_t>.Create((e, fail) =>
        {
            if (fail || e.m_EChatRoomEnterResponse != (uint)EChatRoomEnterResponse.k_EChatRoomEnterResponseSuccess)
            { LobbyFailed = true; OnLog?.Invoke($"JoinLobby failed (response {e.m_EChatRoomEnterResponse})"); return; }
            Lobby = new CSteamID(e.m_ulSteamIDLobby);
            HostId = SteamMatchmaking.GetLobbyOwner(Lobby);
            LobbyReady = true;
            OnLog?.Invoke($"JOINED lobby {Lobby.m_SteamID}; host={HostId.m_SteamID}");
        });
        _crEnter.Set(SteamMatchmaking.JoinLobby(new CSteamID(lobbyId)));
        OnLog?.Invoke($"joining lobby {lobbyId}...");
    }

    public void LeaveLobby()
    {
        if (Lobby != CSteamID.Nil) { SteamMatchmaking.LeaveLobby(Lobby); OnLog?.Invoke($"left lobby {Lobby.m_SteamID}"); }
        Lobby = CSteamID.Nil; HostId = CSteamID.Nil; LobbyReady = false; LobbyFailed = false;
    }

    public List<(CSteamID id, string name, bool online)> GetOnlineFriends(int max = 12)
    {
        var list = new List<(CSteamID, string, bool)>();
        if (!Initialized) return list;
        int fc = SteamFriends.GetFriendCount(EFriendFlags.k_EFriendFlagImmediate);
        for (int i = 0; i < fc && list.Count < max; i++)
        {
            var fid = SteamFriends.GetFriendByIndex(i, EFriendFlags.k_EFriendFlagImmediate);
            if (SteamFriends.GetFriendPersonaState(fid) == EPersonaState.k_EPersonaStateOffline) continue;
            list.Add((fid, SteamFriends.GetFriendPersonaName(fid), true));
        }
        return list;
    }

    /// <summary>
    /// Every friend with an activity status for the lobby's invite list:
    /// 2 = playing this application (the app id Steam was started with - Spacewar 480 for the
    /// test package), 1 = online, 0 = offline. Sorted: playing first, then online, offline last;
    /// by name inside each group (stable, so the list does not jump between refreshes).
    /// </summary>
    public List<(CSteamID id, string name, byte status)> GetFriends(int max = 100)
    {
        var list = new List<(CSteamID id, string name, byte status)>();
        if (!Initialized) return list;
        uint app = SteamUtils.GetAppID().m_AppId;
        int fc = SteamFriends.GetFriendCount(EFriendFlags.k_EFriendFlagImmediate);
        for (int i = 0; i < fc; i++)
        {
            var fid = SteamFriends.GetFriendByIndex(i, EFriendFlags.k_EFriendFlagImmediate);
            byte st = 0;
            if (SteamFriends.GetFriendPersonaState(fid) != EPersonaState.k_EPersonaStateOffline) st = 1;
            if (SteamFriends.GetFriendGamePlayed(fid, out FriendGameInfo_t g) && g.m_gameID.AppID().m_AppId == app) st = 2;
            list.Add((fid, SteamFriends.GetFriendPersonaName(fid), st));
        }
        return FriendOrder.Sort(list).Take(max).ToList();
    }

    public bool InviteToLobby(CSteamID friend)
    {
        if (Lobby == CSteamID.Nil) return false;
        bool ok = SteamMatchmaking.InviteUserToLobby(Lobby, friend);
        OnLog?.Invoke($"InviteUserToLobby -> {ok}");
        return ok;
    }

    public void RunCallbacks() { if (Initialized) SteamAPI.RunCallbacks(); }
    public void Dispose() { if (Initialized) { LeaveLobby(); SteamAPI.Shutdown(); } }
}

/// <summary>ITransport over Steam P2P. Peer key = SteamID (64-bit).</summary>
public sealed class SteamP2PTransport : ITransport
{
    public string Description => "SteamP2P";

    public void Send(ulong peer, byte[] data)
    {
        if (peer == 0) return;
        SteamNetworking.SendP2PPacket(new CSteamID(peer), data, (uint)data.Length, EP2PSend.k_EP2PSendUnreliable);
    }

    public bool TryReceive(out ulong peer, out byte[] data)
    {
        peer = 0; data = Array.Empty<byte>();
        if (!SteamNetworking.IsP2PPacketAvailable(out uint size) || size == 0) return false;
        var buf = new byte[size];
        if (!SteamNetworking.ReadP2PPacket(buf, size, out uint read, out CSteamID sender)) return false;
        peer = sender.m_SteamID;
        data = read == (uint)buf.Length ? buf : buf[..(int)read];
        return true;
    }

    public void Dispose() { }
}
