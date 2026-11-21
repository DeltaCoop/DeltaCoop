using DeltaCoop.Sidecar.Protocol;
using DeltaCoop.Sidecar.Session;

namespace DeltaCoop.Sidecar.Tests;

public static class ProtocolTests
{
    [Test]
    public static void WriterIsLittleEndian()
    {
        var w = new ByteWriter(1);              // also grows from a tiny buffer
        w.U8(0xAB); w.U16(0x1234); w.U32(0xDEADBEEF); w.U64(0x0102030405060708); w.I32(-2); w.F32(1.5f);
        Assert.Eq(Convert.ToHexString(w.ToArray()).ToLowerInvariant(),
                  "ab" + "3412" + "efbeadde" + "0807060504030201" + "feffffff" + "0000c03f", "bytes");
        Assert.Eq(w.Length, 1 + 2 + 4 + 8 + 4 + 4, "length");
    }

    [Test]
    public static void ReaderRoundTrip()
    {
        var w = new ByteWriter();
        w.U8(7); w.U16(65535); w.U32(4000000000); w.U64(ulong.MaxValue); w.I32(int.MinValue); w.F32(-3.25f);
        w.Str("Kris ä"); w.CStr("gm string"); w.Bytes(new byte[] { 9, 8 });
        var r = new ByteReader(w.ToArray());
        Assert.Eq(r.U8(), (byte)7, "u8");
        Assert.Eq(r.U16(), (ushort)65535, "u16");
        Assert.Eq(r.U32(), 4000000000u, "u32");
        Assert.Eq(r.U64(), ulong.MaxValue, "u64");
        Assert.Eq(r.I32(), int.MinValue, "i32");
        Assert.Eq(r.F32(), -3.25f, "f32");
        Assert.Eq(r.Str(), "Kris ä", "length-prefixed UTF-8 string");
        Assert.Eq(r.CStr(), "gm string", "NUL-terminated string (GameMaker buffer_string)");
        Assert.Eq(r.Remaining, 2, "remaining");
        Assert.Seq(r.Rest(), new byte[] { 9, 8 }, "rest");
        Assert.Eq(r.Remaining, 0, "nothing left");
    }

    [Test]
    public static void StringLayouts()
    {
        var w = new ByteWriter(); w.Str("ab"); w.CStr("ab"); w.CStr(null!); w.Str(null!);
        Assert.Eq(Convert.ToHexString(w.ToArray()).ToLowerInvariant(), "02006162" + "616200" + "00" + "0000", "Str = u16 length + bytes, CStr = bytes + 0, null = empty");
        var r = new ByteReader(new byte[] { 0x61, 0x62 });
        Assert.Eq(r.CStr(), "ab", "a CStr without terminator ends at the end of the data");
        Assert.Throws<ArgumentException>(() => new ByteWriter().Str(new string('x', 70000)), "a string longer than u16");
    }

    [Test]
    public static void TruncatedDataThrowsFormatException()
    {
        Assert.Throws<FormatException>(() => { var r = new ByteReader(new byte[] { 1 }); r.U16(); }, "u16 from 1 byte");
        Assert.Throws<FormatException>(() => { var r = new ByteReader(new byte[] { 5, 0, 65 }); r.Str(); }, "string longer than the data");
        Assert.Throws<FormatException>(() => { var r = new ByteReader(new byte[] { 1, 2 }); r.Take(3); }, "take past the end");
    }

    [Test]
    public static void PacketHeaderLayout()
    {
        var p = Packet.Write(MsgType.Ping, 3, 0x0102, w => w.U32(77), flags: 5);
        Assert.Eq(p.Length, Wire.HeaderSize + 4, "size");
        Assert.Eq(Convert.ToHexString(p.AsSpan(0, Wire.HeaderSize)).ToLowerInvariant(), "4443" + "0b00" + "05" + "05" + "03" + "0201", "magic DC, version 11, type, flags, sender, seq");
        Assert.True(Packet.TryReadHeader(p, out var h, out var ver, out var off), "parses");
        Assert.Eq(h, new Header(MsgType.Ping, 5, 3, 0x0102), "header");
        Assert.Eq(ver, Wire.ProtocolVersion, "version");
        Assert.Eq(off, Wire.HeaderSize, "body offset");
    }

    [Test]
    public static void BadHeadersAreRejected()
    {
        Assert.False(Packet.TryReadHeader(new byte[Wire.HeaderSize - 1], out _, out _, out _), "too short");
        var p = Packet.Write(MsgType.Hello, 0, 0, null!);
        p[0] = (byte)'X';
        Assert.False(Packet.TryReadHeader(p, out _, out _, out _), "wrong magic (a stray packet on the port)");
        var old = Packet.Write(MsgType.Hello, 0, 0, null!);
        old[2] = 7; old[3] = 0;
        Assert.True(Packet.TryReadHeader(old, out _, out var v, out _), "another version still parses (the session rejects it)");
        Assert.Eq(v, (ushort)7, "and reports it");
    }

    [Test]
    public static void ProtocolVersionIsNine()
    {
        Assert.Eq(Wire.ProtocolVersion, (ushort)11, "0.11 games mirror stores (65), skip battle text through the host (66), share the host's song (67) and read two more bytes in BT-START / BT-GO: a 0.10 game would not (v10)");
        Assert.Eq(Wire.HeaderSize, 9, "header size");
    }

    [Test]
    public static void PlayerStateWire()
    {
        var s = new PlayerState { X = 1.5f, Y = -2, RoomId = 300, Facing = 2, MoveState = 1, SpriteIndex = 4000, ImageIndex = 2.5f, XScale = 2, YScale = 2, Hp = 160, TickStamp = 99 };
        var w = new ByteWriter(); s.Write(w);
        Assert.Eq(w.Length, PlayerState.WireSize, "wire size");
        Assert.Eq(PlayerState.WireSize, 32, "32 bytes");
        var r = new ByteReader(w.ToArray());
        var back = PlayerState.Read(ref r);
        Assert.Eq(back, s, "round trip keeps every field");
    }
}
