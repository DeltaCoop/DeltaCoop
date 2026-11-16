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
///     0x01 HELLO   : u8 localProtoVer
///     0x02 STATE   : f32 x, f32 y, u16 room, u8 facing, u8 move, u16 sprite, f32 image, f32 xscale, f32 yscale, u16 hp
///   sidecar -> game:
///     0x81 WELCOME : u8 localPlayerId
///     0x82 UPSERT  : u8 pid, u8 online, f32 x, f32 y, u16 room, u8 facing, u8 move, u16 sprite, f32 image, f32 xscale, f32 yscale, u16 hp
///     0x83 REMOVE  : u8 pid
/// NOTE: runtime path — exercised with the patched game, NOT in the offline self-test.
/// </summary>
public sealed class GameBridge : IDisposable
{
    public const byte GHello = 0x01, GState = 0x02;
    public const byte SWelcome = 0x81, SUpsert = 0x82, SRemove = 0x83;
    public const byte LocalProtoVersion = 1;

    private readonly UdpClient _udp;
    private IPEndPoint? _game;         // learned from the game's first packet
    public bool GameConnected => _game is not null;
    public PlayerState LatestLocal { get; private set; }
    public bool HasLocal { get; private set; }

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

    private void SendToGame(Action<ByteWriter> body)
    {
        if (_game is null) return;
        var w = new ByteWriter(); body(w);
        var bytes = w.ToArray();
        try { _udp.Send(bytes, bytes.Length, _game); } catch (SocketException) { }
    }

    public void Dispose() => _udp.Dispose();
}
