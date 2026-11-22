using DeltaCoop.Sidecar.Protocol;
using DeltaCoop.Sidecar.Transport;

namespace DeltaCoop.Sidecar.Session;

/// <summary>
/// Deterministic offline tests of the session layer over the in-memory network
/// (virtual clock; simulated latency / jitter / loss / duplication). No game and no
/// Steam involved — these prove the protocol logic, not the in-game behaviour.
/// </summary>
public static class SelfTests
{
    private sealed class World
    {
        public double T;
        public readonly InMemoryHub Hub;
        public readonly List<CoopSession> Nodes = new();
        public readonly Dictionary<CoopSession, List<(byte from, byte[] data)>> Inbox = new();
        public readonly List<string> Logs = new();
        public World(LinkProfile p, int seed = 7) { Hub = new InMemoryHub(() => T, p, seed); }

        public CoopSession Add(Role role, ulong key, ulong token, string name)
        {
            var s = new CoopSession(role, Hub.CreateNode(key), new SessionConfig(), () => T, token, name);
            var box = new List<(byte, byte[])>(); Inbox[s] = box;
            s.OnGameMsg = (f, d) => box.Add((f, d));
            s.OnLog = m => Logs.Add($"{name}: {m}");
            if (role == Role.Client) s.ConnectTo(100);
            Nodes.Add(s);
            return s;
        }

        public void Run(double seconds, Action? each = null)
        {
            double end = T + seconds;
            while (T < end) { T += 1.0 / 120; each?.Invoke(); foreach (var n in Nodes) n.Update(); }
        }
    }

    private static readonly List<string> Failures = new();
    private static void Check(bool ok, string what) { if (!ok) Failures.Add(what); }

    // Lobby friend list (playtest 2026-11-18): friends playing the same game first, offline last.
    private static void FriendList()
    {
        var input = new List<(int id, string name, byte status)>
        {
            (1, "zed", 0), (2, "Anna", 1), (3, "bob", 2), (4, "carl", 0), (5, "alice", 2), (6, "Dora", 1),
        };
        var sorted = DeltaCoop.Sidecar.Steam.FriendOrder.Sort(input);
        var names = string.Join(",", sorted.Select(f => f.name));
        Check(names == "alice,bob,Anna,Dora,carl,zed", "order was " + names);
        Check(sorted.Count == input.Count, "no friend lost");
        // stable: the same input gives the same order (the list must not jump between refreshes)
        var again = string.Join(",", DeltaCoop.Sidecar.Steam.FriendOrder.Sort(input.AsEnumerable().Reverse()).Select(f => f.name));
        Check(again == names, "order depends on Steam's enumeration order: " + again);
    }

    // Every release whose game messages change gets a new protocol number (0.11: messages 65-67 -> v11).
    private static void VersionMix()
    {
        Check(DeltaCoop.Sidecar.Protocol.Wire.ProtocolVersion == 13, "protocol version is " + DeltaCoop.Sidecar.Protocol.Wire.ProtocolVersion);
    }

    public static int RunAll()
    {
        var tests = new (string name, Action run)[]
        {
            ("handshake + stable ids (4 players, poor WAN)", Handshake),
            ("lobby: unique characters, empty slot, ready, start gating", LobbyRules),
            ("reliable channel: ordered exactly-once under 20% loss + dup + reorder", ReliableStress),
            ("game message routing: others / host / single player", Routing),
            ("player state relay + interpolation keeps every field (scale regression)", StateRelay),
            ("disconnect, reservation and reconnect into the same character", Reconnect),
            ("incompatible protocol version is rejected and logged once", VersionOnce),
            ("fifth player is refused (lobby full)", Full),
            ("10 simulated minutes, good WAN: no desync of lobby or messages", Soak),
            ("friend list order: playing this game, online, offline; by name", FriendList),
            ("protocol version is 13 (0.12.0-dev: host-released attacks, host enemies, enemy keys in battle messages - differs from 0.11.1)", VersionMix),
        };
        Console.WriteLine("=== DeltaCoop session self-tests ===");
        int failed = 0;
        foreach (var (name, run) in tests)
        {
            Failures.Clear();
            try { run(); } catch (Exception e) { Failures.Add("EXCEPTION " + e.GetType().Name + ": " + e.Message); }
            Console.WriteLine($"[{(Failures.Count == 0 ? "PASS" : "FAIL")}] {name}");
            foreach (var f in Failures) Console.WriteLine("       - " + f);
            if (Failures.Count > 0) failed++;
        }
        Console.WriteLine(failed == 0 ? $"ALL {tests.Length} TESTS PASSED" : $"{failed} TEST(S) FAILED");
        return failed == 0 ? 0 : 1;
    }

    private static (World w, CoopSession host, CoopSession[] clients) Make(LinkProfile p, int clients, int seed = 7)
    {
        var w = new World(p, seed);
        var host = w.Add(Role.Host, 100, 1, "Host");
        var cs = new CoopSession[clients];
        for (int i = 0; i < clients; i++) cs[i] = w.Add(Role.Client, (ulong)(200 + i), (ulong)(0xC0 + i), "C" + (i + 2));
        return (w, host, cs);
    }

    private static void Handshake()
    {
        var (w, host, cs) = Make(LinkProfile.PoorWan, 3);
        w.Run(6);
        Check(host.LocalId == 1, "host is not P1");
        var ids = cs.Select(c => c.LocalId).OrderBy(x => x).ToArray();
        Check(ids.SequenceEqual(new byte[] { 2, 3, 4 }), "client ids are " + string.Join(",", ids));
        Check(cs.All(c => c.Connected), "not all clients connected");
        Check(host.Lobby.Members.Count == 4, $"host lobby has {host.Lobby.Members.Count} members");
        Check(cs.All(c => c.Lobby.Members.Count == 4), "clients did not receive the 4-member lobby");
        Check(cs.All(c => c.Lobby.Members.Any(m => m.Name == "Host")), "host name missing on clients");
        w.Run(4);
        Check(cs.Select(c => c.LocalId).OrderBy(x => x).SequenceEqual(new byte[] { 2, 3, 4 }), "ids changed after extra HELLO retries");
    }

    private static void LobbyRules()
    {
        var (w, host, cs) = Make(LinkProfile.Lan, 2);
        w.Run(2);
        host.SetConfig(1, -1, "New game", 0b1110, 0b0010, 0);
        host.PickCharacter(CharId.Kris);
        cs[0].PickCharacter(CharId.Kris);                 // taken -> must be refused
        cs[1].PickCharacter(CharId.Noelle);               // not in this chapter -> refused
        w.Run(1);
        Check(host.Lobby.Find(1)!.Char == CharId.Kris, "host did not get Kris");
        Check(cs[0].Lobby.Find(cs[0].LocalId)!.Char == CharId.None, "client was allowed to take an occupied character");
        Check(cs[1].Lobby.Find(cs[1].LocalId)!.Char == CharId.None, "client picked a character missing from the chapter");
        cs[0].SetReady(true); w.Run(0.5);
        Check(!host.Lobby.Find(cs[0].LocalId)!.Ready, "ready accepted without a character");
        Check(host.Start().Length > 0, "start allowed while a player has no character");
        cs[0].PickCharacter(CharId.Susie); cs[1].PickCharacter(CharId.Ralsei); w.Run(0.5);
        Check(host.Start().Contains("not ready"), "start allowed while players are not ready");
        cs[0].SetReady(true); cs[1].SetReady(true); w.Run(0.5);
        // Swap through the empty slot: Susie -> none, Ralsei player -> Susie.
        cs[0].PickCharacter(CharId.None); w.Run(0.3);
        cs[1].PickCharacter(CharId.Susie); w.Run(0.3);
        cs[0].PickCharacter(CharId.Ralsei); w.Run(0.3);
        Check(host.Lobby.OwnerOf(CharId.Susie) == cs[1].LocalId && host.Lobby.OwnerOf(CharId.Ralsei) == cs[0].LocalId, "swap via the empty slot failed");
        Check(!host.Lobby.Find(cs[0].LocalId)!.Ready, "changing character must clear ready");
        cs[0].SetReady(true); cs[1].SetReady(true); w.Run(0.5);
        Check(host.Start() == "", "start refused although everyone is ready: " + host.Start());
        w.Run(0.5);
        Check(cs.All(c => c.Lobby.Started), "clients did not see the start");
        Check(cs.All(c => c.Lobby.Members.Select(m => m.Char).SequenceEqual(host.Lobby.Members.Select(m => m.Char))), "character table differs between peers");
        cs[0].PickCharacter(CharId.Kris); w.Run(0.5);
        Check(host.Lobby.Find(cs[0].LocalId)!.Char == CharId.Ralsei, "character changed after the game started");
    }

    private static void ReliableStress()
    {
        var (w, host, cs) = Make(LinkProfile.Awful, 2, seed: 99);
        w.Hub.DuplicateProbability = 0.15;
        w.Run(8);
        Check(cs.All(c => c.Connected), "clients failed to connect on the awful link");
        var rng = new Random(5);
        int n = 300;
        for (int i = 0; i < n; i++)
        {
            int len = i % 37 == 0 ? 5000 : 8 + rng.Next(40);   // some need fragmentation
            var msg = new byte[len];
            BitConverter.GetBytes(i).CopyTo(msg, 0);
            for (int k = 4; k < len; k++) msg[k] = (byte)(i + k);
            cs[0].SendGameMsg(true, CoopSession.TargetOthers, msg);
            if (i % 10 == 0) w.Run(0.05);
        }
        w.Run(40);
        foreach (var rcv in new[] { host, cs[1] })
        {
            var got = w.Inbox[rcv];
            Check(got.Count == n, $"{rcv.LocalName} received {got.Count}/{n} reliable messages");
            bool ordered = true, intact = true;
            for (int i = 0; i < got.Count; i++)
            {
                var d = got[i].data;
                if (BitConverter.ToInt32(d, 0) != i) ordered = false;
                for (int k = 4; k < d.Length; k++) if (d[k] != (byte)(i + k)) { intact = false; break; }
                if (got[i].from != cs[0].LocalId) intact = false;
            }
            Check(ordered, $"{rcv.LocalName}: reliable messages out of order / duplicated");
            Check(intact, $"{rcv.LocalName}: payload or sender corrupted");
        }
        Check(host.Retransmits + cs[0].Retransmits > 0, "no retransmissions happened — the link was not actually lossy");
    }

    private static void Routing()
    {
        var (w, host, cs) = Make(LinkProfile.Lan, 3);
        w.Run(2);
        cs[0].SendGameMsg(true, CoopSession.TargetOthers, new byte[] { 1 });
        cs[0].SendGameMsg(true, CoopSession.TargetHost, new byte[] { 2 });
        cs[0].SendGameMsg(true, cs[2].LocalId, new byte[] { 3 });
        host.SendGameMsg(true, CoopSession.TargetOthers, new byte[] { 4 });
        host.SendGameMsg(false, cs[1].LocalId, new byte[] { 5 });
        w.Run(1);
        string S(CoopSession s) => string.Join("", w.Inbox[s].Select(m => $"{m.from}:{m.data[0]} "));
        byte a = cs[0].LocalId;
        Check(S(host) == $"{a}:1 {a}:2 ", "host inbox = " + S(host));
        Check(S(cs[0]) == "1:4 ", "sender inbox = " + S(cs[0]));
        Check(S(cs[1]).Contains($"{a}:1") && S(cs[1]).Contains("1:4") && S(cs[1]).Contains("1:5") && !S(cs[1]).Contains(":2") && !S(cs[1]).Contains(":3"), "client B inbox = " + S(cs[1]));
        Check(S(cs[2]).Contains($"{a}:1") && S(cs[2]).Contains($"{a}:3") && S(cs[2]).Contains("1:4") && !S(cs[2]).Contains(":5"), "client C inbox = " + S(cs[2]));
    }

    private static void StateRelay()
    {
        var (w, host, cs) = Make(LinkProfile.GoodWan, 2);
        float x = 0;
        w.Run(8, () =>
        {
            x += 0.5f;
            cs[0].SubmitLocalState(new PlayerState { X = x, Y = 50, RoomId = 7, SpriteIndex = 839, XScale = 2, YScale = 2, Hp = 90 });
            host.SubmitLocalState(new PlayerState { X = 10, Y = 10, RoomId = 7, XScale = 1, YScale = 1 });
        });
        byte a = cs[0].LocalId;
        Check(cs[1].TryGetRemoteRender(a, out var st, out bool on) && on, "client B never saw client A (relay through the host)");
        Check(Math.Abs(st.X - x) < 60, $"relayed position is stale: {st.X} vs {x}");
        Check(st.XScale == 2 && st.YScale == 2, $"scale lost in interpolation: ({st.XScale},{st.YScale})");
        Check(st.SpriteIndex == 839 && st.RoomId == 7 && st.Hp == 90, "discrete fields lost in interpolation");
        Check(host.TryGetRemoteRender(a, out var hs, out _) && hs.XScale == 2, "host lost the scale");
        Check(cs[1].TryGetRemoteRender(1, out var h1, out _) && h1.XScale == 1, "host state not relayed to clients");
    }

    private static void Reconnect()
    {
        var (w, host, cs) = Make(LinkProfile.Lan, 2);
        w.Run(2);
        host.SetConfig(1, 0, "save", 0b1110, 0b1110, 0);
        host.PickCharacter(CharId.Kris); cs[0].PickCharacter(CharId.Susie); cs[1].PickCharacter(CharId.Ralsei); w.Run(0.5);
        cs[0].SetReady(true); cs[1].SetReady(true); w.Run(0.5);
        Check(host.Start() == "", "could not start");
        w.Run(0.5);
        byte pid = cs[0].LocalId;
        var left = new List<byte>(); host.OnPeerLeft = (id, _) => left.Add(id);
        var joined = new List<byte>(); host.OnPeerJoined = id => joined.Add(id);
        w.Nodes.Remove(cs[0]); w.Hub.Kill(200);                    // client A's machine vanishes
        w.Run(8);
        Check(left.Contains(pid), "host did not detect the disconnect");
        var m = host.Lobby.Find(pid);
        Check(m is not null && !m.Online && m.Char == CharId.Susie, "reservation not kept for the disconnected player");
        Check(cs[1].Lobby.Find(pid) is { Online: false }, "other client was not told the player is offline");
        // Same player (same token) comes back from a new address.
        var back = new CoopSession(Role.Client, w.Hub.CreateNode(250), new SessionConfig(), () => w.T, 0xC0, "C2");
        back.ConnectTo(100); w.Nodes.Add(back); var backBox = new List<(byte, byte[])>(); w.Inbox[back] = backBox;
        back.OnGameMsg = (f, d) => backBox.Add((f, d));
        w.Run(3);
        Check(back.Connected && back.LocalId == pid, $"reconnected as P{back.LocalId}, expected P{pid}");
        Check(joined.Contains(pid), "host did not raise a join event for the reconnect");
        Check(host.Lobby.Find(pid) is { Online: true, Char: CharId.Susie }, "character lost on reconnect");
        Check(back.Lobby.Started && back.Lobby.Find(pid)?.Char == CharId.Susie, "reconnected client has a stale lobby");
        host.SendGameMsg(true, pid, new byte[] { 9 }); w.Run(1);
        Check(w.Inbox[back].Count == 1, "reliable channel not usable after reconnect");
        // Host disappears: clients notice.
        w.Nodes.Remove(host); w.Hub.Kill(100);
        w.Run(8);
        Check(back.HostLost && cs[1].HostLost, "clients did not detect the host leaving");
    }

    private static void VersionOnce()
    {
        var w = new World(LinkProfile.Perfect);
        var host = w.Add(Role.Host, 100, 1, "Host");
        var old = w.Hub.CreateNode(300);
        for (int i = 0; i < 500; i++)
        {
            var pkt = Packet.Write(MsgType.Hello, 0, (ushort)i, b => { b.U64(5); b.Str("old"); });
            pkt[2] = 2; pkt[3] = 0;                                 // pretend to be protocol v2
            old.Send(100, pkt);
            w.Run(0.01);
        }
        int lines = w.Logs.Count(l => l.Contains("incompatible peer"));
        Check(lines == 1, $"version mismatch logged {lines} times (want exactly 1)");
        Check(host.PacketsRejected == 500, $"rejected {host.PacketsRejected}/500");
        Check(host.Lobby.Members.Count == 1, "an incompatible peer entered the lobby");
        bool rejected = false;
        while (old.TryReceive(out _, out var d)) if (d.Length > 4 && d[4] == (byte)MsgType.Reject) rejected = true;
        Check(rejected, "the incompatible peer was not told why");
    }

    private static void Full()
    {
        var (w, host, cs) = Make(LinkProfile.Lan, 3);
        w.Run(2);
        var fifth = w.Add(Role.Client, 290, 0xEE, "C5");
        w.Run(3);
        Check(!fifth.Connected && fifth.RejectReason == DisconnectReason.SessionFull, "fifth player was not refused");
        Check(host.Lobby.Members.Count == 4, "lobby grew beyond 4");
    }

    private static void Soak()
    {
        var (w, host, cs) = Make(LinkProfile.GoodWan, 2);
        w.Run(3);
        host.SetConfig(1, -1, "", 0b1110, 0b0010, 0);
        int sent = 0; float x = 0; int tick = 0;
        w.Run(600, () =>
        {
            tick++; x += 0.3f;
            host.SubmitLocalState(new PlayerState { X = x, Y = 1, RoomId = 1, XScale = 2, YScale = 2 });
            cs[0].SubmitLocalState(new PlayerState { X = -x, Y = 2, RoomId = 1, XScale = 2, YScale = 2 });
            if (tick % 120 == 0) { cs[0].SendGameMsg(true, CoopSession.TargetOthers, BitConverter.GetBytes(sent)); sent++; }
            if (tick % 1200 == 0) cs[1].PickCharacter((byte)(1 + (tick / 1200) % 3));
        });
        w.Run(5);
        Check(cs.All(c => c.Connected), "a client dropped during the soak");
        Check(w.Inbox[host].Count == sent && w.Inbox[cs[1]].Count == sent, $"reliable messages lost: host {w.Inbox[host].Count}, peer {w.Inbox[cs[1]].Count}, sent {sent}");
        for (int i = 0; i < w.Inbox[host].Count; i++) if (BitConverter.ToInt32(w.Inbox[host][i].data, 0) != i) { Check(false, "soak messages out of order"); break; }
        Check(cs.All(c => c.Lobby.Members.Select(m => m.Char).SequenceEqual(host.Lobby.Members.Select(m => m.Char))), "lobby drifted between peers");
        Check(host.RttMs > 40 && host.RttMs < 140, $"RTT estimate off: {host.RttMs:F0} ms (link is ~70 ms)");
        Check(cs[1].TryGetRemoteRender(cs[0].LocalId, out var st, out bool on) && on && Math.Abs(st.X + x) < 40, "relayed position drifted");
    }
}
