using DeltaCoop.Sidecar.Protocol;

namespace DeltaCoop.Sidecar.Session;

/// <summary>
/// Per-player synchronized state. Deliberately small (fits one unreliable packet).
/// Extend here as new synced fields are needed (soul colour, battle state, ...).
/// </summary>
public struct PlayerState
{
    public float X;
    public float Y;
    public ushort RoomId;
    public byte Facing;       // 0=down 1=up 2=left 3=right (DELTARUNE convention, to confirm)
    public byte MoveState;    // 0=idle 1=walk 2=run
    public ushort SpriteIndex;
    public float ImageIndex;  // animation frame (float; GM image_index is real)
    // obj_mainchara sets image_xscale/yscale = 2 in the dark world (confirmed by
    // decompiling its Create event) and 1 in the light world; the draw uses them.
    // We transmit the actual local values so the remote is the correct SIZE in both.
    public float XScale;
    public float YScale;
    public ushort Hp;
    public uint TickStamp;    // sender's local tick when sampled (for interpolation ordering)

    public void Write(ByteWriter w)
    {
        w.F32(X); w.F32(Y); w.U16(RoomId); w.U8(Facing); w.U8(MoveState);
        w.U16(SpriteIndex); w.F32(ImageIndex); w.F32(XScale); w.F32(YScale); w.U16(Hp); w.U32(TickStamp);
    }

    public static PlayerState Read(ref ByteReader r) => new()
    {
        X = r.F32(), Y = r.F32(), RoomId = r.U16(), Facing = r.U8(), MoveState = r.U8(),
        SpriteIndex = r.U16(), ImageIndex = r.F32(), XScale = r.F32(), YScale = r.F32(), Hp = r.U16(), TickStamp = r.U32()
    };

    public const int WireSize = 4 + 4 + 2 + 1 + 1 + 2 + 4 + 4 + 4 + 2 + 4; // = 32 bytes
}
