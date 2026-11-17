using DeltaCoop.Sidecar.Protocol;

namespace DeltaCoop.Sidecar.Session;

/// <summary>Playable characters. Values match DELTARUNE's own character ids (global.char[]).</summary>
public static class CharId
{
    public const byte None = 0, Kris = 1, Susie = 2, Ralsei = 3, Noelle = 4;
    public const byte Max = 4;
    public static string Name(byte c) => c switch { 1 => "Kris", 2 => "Susie", 3 => "Ralsei", 4 => "Noelle", _ => "-" };
}

public sealed class LobbyMember
{
    public byte Pid;
    public string Name = "";
    public byte Char;        // CharId; 0 = not chosen yet
    public bool Ready;
    public bool Online = true;
}

/// <summary>
/// The pre-game lobby: who is here, which character each player owns, the chapter
/// and save the host chose, and whether the game has started. The HOST owns this
/// state; clients only send requests and render the copy the host broadcasts.
/// </summary>
public sealed class LobbyModel
{
    public const int MaxPlayers = 4;

    public byte Chapter;                 // 0 = not chosen
    public sbyte SaveSlot = -1;          // -1 = new game, 0..2 = host save slot
    public string SaveLabel = "";        // human-readable summary of the chosen save
    public byte CharMask = 0b0000_1110;  // bit c set => character c selectable (default Kris/Susie/Ralsei)
    public byte PartyMask = 0b0000_0010; // bit c set => character c is in the party in the chosen save
    public bool KrisCanEquip;            // permission: the Kris player manages characters nobody plays
    public byte Options;                 // bit0 story votes, bit1 ready-check before boss battles (host setting)
    public bool Started;
    public byte StartNonce;              // bumps on every start, so clients can detect a (re)start
    public readonly List<LobbyMember> Members = new();

    /// <summary>Wire flags: bit0 Kris manages unowned characters, bit1 started, bits2+ Options.</summary>
    public byte Flags => (byte)((KrisCanEquip ? 1 : 0) | (Started ? 2 : 0) | (Options << 2));

    public LobbyMember? Find(byte pid) => Members.Find(m => m.Pid == pid);
    public byte OwnerOf(byte ch) { foreach (var m in Members) if (m.Char == ch && ch != 0) return m.Pid; return 0; }

    // ---------------- host-side rules ----------------

    public LobbyMember AddOrRevive(byte pid, string name)
    {
        var m = Find(pid);
        if (m is null) { m = new LobbyMember { Pid = pid }; Members.Add(m); Members.Sort((a, b) => a.Pid.CompareTo(b.Pid)); }
        m.Online = true;
        if (name.Length > 0) m.Name = name;
        return m;
    }

    /// <summary>Character c is selectable in this chapter and not owned by another member.</summary>
    public bool CanPick(byte pid, byte c)
    {
        if (Started) return false;
        if (c == CharId.None) return true;                       // "empty" is always allowed
        if (c > CharId.Max || (CharMask & (1 << c)) == 0) return false;
        byte owner = OwnerOf(c);
        return owner == 0 || owner == pid;
    }

    public bool Pick(byte pid, byte c)
    {
        var m = Find(pid);
        if (m is null || !CanPick(pid, c)) return false;
        if (m.Char != c) m.Ready = false;                         // changing character un-readies
        m.Char = c;
        return true;
    }

    public bool SetReady(byte pid, bool ready)
    {
        var m = Find(pid);
        if (m is null || Started) return false;
        if (ready && m.Char == CharId.None) return false;         // cannot be ready without a character
        m.Ready = ready;
        return true;
    }

    /// <summary>Why the lobby cannot start yet ("" = it can).</summary>
    public string StartBlocker(byte hostPid)
    {
        if (Chapter == 0) return "no chapter selected";
        // The story, camera and cutscenes are built around Kris: someone has to play them.
        if (OwnerOf(CharId.Kris) == 0) return "someone must play Kris";
        foreach (var m in Members)
        {
            if (!m.Online) continue;
            if (m.Char == CharId.None) return $"P{m.Pid} has no character";
            if (!m.Ready && m.Pid != hostPid) return $"P{m.Pid} is not ready";
        }
        return "";
    }

    /// <summary>
    /// A member dropped. Before the game starts the slot (and its character) is
    /// released; after it started the reservation is kept so the same player can
    /// reconnect into the same character.
    /// </summary>
    public void MarkOffline(byte pid)
    {
        var m = Find(pid);
        if (m is null) return;
        m.Online = false; m.Ready = false;
        if (!Started) Members.Remove(m);
    }

    /// <summary>A new chapter/save changes which characters exist: drop picks that are no longer valid.</summary>
    public void RevalidatePicks()
    {
        foreach (var m in Members)
            if (m.Char != 0 && (CharMask & (1 << m.Char)) == 0) { m.Char = 0; m.Ready = false; }
    }

    // ---------------- wire ----------------

    public void Write(ByteWriter w)
    {
        w.U8(Chapter); w.U8(unchecked((byte)SaveSlot)); w.Str(SaveLabel);
        w.U8(CharMask); w.U8(PartyMask);
        w.U8(Flags); w.U8(StartNonce);
        w.U8((byte)Members.Count);
        foreach (var m in Members)
        {
            w.U8(m.Pid); w.U8(m.Char);
            w.U8((byte)((m.Ready ? 1 : 0) | (m.Online ? 2 : 0)));
            w.Str(m.Name);
        }
    }

    public static LobbyModel Read(ref ByteReader r)
    {
        var l = new LobbyModel
        {
            Chapter = r.U8(), SaveSlot = unchecked((sbyte)r.U8()), SaveLabel = r.Str(),
            CharMask = r.U8(), PartyMask = r.U8(),
        };
        byte f = r.U8(); l.KrisCanEquip = (f & 1) != 0; l.Started = (f & 2) != 0; l.Options = (byte)(f >> 2);
        l.StartNonce = r.U8();
        int n = r.U8();
        for (int i = 0; i < n; i++)
        {
            var m = new LobbyMember { Pid = r.U8(), Char = r.U8() };
            byte mf = r.U8(); m.Ready = (mf & 1) != 0; m.Online = (mf & 2) != 0;
            m.Name = r.Str();
            l.Members.Add(m);
        }
        return l;
    }
}
