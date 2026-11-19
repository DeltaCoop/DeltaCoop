using System.Net;
using DeltaCoop.Sidecar.Diagnostics;
using DeltaCoop.Sidecar.Runtime;
using DeltaCoop.Sidecar.Session;
using DeltaCoop.Sidecar.Steam;
using DeltaCoop.Sidecar.Transport;

namespace DeltaCoop.Sidecar.Tests;

public static class TransportTests
{
    [Test]
    public static void InMemoryDeliversAfterLatency()
    {
        double t = 0;
        var hub = new InMemoryHub(() => t, new LinkProfile(50, 0, 0));
        var a = hub.CreateNode(1); var b = hub.CreateNode(2);
        a.Send(2, new byte[] { 7 });
        Assert.False(b.TryReceive(out _, out _), "not before the latency");
        t = 0.049;
        Assert.False(b.TryReceive(out _, out _), "still in flight at 49 ms");
        t = 0.05;
        Assert.True(b.TryReceive(out var from, out var d) && from == 1 && d[0] == 7, "arrives at 50 ms with the sender");
        Assert.False(b.TryReceive(out _, out _), "exactly once");
    }

    [Test]
    public static void InMemoryLossAndKill()
    {
        double t = 0;
        var hub = new InMemoryHub(() => t, new LinkProfile(0, 0, 0.2), seed: 3);
        var a = hub.CreateNode(1); var b = hub.CreateNode(2);
        for (int i = 0; i < 2000; i++) a.Send(2, new byte[] { 1 });
        int n = 0; while (b.TryReceive(out _, out _)) n++;
        Assert.True(n > 1450 && n < 1750, $"about 80% arrive under 20% loss ({n}/2000)");
        hub.Kill(2);
        a.Send(2, new byte[] { 1 });
        Assert.False(b.TryReceive(out _, out _), "a killed node receives nothing");
        b.Send(1, new byte[] { 1 });
        Assert.False(a.TryReceive(out _, out _), "and sends nothing");
    }

    [Test]
    public static void InMemoryCopiesTheData()
    {
        double t = 0;
        var hub = new InMemoryHub(() => t, LinkProfile.Perfect);
        var a = hub.CreateNode(1); var b = hub.CreateNode(2);
        var buf = new byte[] { 1 };
        a.Send(2, buf); buf[0] = 9;
        Assert.True(b.TryReceive(out _, out var d) && d[0] == 1, "the sender may reuse its buffer");
    }

    [Test]
    public static void UdpPeerKeys()
    {
        var ep = new IPEndPoint(IPAddress.Parse("192.168.1.20"), 27050);
        ulong k = UdpTransport.Key(ep);
        Assert.Eq(UdpTransport.EndPoint(k), ep, "key round trip");
        Assert.True(UdpTransport.TryParseKey("127.0.0.1:27051", 27050, out var k2) && UdpTransport.EndPoint(k2).Port == 27051, "host:port");
        Assert.True(UdpTransport.TryParseKey(" 10.0.0.5 ", 27050, out var k3) && UdpTransport.EndPoint(k3).Port == 27050, "default port");
        Assert.False(UdpTransport.TryParseKey("1.2.3.4:notaport", 27050, out _), "bad port");
    }

    // (UdpTransport binds all interfaces: a new test program doing that could raise a Windows Firewall
    //  prompt, so its send/receive path is covered by the game scenarios through the real sidecar instead.)
}

public static class FriendOrderTests
{
    [Test]
    public static void PlayingThenOnlineThenOfflineByName()
    {
        var input = new List<(int id, string name, byte status)> { (1, "zed", 0), (2, "Anna", 1), (3, "bob", 2), (4, "carl", 0), (5, "alice", 2), (6, "Dora", 1) };
        Assert.Seq(FriendOrder.Sort(input).Select(f => f.name), new[] { "alice", "bob", "Anna", "Dora", "carl", "zed" }, "groups, then names ignoring case");
    }

    [Test]
    public static void SameOrderWhateverSteamEnumerates()
    {
        var input = new List<(string id, string name, byte status)> { ("a", "Mia", 1), ("b", "mia", 1), ("c", "Ben", 1) };
        var one = FriendOrder.Sort(input).Select(f => f.id).ToList();
        var two = FriendOrder.Sort(input.AsEnumerable().Reverse()).Select(f => f.id).ToList();
        Assert.Eq(one[0], "c", "Ben first");
        Assert.True(one.Skip(1).OrderBy(x => x).SequenceEqual(two.Skip(1).OrderBy(x => x)), "same members");
        Assert.Eq(FriendOrder.Sort(new List<(int, string, byte)> { (1, null!, 1), (2, "a", 1) }).Count, 2, "a missing name does not break the sort");
        Assert.Eq(FriendOrder.Sort(new List<(int, string, byte)>()).Count, 0, "empty list");
    }
}

public static class PrefsTests
{
    private static void WithPrefsFile(Action<string> body)
    {
        var dir = Path.Combine(Path.GetTempPath(), "deltacoop_test_" + Guid.NewGuid().ToString("N"));
        var file = Path.Combine(dir, "sub", "prefs.json");
        var old = Environment.GetEnvironmentVariable("DELTACOOP_PREFS");
        Environment.SetEnvironmentVariable("DELTACOOP_PREFS", file);
        try { body(file); }
        finally { Environment.SetEnvironmentVariable("DELTACOOP_PREFS", old); if (Directory.Exists(dir)) Directory.Delete(dir, true); }
    }

    [Test]
    public static void SaveAndLoadInATestFolder()
    {
        WithPrefsFile(file =>
        {
            Assert.Eq(Prefs.PathName, file, "DELTACOOP_PREFS overrides the path (the real prefs file is never touched)");
            Assert.Eq(Prefs.Load(), "{}", "no file yet: empty settings");
            Prefs.Save("  {\"hud\":1}  ", new Log("test"));
            Assert.True(File.Exists(file), "the folder is created");
            Assert.Eq(Prefs.Load(), "{\"hud\":1}", "loaded back (trimmed)");
            Prefs.Save("not an object", new Log("test"));
            Prefs.Save("{" + new string('x', 5000) + "}", new Log("test"));
            Assert.Eq(Prefs.Load(), "{\"hud\":1}", "invalid or oversized settings are not saved");
            File.WriteAllText(file, "garbage");
            Assert.Eq(Prefs.Load(), "{}", "a damaged file loads as empty settings");
        });
    }
}

public static class SessionSelfTests
{
    /// <summary>The deterministic session tests (virtual clock, simulated WAN) that `DeltaCoopSidecar selftest` runs.</summary>
    [Test]
    public static void AllSessionSelfTestsPass()
    {
        var old = Console.Out;
        var sw = new StringWriter();
        Console.SetOut(sw);
        int rc;
        try { rc = SelfTests.RunAll(); }
        finally { Console.SetOut(old); }
        var failed = sw.ToString().Split('\n').Where(l => l.StartsWith("[FAIL]") || l.StartsWith("       -")).ToList();
        Assert.True(rc == 0, "session self-tests failed: " + string.Join(" | ", failed.Select(l => l.Trim())));
    }
}
