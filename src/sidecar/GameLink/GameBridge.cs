using System.Net;
using System.Net.Sockets;
using DeltaCoop.Sidecar.Protocol;
using DeltaCoop.Sidecar.Session;

namespace DeltaCoop.Sidecar.GameLink;

/// <summary>
/// Localhost UDP bridge between the DELTARUNE game instance and this sidecar.
/// The game (GML obj_mp_net) uses built-in network_* functions to exchange compact
/// binary messages with the sidecar on 127.0.0.1. This keeps all Steam/peer code in
/// the sidecar; the game only knows "send my state, receive remote states".
///
/// LOCAL protocol (distinct from the peer Wire protocol), little-endian:
///   game -> sidecar:
///     0x01 HELLO       : u8 localProtoVer
///     0x02 STATE       : f32 x, f32 y, u16 room, u8 facing, u8 move, u16 sprite, f32 image, f32 xscale, f32 yscale, u16 hp
///     0x03 CREATELOBBY : (no args)                -> ask the sidecar to host a Steam lobby
///     0x04 JOINLOBBY   : cstr lobbyIdDecimal      -> ask the sidecar to join a lobby by id
///     0x05 SETREADY    : u8 ready                 -> set local lobby readiness
///   sidecar -> game:
///     0x81 WELCOME : u8 localPlayerId
///     0x82 UPSERT  : u8 pid, u8 online, f32 x, f32 y, u16 room, u8 facing, u8 move, u16 sprite, f32 image, f32 xscale, f32 yscale, u16 hp
///     0x83 REMOVE  : u8 pid
///     0x84 LOBBY   : cstr lobbyIdDecimal, u8 role(0 none/1 host/2 client), u8 phase(0 idle/1 creating/
///                    2 hosting/3 joining/4 connected), u8 selfReady, u8 selfId, cstr selfName,
///                    u8 count, { u8 pid, u8 online, u8 ready, cstr name } * count
/// Lobby ids are sent as DECIMAL STRINGS: a Steam lobby id is a 64-bit value that
/// exceeds GameMaker's double precision, so it is never a number on the game side.
/// NOTE: runtime path — exercised with the patched game, NOT in the offline self-test.
/// </summary>
public sealed class GameBridge : IDisposable
{
    public const byte GHello = 0x01, GState = 0x02, GCreateLobby = 0x03, GJoinLobby = 0x04, GSetReady = 0x05,
                      GInvite = 0x06, GRefreshFriends = 0x07;
    public const byte SWelcome = 0x81, SUpsert = 0x82, SRemove = 0x83, SLobby = 0x84, SFriends = 0x85;
    public const byte LocalProtoVersion = 1;

    private readonly UdpClient _udp;
    private IPEndPoint? _game;         // learned from the game's first packet
    public bool GameConnected => _game is not null;
    public PlayerState LatestLocal { get; private set; }
    public bool HasLocal { get; private set; }

    // One-shot inbound lobby commands from the game (consumed by the menu runtime).
    private bool _createReq;
    private string? _joinReq;
    private bool _readyReq, _readyPending;
    private string? _inviteReq;
    private bool _refreshReq;
    public bool TakeCreateLobby() { bool v = _createReq; _createReq = false; return v; }
    public bool TryTakeJoin(out string lobbyId) { lobbyId = _joinReq ?? ""; bool v = _joinReq is not null; _joinReq = null; return v; }
    public bool TryTakeReady(out bool ready) { ready = _readyReq; bool v = _readyPending; _readyPending = false; return v; }
    public bool TryTakeInvite(out string friendId) { friendId = _inviteReq ?? ""; bool v = _inviteReq is not null; _inviteReq = null; return v; }
    public bool TakeRefreshFriends() { bool v = _refreshReq; _refreshReq = false; return v; }

    public GameBridge(int listenPort)
    {
        _udp = new UdpClient(new IPEndPoint(IPAddress.Loopback, listenPort));
        _udp.Client.Blocking = false;
    }

    /// <summary>Drain messages from the game. Returns true if a new local state arrived.</summary>
    public bool Pump()
    {
        bool gotState = false;
        try
        {
            while (_udp.Available > 0)
            {
                IPEndPoint? from = null;
                var data = _udp.Receive(ref from);
                _game = from;
                // GameMaker's network_send_udp prepends a 12-byte header
                // (magic 0xDEADC0DE + size). Strip it; the game's own receive path
                // is raw, so sidecar->game stays headerless.
                int off = 0;
                if (data.Length >= 12 && data[0] == 0xDE && data[1] == 0xC0 && data[2] == 0xAD && data[3] == 0xDE)
                    off = 12;
                if (data.Length < off + 1) continue;
                byte op = data[off];
                var r = new ByteReader(data.AsSpan(off + 1));
                switch (op)
                {
                    case GHello: /* u8 ver */ break;
                    case GCreateLobby: _createReq = true; break;
                    case GJoinLobby:
                        try { _joinReq = r.CStr(); } catch (FormatException) { }
                        break;
                    case GSetReady:
                        try { _readyReq = r.U8() != 0; _readyPending = true; } catch (FormatException) { }
                        break;
                    case GInvite:
                        try { _inviteReq = r.CStr(); } catch (FormatException) { }
                        break;
                    case GRefreshFriends: _refreshReq = true; break;
                    case GState:
                        try
                        {
                            LatestLocal = new PlayerState
                            {
                                X = r.F32(), Y = r.F32(), RoomId = r.U16(), Facing = r.U8(), MoveState = r.U8(),
                                SpriteIndex = r.U16(), ImageIndex = r.F32(), XScale = r.F32(), YScale = r.F32(), Hp = r.U16()
                            };
                            HasLocal = true; gotState = true;
                        }
                        catch (FormatException) { /* ignore malformed */ }
                        break;
                }
            }
        }
        catch (SocketException) { }
        return gotState;
    }

    public void SendWelcome(byte localId) => SendToGame(w => { w.U8(SWelcome); w.U8(localId); });

    public void SendUpsert(byte pid, bool online, PlayerState s) => SendToGame(w =>
    {
        w.U8(SUpsert); w.U8(pid); w.U8(online ? (byte)1 : (byte)0);
        w.F32(s.X); w.F32(s.Y); w.U16(s.RoomId); w.U8(s.Facing); w.U8(s.MoveState);
        w.U16(s.SpriteIndex); w.F32(s.ImageIndex); w.F32(s.XScale); w.F32(s.YScale); w.U16(s.Hp);
    });

    public void SendRemove(byte pid) => SendToGame(w => { w.U8(SRemove); w.U8(pid); });

    public readonly record struct LobbyMember(byte Pid, bool Online, bool Ready, string Name);

    public void SendLobbyState(string lobbyIdDecimal, byte role, byte phase, bool selfReady, byte selfId,
                               string selfName, IReadOnlyList<LobbyMember> members) => SendToGame(w =>
    {
        w.U8(SLobby);
        w.CStr(lobbyIdDecimal ?? "");
        w.U8(role); w.U8(phase); w.U8(selfReady ? (byte)1 : (byte)0); w.U8(selfId); w.CStr(selfName ?? "");
        w.U8((byte)members.Count);
        foreach (var m in members)
        { w.U8(m.Pid); w.U8(m.Online ? (byte)1 : (byte)0); w.U8(m.Ready ? (byte)1 : (byte)0); w.CStr(m.Name ?? ""); }
    });

    public readonly record struct Friend(string IdDecimal, string Name, bool Online);

    public void SendFriends(IReadOnlyList<Friend> friends) => SendToGame(w =>
    {
        w.U8(SFriends);
        w.U8((byte)Math.Min(friends.Count, 255));
        foreach (var f in friends) { w.CStr(f.IdDecimal ?? ""); w.CStr(f.Name ?? ""); w.U8(f.Online ? (byte)1 : (byte)0); }
    });

    private void SendToGame(Action<ByteWriter> body)
    {
        if (_game is null) return;
        var w = new ByteWriter(); body(w);
        var bytes = w.ToArray();
        try { _udp.Send(bytes, bytes.Length, _game); } catch (SocketException) { }
    }

    public void Dispose() => _udp.Dispose();
}
