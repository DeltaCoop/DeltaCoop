using System.Buffers.Binary;
using System.Text;

namespace DeltaCoop.Sidecar.Protocol;

/// <summary>
/// DeltaCoop peer-to-peer wire protocol (host &lt;-&gt; client, over any ITransport).
/// Versioned. All integers little-endian. This layer is gameplay-agnostic.
/// </summary>
public static class Wire
{
    // Two magic bytes 'D','C' guard against stray packets on a shared port.
    public const byte Magic0 = (byte)'D';
    public const byte Magic1 = (byte)'C';

    /// <summary>Bump on ANY breaking change to message layout. Handshake rejects mismatches.</summary>
    /// v2: HELLO carries a u64 client token (stable identity) so the host can assign
    ///     the same player id to repeated HELLOs from the same client (idempotent join).
    /// v3: PlayerState carries f32 image_xscale/image_yscale so the remote avatar is
    ///     drawn at the correct size (obj_mainchara uses scale 2 in the dark world).
    /// v4: HELLO/WELCOME carry a persona name; new Ready message + lobby readiness.
    /// v5: multi-peer star topology (up to 4 players); reliable ordered channel
    ///     (Rel/Ack, fragmentation); host-authoritative lobby with character slots;
    ///     opaque game messages (reliable + unreliable); PlayerState carries the pid.
    ///     Full description: docs/PROTOCOL.md
    public const ushort ProtocolVersion = 13;     // v13 (0.12.0-dev): BT-START (31) / BT-GO (32) end with the enemy's key (a 0.11 game would misread them), new game messages 68 BT-ACTKEY, 69 BT-ATTACK (the host releases each enemy attack), 70 EN-STATE (the host's overworld enemies), 71 BT-ACTSTATE - a 0.11.1 game would start attacks and move enemies on its own; v12 (0.11.1): game message 52 gains the act "win" (only the host's glow puzzle wins a round; the others replay it) - a 0.11.0 game would still win rounds by its own count and disagree; v11 (0.11.0-dev): mirrored stores (65 SHOP-IN), battle-text skips through the host (66 BT-SKIP), the host's song (67 MUSIC) - a 0.10 game would ignore 65-67; v10 (0.10.0-dev): bullets with identities (59), numbered yellow shots (60), BEGIN (61), Omega-Warp (62/63), team followers (64) - a 0.9 game would misread 59/60; v9 (0.9.0-dev): game heartbeats (51) and the 0.9 message types 52-59 - a 0.8 game has no heartbeat and would look frozen to a 0.9 host; v8 (0.8.0-dev): exit messages name doors by object+position, interaction replay (50); v7 (DeltaCoop 0.7.1): story events, pre-game input, dialogue page reports; v6 = 0.7: game messages changed (SET flags, co-op types)

    public const int HeaderSize = 2 /*magic*/ + 2 /*version*/ + 1 /*type*/ + 1 /*flags*/ + 1 /*sender*/ + 2 /*seq*/;
}

public enum MsgType : byte
{
    Hello       = 1,  // client -> host  : u64 token, str name            (resent until Welcome)
    Welcome     = 2,  // host -> client  : u8 pid, u32 hostClockMs, str hostName
    Reject      = 3,  // host -> client  : u8 reason
    PlayerState = 4,  // any -> peer     : u8 pid, PlayerState            (unreliable, 20 Hz)
    Ping        = 5,  // any -> peer     : u32 timeMs
    Pong        = 6,  // any -> peer     : u32 echoedTimeMs
    Bye         = 7,  // any -> peer     : u8 reason
    Rel         = 8,  // any -> peer     : u16 rseq, u8 flags(bit0 = more fragments), u8 inner, payload
    Ack         = 9,  // any -> peer     : u16 rseq  (cumulative: everything <= rseq was delivered)
    GameMsgU    = 10, // any -> peer     : u8 target, u8 fromPid, payload (unreliable game message)
}

/// <summary>Message kinds carried inside the reliable channel (MsgType.Rel).</summary>
public enum RelType : byte
{
    LobbyState = 1,   // host -> client  : serialized LobbyModel
    LobbyReq   = 2,   // client -> host  : u8 kind (1 pick char, 2 set ready), u8 value
    GameMsg    = 3,   // any -> peer     : u8 target, u8 fromPid, payload (reliable, ordered game message)
}

/// <summary>Reason codes for Reject/Bye.</summary>
public enum DisconnectReason : byte
{
    None = 0, VersionMismatch = 1, SessionFull = 2, Timeout = 3, UserQuit = 4, HostClosed = 5
}

/// <summary>A decoded packet header.</summary>
public readonly record struct Header(MsgType Type, byte Flags, byte SenderId, ushort Seq);

/// <summary>Minimal little-endian writer over a growable buffer.</summary>
public sealed class ByteWriter
{
    private byte[] _buf;
    private int _pos;
    public ByteWriter(int capacity = 64) { _buf = new byte[capacity]; }

    private void Ensure(int n) { if (_pos + n > _buf.Length) Array.Resize(ref _buf, Math.Max(_buf.Length * 2, _pos + n)); }

    public void U8(byte v)  { Ensure(1); _buf[_pos++] = v; }
    public void U16(ushort v) { Ensure(2); BinaryPrimitives.WriteUInt16LittleEndian(_buf.AsSpan(_pos), v); _pos += 2; }
    public void U32(uint v) { Ensure(4); BinaryPrimitives.WriteUInt32LittleEndian(_buf.AsSpan(_pos), v); _pos += 4; }
    public void U64(ulong v){ Ensure(8); BinaryPrimitives.WriteUInt64LittleEndian(_buf.AsSpan(_pos), v); _pos += 8; }
    public void I32(int v)  { U32(unchecked((uint)v)); }
    public void F32(float v){ Ensure(4); BinaryPrimitives.WriteSingleLittleEndian(_buf.AsSpan(_pos), v); _pos += 4; }
    public void Str(string s)
    {
        var bytes = Encoding.UTF8.GetBytes(s ?? string.Empty);
        if (bytes.Length > ushort.MaxValue) throw new ArgumentException("string too long");
        U16((ushort)bytes.Length); Ensure(bytes.Length); bytes.CopyTo(_buf.AsSpan(_pos)); _pos += bytes.Length;
    }

    /// <summary>Null-terminated UTF-8 string (GameMaker buffer_string on the game side).</summary>
    public void CStr(string s)
    {
        var bytes = Encoding.UTF8.GetBytes(s ?? string.Empty);
        Ensure(bytes.Length + 1); bytes.CopyTo(_buf.AsSpan(_pos)); _pos += bytes.Length; _buf[_pos++] = 0;
    }

    public void Bytes(ReadOnlySpan<byte> b) { Ensure(b.Length); b.CopyTo(_buf.AsSpan(_pos)); _pos += b.Length; }

    public byte[] ToArray() => _buf.AsSpan(0, _pos).ToArray();
    public int Length => _pos;
}

/// <summary>Minimal little-endian reader. Bounds-checked; throws on malformed input.</summary>
public ref struct ByteReader
{
    private readonly ReadOnlySpan<byte> _s;
    private int _pos;
    public ByteReader(ReadOnlySpan<byte> s) { _s = s; _pos = 0; }

    public int Remaining => _s.Length - _pos;
    /// <summary>All remaining bytes (consumes them).</summary>
    public byte[] Rest() { var b = _s.Slice(_pos).ToArray(); _pos = _s.Length; return b; }
    public byte[] Take(int n) { Need(n); var b = _s.Slice(_pos, n).ToArray(); _pos += n; return b; }
    private void Need(int n) { if (_pos + n > _s.Length) throw new FormatException("truncated packet"); }

    public byte U8()  { Need(1); return _s[_pos++]; }
    public ushort U16(){ Need(2); var v = BinaryPrimitives.ReadUInt16LittleEndian(_s.Slice(_pos)); _pos += 2; return v; }
    public uint U32() { Need(4); var v = BinaryPrimitives.ReadUInt32LittleEndian(_s.Slice(_pos)); _pos += 4; return v; }
    public ulong U64(){ Need(8); var v = BinaryPrimitives.ReadUInt64LittleEndian(_s.Slice(_pos)); _pos += 8; return v; }
    public int I32()  { return unchecked((int)U32()); }
    public float F32(){ Need(4); var v = BinaryPrimitives.ReadSingleLittleEndian(_s.Slice(_pos)); _pos += 4; return v; }
    public string Str()
    {
        int len = U16(); Need(len);
        var s = Encoding.UTF8.GetString(_s.Slice(_pos, len)); _pos += len; return s;
    }
    /// <summary>Null-terminated UTF-8 string (GameMaker buffer_string on the game side).</summary>
    public string CStr()
    {
        int start = _pos;
        while (_pos < _s.Length && _s[_pos] != 0) _pos++;
        var s = Encoding.UTF8.GetString(_s.Slice(start, _pos - start));
        if (_pos < _s.Length) _pos++; // skip terminator
        return s;
    }
}

/// <summary>Header + message (de)serialization. Returns null on anything malformed (never throws to callers).</summary>
public static class Packet
{
    public static byte[] Write(MsgType type, byte senderId, ushort seq, Action<ByteWriter> body, byte flags = 0)
    {
        var w = new ByteWriter();
        w.U8(Wire.Magic0); w.U8(Wire.Magic1);
        w.U16(Wire.ProtocolVersion);
        w.U8((byte)type); w.U8(flags); w.U8(senderId); w.U16(seq);
        body?.Invoke(w);
        return w.ToArray();
    }

    /// <summary>Parse header; validates magic + version. Returns false (and logs reason via out) if invalid.</summary>
    public static bool TryReadHeader(ReadOnlySpan<byte> data, out Header header, out ushort version, out int bodyOffset)
    {
        header = default; version = 0; bodyOffset = 0;
        if (data.Length < Wire.HeaderSize) return false;
        if (data[0] != Wire.Magic0 || data[1] != Wire.Magic1) return false;
        version = BinaryPrimitives.ReadUInt16LittleEndian(data.Slice(2));
        var type = (MsgType)data[4];
        header = new Header(type, data[5], data[6], BinaryPrimitives.ReadUInt16LittleEndian(data.Slice(7)));
        bodyOffset = Wire.HeaderSize;
        return true;
    }
}
