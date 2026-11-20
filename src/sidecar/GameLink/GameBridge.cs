using System.Net;
using System.Net.Sockets;
using DeltaCoop.Sidecar.Protocol;
using DeltaCoop.Sidecar.Session;

namespace DeltaCoop.Sidecar.GameLink;

/// <summary>
/// Localhost UDP link between a DELTARUNE process (launcher or chapter) and this
/// sidecar. The game uses GameMaker's built-in network_* functions; everything
/// Steam/peer related stays in the sidecar. The sidecar outlives the launcher ->
/// chapter switch (game_change), so the lobby/session survives it: whichever game
/// context says HELLO last is "the game".
///
/// LOCAL protocol v2 (little-endian; strings are NUL-terminated = GM buffer_string).
/// Full table: docs/PROTOCOL.md.  Lobby ids travel as DECIMAL STRINGS because a
/// 64-bit Steam id does not fit GameMaker's double-precision numbers.
/// </summary>
public sealed class GameBridge : IDisposable
{
    // game -> sidecar
    public const byte GHello = 0x01, GState = 0x02, GCreate = 0x03, GJoin = 0x04, GReady = 0x05, GInvite = 0x06,
                      GPickChar = 0x08, GConfig = 0x09, GStart = 0x0A, GLeave = 0x0B, GMsg = 0x0C, GUnstart = 0x0D, GPrefs = 0x0E, GLog = 0x0F;
    // sidecar -> game
    public const byte SWelcome = 0x81, SUpsert = 0x82, SRemove = 0x83, SLobby = 0x84, SFriends = 0x85, SMsg = 0x86, SPeer = 0x87, SPrefs = 0x88, SDiag = 0x89;
    public const byte LocalProtoVersion = 2;

    /// <summary>A decoded command from the game.</summary>
    public readonly record struct Command(byte Op, byte A, byte B, byte C, byte D, byte E, string Text, byte[] Data);

    private readonly UdpClient _udp;
    private IPEndPoint? _game;
    public bool GameConnected => _game is not null;
    public PlayerState LatestLocal { get; private set; }
    public bool HasLocal { get; private set; }
    public byte GameContext { get; private set; }       // 0 launcher, 1 chapter
    public byte GameChapter { get; private set; }
    public int HelloCount { get; private set; }         // bumps whenever a game context (re)announces itself
    public readonly Queue<Command> Commands = new();

    public GameBridge(int listenPort)
    {
        _udp = new UdpClient(new IPEndPoint(IPAddress.Loopback, listenPort));
        _udp.Client.Blocking = false;
        try { _udp.Client.IOControl(unchecked((int)0x9800000C), new byte[] { 0 }, null); } catch { }
    }

    /// <summary>Drain datagrams from the game. Returns true if a new local player state arrived.</summary>
    public bool Pump()
    {
        bool gotState = false;
        try
        {
            while (_udp.Available > 0)
            {
                IPEndPoint? from = null;
                var data = _udp.Receive(ref from);
                // GameMaker's network_send_udp prepends a 12-byte header (0xDEADC0DE, 12, size).
                int off = 0;
                if (data.Length >= 12 && data[0] == 0xDE && data[1] == 0xC0 && data[2] == 0xAD && data[3] == 0xDE) off = 12;
                if (data.Length < off + 1) continue;
                byte op = data[off];
                var r = new ByteReader(data.AsSpan(off + 1));
                try
                {
                    switch (op)
                    {
                        case GHello:
                            _game = from;
                            _ = r.U8(); GameContext = r.Remaining > 0 ? r.U8() : (byte)1; GameChapter = r.Remaining > 0 ? r.U8() : (byte)0;
                            HelloCount++; HasLocal = false;
                            break;
                        case GState:
                            _game = from;
                            LatestLocal = new PlayerState
                            {
                                X = r.F32(), Y = r.F32(), RoomId = r.U16(), Facing = r.U8(), MoveState = r.U8(),
                                SpriteIndex = r.U16(), ImageIndex = r.F32(), XScale = r.F32(), YScale = r.F32(), Hp = r.U16()
                            };
                            HasLocal = true; gotState = true;
                            break;
                        case GCreate: case GStart: case GLeave: case GUnstart:
                            Commands.Enqueue(new Command(op, 0, 0, 0, 0, 0, "", Array.Empty<byte>())); break;
                        case GJoin: case GInvite: case GPrefs: case GLog:
                            Commands.Enqueue(new Command(op, 0, 0, 0, 0, 0, r.CStr(), Array.Empty<byte>())); break;
                        case GReady: case GPickChar:
                            Commands.Enqueue(new Command(op, r.U8(), 0, 0, 0, 0, "", Array.Empty<byte>())); break;
                        case GConfig:
                        {
                            byte ch = r.U8(), slot = r.U8(), cmask = r.U8(), pmask = r.U8(), perm = r.U8();
                            Commands.Enqueue(new Command(op, ch, slot, cmask, pmask, perm, r.CStr(), Array.Empty<byte>()));
                            break;
                        }
                        case GMsg:
                        {
                            byte reliable = r.U8(), target = r.U8();
                            Commands.Enqueue(new Command(op, reliable, target, 0, 0, 0, "", r.Rest()));
                            break;
                        }
                    }
                }
                catch (FormatException) { /* ignore a malformed datagram */ }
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

    public void SendPrefs(string json) => SendToGame(w => { w.U8(SPrefs); w.CStr(json); });

    /// <summary>0x89 (once a second, for the debug overlay): s32 RTT in ms (-1 = not measured), backend, our id
    /// text, then per peer: pid, link text.</summary>
    public void SendDiag(int rttMs, string backend, string localId, IReadOnlyList<(byte pid, string link)> peers) => SendToGame(w =>
    {
        int n = Math.Min(peers.Count, 8);
        w.U8(SDiag); w.U32(unchecked((uint)rttMs)); w.CStr(backend); w.CStr(localId);
        w.U8((byte)n);
        for (int i = 0; i < n; i++) { w.U8(peers[i].pid); w.CStr(peers[i].link); }
    });

    public void SendRemove(byte pid) => SendToGame(w => { w.U8(SRemove); w.U8(pid); });
    public void SendPeerEvent(byte pid, bool joined) => SendToGame(w => { w.U8(SPeer); w.U8(pid); w.U8(joined ? (byte)1 : (byte)0); });
    public void SendGameMsg(byte fromPid, byte[] payload) => SendToGame(w => { w.U8(SMsg); w.U8(fromPid); w.Bytes(payload); });

    public void SendLobby(string lobbyId, byte role, byte phase, byte selfId, string status, string backend, LobbyModel l) => SendToGame(w =>
    {
        w.U8(SLobby);
        w.CStr(lobbyId); w.U8(role); w.U8(phase); w.U8(selfId);
        w.U8(l.Chapter); w.U8(unchecked((byte)l.SaveSlot)); w.U8(l.CharMask); w.U8(l.PartyMask);
        w.U8(l.Flags); w.U8(l.StartNonce);
        w.CStr(l.SaveLabel); w.CStr(status); w.CStr(backend);
        w.U8((byte)l.Members.Count);
        foreach (var m in l.Members)
        {
            w.U8(m.Pid); w.U8(m.Char); w.U8((byte)((m.Ready ? 1 : 0) | (m.Online ? 2 : 0))); w.CStr(m.Name);
        }
    });

    /// <summary>0x85: count, then per friend id, name, status (2 playing this game, 1 online, 0 offline).</summary>
    public void SendFriends(IReadOnlyList<(string id, string name, byte status)> friends) => SendToGame(w =>
    {
        int n = Math.Min(friends.Count, 100);
        w.U8(SFriends);
        w.U8((byte)n);
        for (int i = 0; i < n; i++) { w.CStr(friends[i].id); w.CStr(friends[i].name); w.U8(friends[i].status); }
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
