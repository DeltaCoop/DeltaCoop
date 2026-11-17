using UndertaleModLib;
using UndertaleModLib.Compiler;

namespace DeltaCoop.Patcher;

/// <summary>
/// The actual patch logic. Kept in its own type so it is JITed only after the
/// assembly-resolve handler in Program is registered.
/// </summary>
public static class Patch
{
    /// <summary>
    /// Build a modded data.win: import the mod's GML (global scripts + object events),
    /// apply its hooks to existing game code, set object properties, save and verify.
    ///
    /// Mod layout under <paramref name="modRoot"/>:
    ///   common/    applied to every chapter          (*.gml, *.hooks, objects.txt)
    ///   chapterN/  chapter-specific additions/overrides
    ///   launcher/  applied to the root (chapter select) data.win only
    /// *.gml files are named after the code entry they define (gml_GlobalScript_x,
    /// gml_Object_obj_x_Step_0, ...). Hook syntax is documented in docs/BUILD.md.
    /// </summary>
    public static int Apply(string inPath, string outPath, string modRoot, string target, string? saveDirName)
    {
        Console.WriteLine($"[patcher] loading {inPath}");
        UndertaleData data;
        using (var fs = new FileStream(inPath, FileMode.Open, FileAccess.Read))
            data = UndertaleIO.Read(fs);
        Console.WriteLine($"[patcher] loaded '{data.GeneralInfo.Name?.Content}'. objects={data.GameObjects.Count} code={data.Code.Count} rooms={data.Rooms.Count}");

        int chapter = target.StartsWith("chapter") ? int.Parse(target.AsSpan(7)) : 0;
        // Several mod roots may be given separated by ';' (DeltaCoop first, then add-on mods).
        var dirs = new List<string>();
        foreach (var root in modRoot.Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
        {
            if (chapter > 0) dirs.Add(Path.Combine(root, "common"));
            dirs.Add(Path.Combine(root, target));
        }
        dirs = dirs.Where(Directory.Exists).ToList();
        if (dirs.Count == 0) throw new Exception($"no mod sources for target '{target}' under {modRoot}");

        // 1) GML files (later dirs override earlier ones by name).
        var gml = new SortedDictionary<string, string>(StringComparer.Ordinal);
        foreach (var d in dirs)
            foreach (var f in Directory.GetFiles(d, "gml_*.gml", SearchOption.AllDirectories))
                gml[Path.GetFileNameWithoutExtension(f)] = File.ReadAllText(f);
        // The compiler resolves calls against functions that already exist in the data
        // file, so sibling functions of a new script are unknown while it compiles.
        // Pass 1 therefore imports every global script as empty stubs (same names and
        // parameters); pass 2 below replaces them with the real bodies.
        var stubs = new CodeImportGroup(data) { AutoCreateAssets = true, MainThreadAction = a => a() };
        int stubCount = 0;
        foreach (var kv in gml.Where(k => k.Key.StartsWith("gml_GlobalScript_")))
        {
            var sb = new System.Text.StringBuilder();
            foreach (System.Text.RegularExpressions.Match m in System.Text.RegularExpressions.Regex.Matches(kv.Value, @"^function\s+(\w+)\s*\(([^)]*)\)", System.Text.RegularExpressions.RegexOptions.Multiline))
            { sb.AppendLine("function " + m.Groups[1].Value + "(" + m.Groups[2].Value + ")"); sb.AppendLine("{"); sb.AppendLine("}"); stubCount++; }
            stubs.QueueReplace(kv.Key, sb.ToString());
        }
        if (stubCount > 0) { stubs.Import(); Console.WriteLine($"[patcher] declared {stubCount} functions"); }

        // Created only now, so its function tables include the declarations above.
        var group = new CodeImportGroup(data) { AutoCreateAssets = true, MainThreadAction = a => a() };
        var glob = new UndertaleModLib.Decompiler.GlobalDecompileContext(data);
        foreach (var kv in gml) group.QueueReplace(kv.Key, kv.Value);
        Console.WriteLine($"[patcher] queued {gml.Count} code entries");

        // 2) Hooks into existing game code.
        int hooks = 0;
        foreach (var d in dirs)
            foreach (var f in Directory.GetFiles(d, "*.hooks", SearchOption.AllDirectories).OrderBy(x => x, StringComparer.Ordinal))
                hooks += ApplyHooks(data, glob, group, f, chapter);
        Console.WriteLine($"[patcher] queued {hooks} hooks");

        Console.WriteLine("[patcher] importing (compiling GML)...");
        group.Import();
        Console.WriteLine("[patcher] import OK");

        // 3) Object properties.
        foreach (var d in dirs)
        {
            string of = Path.Combine(d, "objects.txt");
            if (!File.Exists(of)) continue;
            foreach (var raw in File.ReadAllLines(of))
            {
                var line = raw.Trim();
                if (line.Length == 0 || line.StartsWith('#')) continue;
                var parts = line.Split(' ', StringSplitOptions.RemoveEmptyEntries);
                var obj = data.GameObjects.ByName(parts[0]) ?? throw new Exception($"objects.txt: '{parts[0]}' was not created by the import");
                foreach (var kvp in parts.Skip(1))
                {
                    var kv = kvp.Split('=');
                    switch (kv[0])
                    {
                        case "persistent": obj.Persistent = kv[1] == "1"; break;
                        case "visible": obj.Visible = kv[1] == "1"; break;
                        case "depth": obj.Depth = int.Parse(kv[1]); break;
                        default: throw new Exception($"objects.txt: unknown property '{kv[0]}'");
                    }
                }
            }
        }

        // 4) Optional: a separate save area (development/test builds only), so test
        //    runs can never touch the player's real saves.
        if (!string.IsNullOrEmpty(saveDirName))
        {
            data.GeneralInfo.Name = data.Strings.MakeString(saveDirName);
            Console.WriteLine($"[patcher] save area renamed to '{saveDirName}' (dev build)");
        }

        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(outPath))!);
        using (var fs = new FileStream(outPath, FileMode.Create, FileAccess.Write))
            UndertaleIO.Write(fs, data);
        Console.WriteLine($"[patcher] saved {outPath}");

        // 5) Verify: reload and make sure every code entry we defined exists and is non-empty.
        UndertaleData check;
        using (var fs = new FileStream(outPath, FileMode.Open, FileAccess.Read))
            check = UndertaleIO.Read(fs);
        bool ok = true;
        foreach (var name in gml.Keys)
        {
            var c = check.Code.ByName(name);
            if (c is null || c.Length == 0) { Console.Error.WriteLine($"[verify] MISSING/EMPTY {name}"); ok = false; }
        }
        Console.WriteLine(ok ? $"[verify] PASS - {gml.Count} entries + {hooks} hooks ({target})" : "[verify] FAIL");
        return ok ? 0 : 3;
    }

    // Hook file: blocks introduced by a directive line.
    //   [chapters 1 2]            limit the following blocks to these chapters ("all" resets)
    //   [append <entry>] ...      add code at the end of an existing entry
    //   [prepend <entry>] ...     add code at the start
    //   [replace <entry>] find... [with] replacement...   exact text replace in the decompiled entry
    //   [regex <entry>] pattern   [with] replacement
    //   prefix "optional " makes a block a no-op when the entry or text does not exist
    //   [end] closes a block; lines starting with ';;' are comments.
    private static int ApplyHooks(UndertaleData data, UndertaleModLib.Decompiler.GlobalDecompileContext glob, CodeImportGroup group, string file, int chapter)
    {
        int count = 0; bool active = true;
        var lines = File.ReadAllLines(file);
        for (int i = 0; i < lines.Length; i++)
        {
            string line = lines[i].Trim();
            if (line.Length == 0 || line.StartsWith(";;")) continue;
            if (!line.StartsWith('[')) throw new Exception($"{Path.GetFileName(file)}:{i + 1}: expected a [directive], got '{line}'");
            string dir = line.Trim('[', ']');
            if (dir.StartsWith("chapters"))
            {
                var which = dir.Split(' ', StringSplitOptions.RemoveEmptyEntries).Skip(1).ToArray();
                active = which.Contains("all") || which.Contains(chapter.ToString());
                continue;
            }
            bool optional = dir.StartsWith("optional ");
            if (optional) dir = dir[9..];
            var dp = dir.Split(' ', 2);
            string kind = dp[0], entry = dp.Length > 1 ? dp[1].Trim() : "";
            var a = new List<string>(); var b = new List<string>(); var cur = a; bool closed = false;
            for (i++; i < lines.Length; i++)
            {
                string t = lines[i].Trim();
                if (t == "[end]") { closed = true; break; }
                if (t == "[with]") { cur = b; continue; }
                if (t.StartsWith(";;")) continue;
                cur.Add(lines[i]);
            }
            if (!closed) throw new Exception($"{Path.GetFileName(file)}: block [{dir}] is missing [end]");
            if (!active) continue;
            string where = $"{Path.GetFileName(file)} [{kind} {entry}]";
            var code = data.Code.ByName(entry);
            if (code is null)
            {
                if (optional) { Console.WriteLine($"[hook] skipped (no such entry): {where}"); continue; }
                throw new Exception($"{where}: code entry not found in this data.win");
            }
            string A = string.Join("\n", a), B = string.Join("\n", b);
            switch (kind)
            {
                case "append": group.QueueAppend(entry, A); break;
                case "prepend": group.QueuePrepend(entry, A); break;
                case "replace":
                case "regex":
                {
                    string src = new Underanalyzer.Decompiler.DecompileContext(glob, code, data.ToolInfo.DecompilerSettings).DecompileToString();
                    string find = A.Trim();
                    bool found = kind == "regex" ? System.Text.RegularExpressions.Regex.IsMatch(src, find) : src.Contains(find);
                    if (!found)
                    {
                        if (optional) { Console.WriteLine($"[hook] skipped (text not found): {where}"); continue; }
                        throw new Exception($"{where}: text to replace was not found:\n{find}");
                    }
                    if (kind == "regex") group.QueueRegexFindReplace(entry, find, B.Trim(), true);
                    else group.QueueFindReplace(entry, find, B.Trim(), true);
                    break;
                }
                default: throw new Exception($"{where}: unknown directive");
            }
            count++;
        }
        return count;
    }

    /// <summary>
    /// Decompile every event code entry of a game object to GML (and optionally named
    /// scripts). Read-only — used to confirm how the real game sets things before we
    /// mirror them in the mod. Prints to stdout; also writes <outDir>/&lt;name&gt;.gml if given.
    /// </summary>
    public static int Decompile(string inPath, string objName, string[] extraCode, string? outDir)
    {
        if (!File.Exists(inPath)) throw new FileNotFoundException("input not found", inPath);
        UndertaleData data;
        using (var fs = new FileStream(inPath, FileMode.Open, FileAccess.Read))
            data = UndertaleIO.Read(fs);

        var glob = new UndertaleModLib.Decompiler.GlobalDecompileContext(data);
        var settings = data.ToolInfo.DecompilerSettings;

        var names = new List<string>();
        var obj = data.GameObjects.ByName(objName);
        if (obj is not null)
        {
            foreach (var evList in obj.Events)
                foreach (var ev in evList)
                    foreach (var act in ev.Actions)
                        if (act.CodeId?.Name?.Content is string n) names.Add(n);
        }
        else Console.Error.WriteLine($"[decompile] object '{objName}' not found; only extra code (if any)");
        foreach (var e in extraCode) names.Add(e);

        if (names.Count == 0) { Console.Error.WriteLine("[decompile] nothing to decompile"); return 2; }
        if (outDir is not null) Directory.CreateDirectory(outDir);

        foreach (var name in names)
        {
            var code = data.Code.ByName(name);
            if (code is null) { Console.WriteLine($"// MISSING {name}"); continue; }
            string gml;
            try { gml = new Underanalyzer.Decompiler.DecompileContext(glob, code, settings).DecompileToString(); }
            catch (Exception ex) { gml = "// DECOMPILE FAILED: " + ex.Message; }
            Console.WriteLine($"\n// ======== {name} ({code.Length} bytes) ========");
            Console.WriteLine(gml);
            if (outDir is not null) File.WriteAllText(Path.Combine(outDir, name + ".gml"), gml);
        }
        return 0;
    }

    /// <summary>Write asset name tables only (fast; no decompilation).</summary>
    public static int Names(string inPath, string outDir)
    {
        UndertaleData data;
        using (var fs = new FileStream(inPath, FileMode.Open, FileAccess.Read))
            data = UndertaleIO.Read(fs);
        Directory.CreateDirectory(outDir);
        File.WriteAllLines(Path.Combine(outDir, "_objects.txt"), data.GameObjects.Select((o, i) => $"{i}	{o?.Name?.Content}"));
        File.WriteAllLines(Path.Combine(outDir, "_rooms.txt"), data.Rooms.Select((o, i) => $"{i}	{o?.Name?.Content}"));
        File.WriteAllLines(Path.Combine(outDir, "_sprites.txt"), data.Sprites.Select((o, i) => $"{i}	{o?.Name?.Content}"));
        File.WriteAllLines(Path.Combine(outDir, "_code.txt"), data.Code.Where(c => c.ParentEntry is null).Select(c => c.Name.Content));
        Console.WriteLine($"[names] {data.GeneralInfo.Name?.Content}: {data.Sprites.Count} sprites, {data.GameObjects.Count} objects -> {outDir}");
        return 0;
    }

    /// <summary>Decompile EVERY root code entry to <outDir>/&lt;name&gt;.gml (research; read-only).</summary>
    public static int DumpAll(string inPath, string outDir)
    {
        if (!File.Exists(inPath)) throw new FileNotFoundException("input not found", inPath);
        UndertaleData data;
        using (var fs = new FileStream(inPath, FileMode.Open, FileAccess.Read))
            data = UndertaleIO.Read(fs);
        Directory.CreateDirectory(outDir);
        var glob = new UndertaleModLib.Decompiler.GlobalDecompileContext(data);
        var settings = data.ToolInfo.DecompilerSettings;
        int ok = 0, fail = 0;
        var roots = data.Code.Where(c => c is not null && c.ParentEntry is null).ToList();
        Parallel.ForEach(roots, code =>
        {
            string name = code.Name.Content;
            try
            {
                string gml = new Underanalyzer.Decompiler.DecompileContext(glob, code, settings).DecompileToString();
                File.WriteAllText(Path.Combine(outDir, name + ".gml"), gml);
                Interlocked.Increment(ref ok);
            }
            catch (Exception ex)
            {
                File.WriteAllText(Path.Combine(outDir, name + ".FAILED.txt"), ex.Message);
                Interlocked.Increment(ref fail);
            }
        });
        // Object/room/sprite name tables help map numeric ids in decompiled code.
        File.WriteAllLines(Path.Combine(outDir, "_objects.txt"), data.GameObjects.Select((o, i) => $"{i}\t{o?.Name?.Content}\tparent={o?.ParentId?.Name?.Content}\tpersistent={o?.Persistent}"));
        File.WriteAllLines(Path.Combine(outDir, "_rooms.txt"), data.Rooms.Select((o, i) => $"{i}\t{o?.Name?.Content}"));
        File.WriteAllLines(Path.Combine(outDir, "_sprites.txt"), data.Sprites.Select((o, i) => $"{i}\t{o?.Name?.Content}"));
        File.WriteAllLines(Path.Combine(outDir, "_room_order.txt"), data.GeneralInfo.RoomOrder.Select((o, i) => $"{i}\t{o?.Resource?.Name?.Content}"));
        Console.WriteLine($"[dumpall] {ok} decompiled, {fail} failed -> {outDir}");
        return 0;
    }

    public static int Inspect(string inPath, string roomName)
    {
        if (!File.Exists(inPath)) throw new FileNotFoundException("input not found", inPath);
        UndertaleData data;
        using (var fs = new FileStream(inPath, FileMode.Open, FileAccess.Read))
            data = UndertaleIO.Read(fs);

        Console.WriteLine($"rooms={data.Rooms.Count}; room[0]={data.Rooms[0].Name?.Content}");
        var room = data.Rooms.ByName(roomName) ?? data.Rooms[0];
        Console.WriteLine($"inspecting room '{room.Name?.Content}' (persistent={room.Persistent})");
        Console.WriteLine($"  flat GameObjects: {room.GameObjects.Count}");
        foreach (var go in room.GameObjects)
            Console.WriteLine($"    - {go.ObjectDefinition?.Name?.Content} @ ({go.X},{go.Y}) createCode={(go.CreationCode?.Name?.Content ?? "-")}");
        Console.WriteLine($"  layers: {room.Layers?.Count ?? 0}");
        if (room.Layers != null)
            foreach (var ly in room.Layers)
                Console.WriteLine($"    - layer '{ly.LayerName?.Content}' type={ly.LayerType} instances={(ly.InstancesData?.Instances?.Count ?? 0)}");
        return 0;
    }
}
