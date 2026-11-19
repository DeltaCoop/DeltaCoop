using DeltaCoop.Sidecar.Protocol;
using DeltaCoop.Sidecar.Session;

namespace DeltaCoop.Sidecar.Tests;

public static class ReliableTests
{
    private sealed class Pipe
    {
        public readonly List<(ushort seq, byte flags, byte inner, byte[] data)> Sent = new();
        public readonly List<ushort> Acks = new();
        public void Flush(ReliableChannel c, double now) => c.Flush(now, (s, f, i, d) => Sent.Add((s, f, i, d)), a => Acks.Add(a));
    }

    private static List<(byte inner, byte[] msg)> DeliverAll(ReliableChannel rx, IEnumerable<(ushort seq, byte flags, byte inner, byte[] data)> pkts)
    {
        var got = new List<(byte, byte[])>();
        foreach (var p in pkts) rx.OnRel(p.seq, p.flags, p.inner, p.data, (i, m) => got.Add((i, m)));
        return got;
    }

    [Test]
    public static void DeliversInOrder()
    {
        var tx = new ReliableChannel(); var rx = new ReliableChannel(); var pipe = new Pipe();
        for (byte i = 0; i < 5; i++) tx.Enqueue(3, new[] { i });
        pipe.Flush(tx, 0);
        Assert.Eq(pipe.Sent.Count, 5, "five datagrams");
        var got = DeliverAll(rx, pipe.Sent);
        Assert.Seq(got.Select(g => g.msg[0]), new byte[] { 0, 1, 2, 3, 4 }, "in order");
        Assert.True(got.All(g => g.inner == 3), "inner type kept");
    }

    [Test]
    public static void ReordersAndDropsDuplicates()
    {
        var tx = new ReliableChannel(); var rx = new ReliableChannel(); var pipe = new Pipe();
        for (byte i = 0; i < 4; i++) tx.Enqueue(1, new[] { i });
        pipe.Flush(tx, 0);
        var s = pipe.Sent;
        var got = DeliverAll(rx, new[] { s[2], s[0], s[0], s[3], s[1], s[2] });
        Assert.Seq(got.Select(g => g.msg[0]), new byte[] { 0, 1, 2, 3 }, "early packets buffered, delivered in order exactly once");
        Assert.Eq(rx.DuplicatesDropped, 2, "two duplicates dropped");
    }

    [Test]
    public static void FragmentsLargeMessages()
    {
        var tx = new ReliableChannel(); var rx = new ReliableChannel(); var pipe = new Pipe();
        var big = Enumerable.Range(0, 2500).Select(i => (byte)i).ToArray();
        tx.Enqueue(3, big);
        tx.Enqueue(3, Array.Empty<byte>());
        pipe.Flush(tx, 0);
        Assert.Eq(pipe.Sent.Count, 4, "2500 bytes = 3 fragments of <= 1000, plus one empty message");
        Assert.Seq(pipe.Sent.Select(p => p.flags), new byte[] { 1, 1, 0, 0 }, "'more fragments' flags");
        Assert.True(pipe.Sent.All(p => p.data.Length <= ReliableChannel.MaxFragment), "no fragment over the limit");
        var got = DeliverAll(rx, pipe.Sent.AsEnumerable().Reverse());
        Assert.Eq(got.Count, 2, "two messages");
        Assert.Seq(got[0].msg, big, "reassembled exactly");
        Assert.Eq(got[1].msg.Length, 0, "an empty message survives");
    }

    [Test]
    public static void RetransmitsUntilAcked()
    {
        var tx = new ReliableChannel { Rto = 0.25 }; var pipe = new Pipe();
        tx.Enqueue(1, new byte[] { 1 }); tx.Enqueue(1, new byte[] { 2 });
        pipe.Flush(tx, 0.0);
        pipe.Flush(tx, 0.1);
        Assert.Eq(pipe.Sent.Count, 2, "nothing resent before the timeout");
        pipe.Flush(tx, 0.3);
        Assert.Eq(pipe.Sent.Count, 4, "both resent after the timeout");
        Assert.Eq(tx.Retransmits, 2, "counted");
        tx.OnAck(pipe.Sent[0].seq);
        pipe.Flush(tx, 0.6);
        Assert.Eq(pipe.Sent.Count, 5, "an ack is cumulative: only the unacked one is resent");
        Assert.Eq(tx.Backlog, 1, "backlog");
        tx.OnAck(pipe.Sent[1].seq);
        Assert.Eq(tx.Backlog, 0, "all acked");
    }

    [Test]
    public static void AcksEverythingItReceives()
    {
        var tx = new ReliableChannel(); var rx = new ReliableChannel(); var pipe = new Pipe(); var back = new Pipe();
        tx.Enqueue(1, new byte[] { 1 }); tx.Enqueue(1, new byte[] { 2 });
        pipe.Flush(tx, 0);
        DeliverAll(rx, new[] { pipe.Sent[1] });
        back.Flush(rx, 0);
        Assert.Eq(back.Acks.Count, 1, "an early packet is acked");
        Assert.Eq(back.Acks[0], (ushort)65535, "with the last in-order seq (nothing yet = -1)");
        DeliverAll(rx, new[] { pipe.Sent[0] });
        back.Flush(rx, 0);
        Assert.Eq(back.Acks[1], pipe.Sent[1].seq, "then everything up to the newest");
        back.Flush(rx, 0);
        Assert.Eq(back.Acks.Count, 2, "no ack without new packets");
    }

    [Test]
    public static void SendWindowLimitsPacketsInFlight()
    {
        var tx = new ReliableChannel(); var pipe = new Pipe();
        for (int i = 0; i < 100; i++) tx.Enqueue(1, new byte[] { (byte)i });
        pipe.Flush(tx, 0);
        Assert.Eq(pipe.Sent.Count, 48, "at most 48 unacked fragments in flight");
        tx.OnAck(pipe.Sent[9].seq);
        pipe.Flush(tx, 0.01);
        Assert.Eq(pipe.Sent.Count, 58, "an ack opens the window for more");
    }

    [Test]
    public static void SequenceWrapsAround()
    {
        var tx = new ReliableChannel(); var rx = new ReliableChannel();
        int delivered = 0; bool ordered = true; int expect = 0;
        for (int round = 0; round < 1750; round++)          // 1750 * 40 = 70000 messages > 65536 sequence numbers
        {
            for (int k = 0; k < 40; k++) tx.Enqueue(1, BitConverter.GetBytes(round * 40 + k));
            var sent = new List<(ushort, byte, byte, byte[])>(); var acks = new List<ushort>();
            tx.Flush(round, (s, f, i, d) => sent.Add((s, f, i, d)), _ => { });
            foreach (var (s, f, i, d) in sent)
                rx.OnRel(s, f, i, d, (_, m) => { if (BitConverter.ToInt32(m) != expect) ordered = false; expect++; delivered++; });
            rx.Flush(round, (_, _, _, _) => { }, a => acks.Add(a));
            foreach (var a in acks) tx.OnAck(a);
        }
        Assert.Eq(delivered, 70000, "every message delivered across the 16-bit wrap");
        Assert.True(ordered, "in order across the wrap");
        Assert.Eq(tx.Backlog, 0, "nothing left unacked");
    }
}

public static class LobbyTests
{
    private static LobbyModel Lobby(params (byte pid, byte ch, bool ready)[] ms)
    {
        var l = new LobbyModel { Chapter = 1 };
        foreach (var (pid, ch, ready) in ms) { var m = l.AddOrRevive(pid, "P" + pid); m.Char = ch; m.Ready = ready; }
        return l;
    }

    [Test]
    public static void PickRules()
    {
        var l = Lobby((1, CharId.Kris, false), (2, 0, false));
        Assert.False(l.CanPick(2, CharId.Kris), "a taken character");
        Assert.True(l.CanPick(1, CharId.Kris), "your own character again");
        Assert.True(l.CanPick(2, CharId.None), "the empty slot is always allowed");
        Assert.False(l.CanPick(2, CharId.Noelle), "not in this chapter (char mask)");
        Assert.False(l.CanPick(2, 9), "no such character");
        l.CharMask = 0b11110;
        Assert.True(l.CanPick(2, CharId.Noelle), "Noelle from Chapter 2 on");
        Assert.False(l.Pick(9, CharId.Susie), "an unknown player cannot pick");
        l.Started = true;
        Assert.False(l.CanPick(2, CharId.Susie), "no changes after the start");
    }

    [Test]
    public static void ChangingCharacterClearsReady()
    {
        var l = Lobby((1, CharId.Kris, false), (2, CharId.Susie, true));
        Assert.True(l.Pick(2, CharId.Susie), "same pick");
        Assert.True(l.Find(2)!.Ready, "the same character keeps ready");
        Assert.True(l.Pick(2, CharId.Ralsei), "new pick");
        Assert.False(l.Find(2)!.Ready, "a new character clears ready");
        Assert.False(l.SetReady(2, true) && l.Pick(2, CharId.None) && l.SetReady(2, true), "no ready without a character");
    }

    [Test]
    public static void StartBlockers()
    {
        var l = Lobby((1, CharId.Kris, false), (2, CharId.Susie, false));
        l.Chapter = 0;
        Assert.Eq(l.StartBlocker(1), "no chapter selected", "chapter");
        l.Chapter = 1;
        Assert.Eq(l.StartBlocker(1), "P2 is not ready", "a guest not ready");
        l.Find(2)!.Ready = true;
        Assert.Eq(l.StartBlocker(1), "", "the host does not need to be ready");
        l.Find(1)!.Char = CharId.Ralsei;
        Assert.Eq(l.StartBlocker(1), "someone must play Kris", "Kris");
        l.Find(1)!.Char = CharId.Kris;
        var c = l.AddOrRevive(3, "C"); c.Online = true;
        Assert.Eq(l.StartBlocker(1), "P3 has no character", "a player without a character");
        c.Online = false;
        Assert.Eq(l.StartBlocker(1), "", "offline members are not waited for");
    }

    [Test]
    public static void OfflineBeforeAndAfterStart()
    {
        var l = Lobby((1, CharId.Kris, false), (2, CharId.Susie, true));
        l.MarkOffline(2);
        Assert.True(l.Find(2) is null, "before the start the slot is released");
        l = Lobby((1, CharId.Kris, false), (2, CharId.Susie, true));
        l.Started = true;
        l.MarkOffline(2);
        Assert.True(l.Find(2) is { Online: false, Ready: false, Char: CharId.Susie }, "after the start the character is reserved");
        var back = l.AddOrRevive(2, "");
        Assert.True(back.Online && back.Char == CharId.Susie && back.Name == "P2", "reconnect: same character, name kept when none is given");
    }

    [Test]
    public static void RevalidatePicksAfterChapterChange()
    {
        var l = Lobby((1, CharId.Kris, true), (2, CharId.Noelle, true));
        l.CharMask = 0b11110;
        l.RevalidatePicks();
        Assert.Eq(l.Find(2)!.Char, CharId.Noelle, "still valid");
        l.CharMask = 0b01110;
        l.RevalidatePicks();
        Assert.True(l.Find(2) is { Char: 0, Ready: false }, "Noelle dropped in Chapter 1");
        Assert.Eq(l.Find(1)!.Char, CharId.Kris, "others untouched");
    }

    [Test]
    public static void MembersSortedById()
    {
        var l = new LobbyModel();
        l.AddOrRevive(3, "c"); l.AddOrRevive(1, "a"); l.AddOrRevive(2, "b");
        Assert.Seq(l.Members.Select(m => m.Pid), new byte[] { 1, 2, 3 }, "sorted");
        Assert.Eq(l.OwnerOf(CharId.None), (byte)0, "nobody owns 'no character'");
    }

    [Test]
    public static void FlagsAndWireRoundTrip()
    {
        var l = Lobby((1, CharId.Kris, false), (2, CharId.Susie, true));
        l.KrisCanEquip = true; l.Started = true; l.Options = 3; l.SaveSlot = -1; l.SaveLabel = "File 1 · ä"; l.StartNonce = 200; l.PartyMask = 6;
        l.Find(2)!.Online = false;
        Assert.Eq(l.Flags, (byte)(1 | 2 | (3 << 2)), "flag bits: Kris equips, started, options");
        var w = new ByteWriter(); l.Write(w);
        var r = new ByteReader(w.ToArray());
        var b = LobbyModel.Read(ref r);
        Assert.Eq(r.Remaining, 0, "everything read");
        Assert.True(b.Chapter == 1 && b.SaveSlot == -1 && b.SaveLabel == l.SaveLabel && b.CharMask == l.CharMask && b.PartyMask == 6, "header");
        Assert.True(b.KrisCanEquip && b.Started && b.Options == 3 && b.StartNonce == 200, "flags");
        Assert.Seq(b.Members.Select(m => $"{m.Pid}:{m.Char}:{m.Ready}:{m.Online}:{m.Name}"), new[] { "1:1:False:True:P1", "2:2:True:False:P2" }, "members");
    }

    [Test]
    public static void CharacterNames()
    {
        Assert.Eq(CharId.Name(1) + CharId.Name(2) + CharId.Name(3) + CharId.Name(4) + CharId.Name(0), "KrisSusieRalseiNoelle-", "names");
    }
}

public static class InterpolatorTests
{
    private static PlayerState S(float x, uint tick, ushort room = 1, ushort spr = 5) => new() { X = x, Y = x * 2, RoomId = room, SpriteIndex = spr, XScale = 2, YScale = 2, TickStamp = tick };

    [Test]
    public static void EmptyHasNoData()
    {
        var ip = new SnapshotInterpolator();
        ip.Sample(1, out bool has, out _);
        Assert.False(has, "no data");
        Assert.Eq(ip.NewestRecvTime, 0.0, "no newest");
    }

    [Test]
    public static void InterpolatesBetweenSnapshots()
    {
        var ip = new SnapshotInterpolator(0.1);
        ip.Add(1.0, S(0, 1)); ip.Add(1.1, S(10, 2, spr: 7));
        var s = ip.Sample(1.15, out bool has, out bool ex);
        Assert.True(has && !ex, "inside the buffer");
        Assert.Near(s.X, 5, 0.001, "half way (render time 1.05)");
        Assert.Near(s.Y, 10, 0.001, "y too");
        Assert.Eq(s.SpriteIndex, (ushort)7, "discrete fields come from the newer snapshot");
        Assert.Eq(s.XScale, 2f, "scale kept (regression: half-size remote players)");
    }

    [Test]
    public static void ClampsAndHolds()
    {
        var ip = new SnapshotInterpolator(0.1);
        ip.Add(1.0, S(0, 1)); ip.Add(1.1, S(10, 2));
        Assert.Eq(ip.Sample(0.5, out _, out bool ex1).X, 0f, "before the oldest: the oldest");
        Assert.False(ex1, "not extrapolated");
        var s = ip.Sample(5, out _, out bool ex2);
        Assert.True(ex2 && s.X == 10, "after the newest: hold the newest and say so");
    }

    [Test]
    public static void NoBlendAcrossRooms()
    {
        var ip = new SnapshotInterpolator(0.1);
        ip.Add(1.0, S(0, 1, room: 1)); ip.Add(1.1, S(100, 2, room: 2));
        var s = ip.Sample(1.15, out _, out _);
        Assert.True(s.X == 100 && s.RoomId == 2, "a room change snaps (no sliding through walls)");
    }

    [Test]
    public static void DropsOldAndDuplicateTicks()
    {
        var ip = new SnapshotInterpolator(0.1, maxBuffer: 3);
        ip.Add(1, S(0, 5)); ip.Add(2, S(1, 5)); ip.Add(3, S(2, 4));
        Assert.Eq(ip.Count, 1, "same and older ticks dropped");
        ip.Add(4, S(3, 0)); ip.Add(5, S(4, 0));
        Assert.Eq(ip.Count, 3, "tick 0 (unstamped) always accepted");
        ip.Add(6, S(5, 9));
        Assert.Eq(ip.Count, 3, "buffer capped");
        Assert.Eq(ip.NewestRecvTime, 6.0, "newest kept");
    }
}
