using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using DeltaCoop.Sidecar.GameLink;
using DeltaCoop.Sidecar.Protocol;
using DeltaCoop.Sidecar.Session;

namespace DeltaCoop.Sidecar.Tests;

/// <summary>A pretend game on loopback UDP talking to a real GameBridge (no game, no Steam).</summary>
public sealed class FakeGame : IDisposable
{
    public readonly GameBridge Bridge;
    private readonly UdpClient _game;
    private readonly IPEndPoint _bridgeEp;

    public FakeGame()
    {
        int port;
        using (var probe = new UdpClient(new IPEndPoint(IPAddress.Loopback, 0))) port = ((IPEndPoint)probe.Client.LocalEndPoint!).Port;
        Bridge = new GameBridge(port);
        _bridgeEp = new IPEndPoint(IPAddress.Loopback, port);
        _game = new UdpClient(new IPEndPoint(IPAddress.Loopback, 0));
        _game.Client.ReceiveTimeout = 2000;
    }

    /// <summary>Send a datagram as GameMaker would (optionally with network_send_udp's 12-byte header) and let the bridge read it.</summary>
    public bool Send(byte[] data, bool gmHeader = false)
    {
        var d = data;
        if (gmHeader)
        {
            var w = new ByteWriter(); w.U32(0xDEADC0DE); w.U32(12); w.U32((uint)data.Length); w.Bytes(data);
            d = w.ToArray();
        }
        _game.Send(d, d.Length, _bridgeEp);
        bool got = false;
        for (int i = 0; i < 15; i++) { Thread.Sleep(2); got |= Bridge.Pump(); }   // loopback: well under 30 ms
        return got;
    }

    public void Hello(byte context = 1, byte chapter = 1) => Send(new byte[] { GameBridge.GHello, 2, context, chapter });

    public byte[] Receive()
    {
        IPEndPoint? from = null;
        return _game.Receive(ref from);
    }

    public void Dispose() { _game.Dispose(); Bridge.Dispose(); }
}

public static class BridgeTests
{
    [Test]
    public static void HelloIdentifiesTheGame()
    {
        using var g = new FakeGame();
        Assert.False(g.Bridge.GameConnected, "nobody yet");
        g.Hello(context: 0, chapter: 0);
        Assert.True(g.Bridge.GameConnected, "connected after HELLO");
        Assert.Eq((g.Bridge.GameContext, g.Bridge.HelloCount), ((byte)0, 1), "launcher context");
        g.Hello(context: 1, chapter: 3);
        Assert.Eq((g.Bridge.GameContext, g.Bridge.GameChapter, g.Bridge.HelloCount), ((byte)1, (byte)3, 2), "the chapter after game_change says hello again");
    }

    [Test]
    public static void ReadsTheGamesPlayerStateWithAndWithoutGameMakerHeader()
    {
        foreach (bool hdr in new[] { false, true })
        {
            using var g = new FakeGame();
            var w = new ByteWriter();
            w.U8(GameBridge.GState); w.F32(12.5f); w.F32(40); w.U16(77); w.U8(3); w.U8(1); w.U16(1234); w.F32(2.5f); w.F32(2); w.F32(-2); w.U16(90);
            Assert.True(g.Send(w.ToArray(), hdr), "a new local state is reported" + (hdr ? " (GM header)" : ""));
            var s = g.Bridge.LatestLocal;
            Assert.True(s.X == 12.5f && s.Y == 40 && s.RoomId == 77 && s.Facing == 3 && s.MoveState == 1 && s.SpriteIndex == 1234
                        && s.ImageIndex == 2.5f && s.XScale == 2 && s.YScale == -2 && s.Hp == 90, "every field of the game's 0x02 layout" + (hdr ? " (GM header)" : ""));
            Assert.True(g.Bridge.GameConnected, "a state also identifies the game");
        }
    }

    [Test]
    public static void DecodesCommands()
    {
        using var g = new FakeGame();
        g.Hello();
        g.Send(new byte[] { GameBridge.GCreate });
        g.Send(new byte[] { GameBridge.GPickChar, 2 });
        var w = new ByteWriter(); w.U8(GameBridge.GJoin); w.CStr("1.2.3.4:27050"); g.Send(w.ToArray());
        w = new ByteWriter(); w.U8(GameBridge.GMsg); w.U8(1); w.U8(255); w.U8(36); w.CStr("hi"); g.Send(w.ToArray());
        var c = g.Bridge.Commands.ToArray();
        Assert.Eq(c.Length, 4, "four commands queued");
        Assert.Eq(c[0].Op, GameBridge.GCreate, "create");
        Assert.Eq((c[1].Op, c[1].A), (GameBridge.GPickChar, (byte)2), "pick Susie");
        Assert.Eq((c[2].Op, c[2].Text), (GameBridge.GJoin, "1.2.3.4:27050"), "join address");
        Assert.Eq((c[3].Op, c[3].A, c[3].B), (GameBridge.GMsg, (byte)1, (byte)255), "game message: reliable, to the host");
        Assert.Eq(Convert.ToHexString(c[3].Data).ToLowerInvariant(), "24686900", "game message: type + payload untouched");
    }

    [Test]
    public static void IgnoresMalformedDatagrams()
    {
        using var g = new FakeGame();
        g.Hello();
        g.Send(new byte[] { GameBridge.GPickChar });                    // value missing
        g.Send(new byte[] { GameBridge.GConfig, 1, 2 });                // truncated
        g.Send(new byte[] { 0x7E, 1, 2, 3 });                           // unknown op
        g.Send(Array.Empty<byte>());
        Assert.Eq(g.Bridge.Commands.Count, 0, "nothing queued, nothing thrown");
        g.Send(new byte[] { GameBridge.GReady, 1 });
        Assert.Eq(g.Bridge.Commands.Count, 1, "and the next good datagram still works");
    }

    [Test]
    public static void NothingIsSentBeforeTheGameSaysHello()
    {
        using var g = new FakeGame();
        g.Bridge.SendWelcome(2);
        g.Hello();
        g.Bridge.SendWelcome(3);
        var got = g.Receive();
        Assert.Eq(Convert.ToHexString(got).ToLowerInvariant(), "8103", "only the welcome after HELLO arrives");
    }

    [Test]
    public static void SidecarToGameLayouts()
    {
        using var g = new FakeGame();
        g.Hello();
        g.Bridge.SendUpsert(2, true, new PlayerState { X = 1, Y = 2, RoomId = 3, Facing = 1, MoveState = 1, SpriteIndex = 4, ImageIndex = 0, XScale = 2, YScale = 2, Hp = 5 });
        var up = g.Receive();
        Assert.Eq(up.Length, 1 + 1 + 1 + 4 + 4 + 2 + 1 + 1 + 2 + 4 + 4 + 4 + 2, "upsert size = what mp_remote_upsert reads");
        Assert.Eq((up[0], up[1], up[2]), (GameBridge.SUpsert, (byte)2, (byte)1), "op, pid, online");
        g.Bridge.SendRemove(4);
        Assert.Eq(Convert.ToHexString(g.Receive()).ToLowerInvariant(), "8304", "remove");
        g.Bridge.SendPeerEvent(3, false);
        Assert.Eq(Convert.ToHexString(g.Receive()).ToLowerInvariant(), "870300", "peer left");
        g.Bridge.SendPrefs("{\"a\":1}");
        var pr = g.Receive();
        Assert.Eq((pr[0], Encoding.UTF8.GetString(pr, 1, pr.Length - 2), pr[^1]), (GameBridge.SPrefs, "{\"a\":1}", (byte)0), "prefs: op + NUL-terminated JSON");
    }

    [Test]
    public static void FriendListIsCappedAt100()
    {
        using var g = new FakeGame();
        g.Hello(context: 0);
        var many = Enumerable.Range(0, 150).Select(i => (i.ToString(), "f" + i, (byte)1)).ToList();
        g.Bridge.SendFriends(many);
        var d = g.Receive();
        Assert.Eq((d[0], d[1]), (GameBridge.SFriends, (byte)100), "at most 100 friends in one datagram");
        Assert.True(d.Length < 1400, "fits one datagram");
    }
}

/// <summary>
/// The local protocol's bytes, shared with the GML unit tests (tests/contracts/local_protocol.json):
/// sidecar -> game messages are generated by the real GameBridge and parsed by the game's real code;
/// game -> sidecar messages are written by the game's real code and parsed by the real GameBridge.
/// </summary>
public static class Contracts
{
    public static string FixturePath()
    {
        var d = new DirectoryInfo(AppContext.BaseDirectory);
        while (d is not null && !Directory.Exists(Path.Combine(d.FullName, "tests", "contracts"))) d = d.Parent;
        if (d is null) throw new FileNotFoundException("tests/contracts not found above " + AppContext.BaseDirectory);
        return Path.Combine(d.FullName, "tests", "contracts", "local_protocol.json");
    }

    private static string Hex(byte[] b) => Convert.ToHexString(b).ToLowerInvariant();

    private static LobbyModel FixtureLobby()
    {
        var l = new LobbyModel { Chapter = 2, SaveSlot = -1, SaveLabel = "New game", CharMask = 30, PartyMask = 6, KrisCanEquip = true, Started = true, Options = 1, StartNonce = 9 };
        l.Members.Add(new LobbyMember { Pid = 1, Name = "Host ä", Char = CharId.Kris, Ready = false, Online = true });
        l.Members.Add(new LobbyMember { Pid = 2, Name = "Guest", Char = CharId.Noelle, Ready = true, Online = true });
        l.Members.Add(new LobbyMember { Pid = 3, Name = "", Char = CharId.Ralsei, Ready = false, Online = false });
        return l;
    }

    private static readonly (string id, string name, byte status)[] FixtureFriends =
        { ("76561197960287930", "Ann", 2), ("76561197960287931", "bob", 1), ("3", "Zoë", 0) };

    /// <summary>The sidecar -> game messages, produced by the real bridge.</summary>
    private static Dictionary<string, byte[]> SidecarOut()
    {
        using var g = new FakeGame();
        g.Hello();
        var o = new Dictionary<string, byte[]>();
        g.Bridge.SendLobby("90071992547409921", 2, 4, 2, "connected", "udp", FixtureLobby()); o["lobby"] = g.Receive();
        g.Bridge.SendFriends(FixtureFriends); o["friends"] = g.Receive();
        var payload = new ByteWriter(); payload.U8(36); payload.CStr("hello from the host");
        g.Bridge.SendGameMsg(1, payload.ToArray()); o["gamemsg_in"] = g.Receive();
        g.Bridge.SendDiag(87, "steam", "76561197960287930", new (byte, string)[] { (2, "active, Steam relay, 0 B queued"), (3, "offline") }); o["diag"] = g.Receive();
        g.Bridge.SendDiag(-1, "udp", "N/A (UDP backend, no Steam)", Array.Empty<(byte, string)>()); o["diag_none"] = g.Receive();
        return o;
    }

    /// <summary>The game -> sidecar bytes the GML must produce (canonical; the bridge must read them).</summary>
    private static Dictionary<string, byte[]> GameOut()
    {
        var o = new Dictionary<string, byte[]>();
        var w = new ByteWriter(); w.U8(GameBridge.GConfig); w.U8(2); w.U8(unchecked((byte)(sbyte)-1)); w.U8(30); w.U8(6); w.U8(5); w.CStr("File 1"); o["config"] = w.ToArray();
        w = new ByteWriter(); w.U8(GameBridge.GMsg); w.U8(1); w.U8(255); w.U8(36); w.CStr("hi"); o["gamemsg_out"] = w.ToArray();
        o["pick"] = new byte[] { GameBridge.GPickChar, 3 };
        return o;
    }

    public static int WriteFixtures()
    {
        var s = SidecarOut(); var g = GameOut(); var l = FixtureLobby();
        var root = new JsonObject
        {
            ["_about"] = "Local protocol contract (game <-> sidecar). Checked by tests/sidecar (C#) and tests/gml (GML, in the game). Regenerate: dotnet run --project tests/sidecar -- --write-fixtures",
            ["lobby"] = new JsonObject
            {
                ["hex"] = Hex(s["lobby"]),
                ["expect"] = new JsonObject
                {
                    ["id"] = "90071992547409921", ["role"] = 2, ["phase"] = 4, ["self"] = 2, ["chapter"] = l.Chapter, ["slot"] = (int)l.SaveSlot,
                    ["charmask"] = l.CharMask, ["partymask"] = l.PartyMask, ["kris_equip"] = l.KrisCanEquip, ["started"] = l.Started, ["options"] = l.Options,
                    ["nonce"] = l.StartNonce, ["label"] = l.SaveLabel, ["status"] = "connected", ["backend"] = "udp",
                    ["members"] = new JsonArray(l.Members.Select(m => (JsonNode)new JsonObject { ["pid"] = m.Pid, ["char"] = m.Char, ["ready"] = m.Ready, ["online"] = m.Online, ["name"] = m.Name }).ToArray()),
                },
            },
            ["friends"] = new JsonObject
            {
                ["hex"] = Hex(s["friends"]),
                ["expect"] = new JsonArray(FixtureFriends.Select(f => (JsonNode)new JsonArray(f.id, f.name, (int)f.status)).ToArray()),
            },
            ["gamemsg_in"] = new JsonObject { ["hex"] = Hex(s["gamemsg_in"]), ["expect"] = "hello from the host" },
            ["diag"] = new JsonObject { ["hex"] = Hex(s["diag"]), ["expect"] = new JsonObject { ["rtt"] = 87, ["backend"] = "steam", ["id"] = "76561197960287930",
                ["peers"] = new JsonArray(new JsonArray(2, "active, Steam relay, 0 B queued"), new JsonArray(3, "offline")) } },
            ["diag_none"] = new JsonObject { ["hex"] = Hex(s["diag_none"]), ["expect"] = new JsonObject { ["rtt"] = -1, ["backend"] = "udp", ["id"] = "N/A (UDP backend, no Steam)", ["peers"] = new JsonArray() } },
            ["config"] = new JsonObject { ["hex"] = Hex(g["config"]), ["args"] = new JsonArray(2, -1, 30, 6, 5, "File 1") },
            ["gamemsg_out"] = new JsonObject { ["hex"] = Hex(g["gamemsg_out"]), ["type"] = 36, ["text"] = "hi", ["reliable"] = 1, ["target"] = 255 },
            ["pick"] = new JsonObject { ["hex"] = Hex(g["pick"]), ["char"] = 3 },
        };
        File.WriteAllText(FixturePath(), root.ToJsonString(new JsonSerializerOptions { WriteIndented = true, Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping }) + "\n");
        Console.WriteLine("wrote " + FixturePath());
        return 0;
    }

    private static JsonNode Fixture() => JsonNode.Parse(File.ReadAllText(FixturePath()))!;

    [Test]
    public static void SidecarStillWritesTheFixtureBytes()
    {
        var f = Fixture(); var s = SidecarOut();
        foreach (var k in new[] { "lobby", "friends", "gamemsg_in", "diag", "diag_none" })
            Assert.Eq(Hex(s[k]), (string)f[k]!["hex"]!, k + ": GameBridge output equals the bytes the game is tested against");
    }

    [Test]
    public static void SidecarReadsWhatTheGameWrites()
    {
        var f = Fixture();
        using var g = new FakeGame();
        g.Hello();
        g.Send(Convert.FromHexString((string)f["config"]!["hex"]!));
        g.Send(Convert.FromHexString((string)f["gamemsg_out"]!["hex"]!));
        g.Send(Convert.FromHexString((string)f["pick"]!["hex"]!));
        var c = g.Bridge.Commands.ToArray();
        Assert.Eq(c.Length, 3, "three commands");
        var a = f["config"]!["args"]!.AsArray();
        Assert.Eq((c[0].Op, c[0].A, (sbyte)c[0].B, c[0].C, c[0].D, c[0].E, c[0].Text),
                  (GameBridge.GConfig, (byte)(int)a[0]!, (sbyte)(int)a[1]!, (byte)(int)a[2]!, (byte)(int)a[3]!, (byte)(int)a[4]!, (string)a[5]!), "config");
        Assert.Eq((c[1].Op, c[1].A, c[1].B, c[1].Data[0]), (GameBridge.GMsg, (byte)(int)f["gamemsg_out"]!["reliable"]!, (byte)(int)f["gamemsg_out"]!["target"]!, (byte)(int)f["gamemsg_out"]!["type"]!), "game message header");
        Assert.Eq(Encoding.UTF8.GetString(c[1].Data, 1, c[1].Data.Length - 2), (string)f["gamemsg_out"]!["text"]!, "game message payload");
        Assert.Eq((c[2].Op, c[2].A), (GameBridge.GPickChar, (byte)(int)f["pick"]!["char"]!), "pick");
        Assert.Seq(GameOut()["config"], Convert.FromHexString((string)f["config"]!["hex"]!), "the canonical game bytes are unchanged");
    }
}
