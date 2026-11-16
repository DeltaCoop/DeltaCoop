using UndertaleModLib;
using UndertaleModLib.Compiler;

namespace DeltaCoop.Patcher;

/// <summary>
/// The actual patch logic. Kept in its own type so it is JITed only after the
/// assembly-resolve handler in Program is registered.
/// </summary>
public static class Patch
{
    // Guarded spawner appended to obj_mainchara's Create event: creates the
    // persistent net manager exactly once, wherever the local player exists.
    private const string SpawnerGml =
        "if (instance_number(obj_mp_net) == 0) instance_create_depth(0, 0, 0, obj_mp_net);";

    private const string SpawnTargetEvent = "gml_Object_obj_mainchara_Create_0";

    public static int Apply(string inPath, string outPath, string gmlRoot)
    {
        Console.WriteLine($"[patcher] loading {inPath}");
        UndertaleData data;
        using (var fs = new FileStream(inPath, FileMode.Open, FileAccess.Read))
            data = UndertaleIO.Read(fs);
        Console.WriteLine($"[patcher] loaded. objects={data.GameObjects.Count} code={data.Code.Count} rooms={data.Rooms.Count}");

        var group = new CodeImportGroup(data)
        {
            AutoCreateAssets = true,
            MainThreadAction = a => a(),   // headless: run inline
        };

        // 1) Import all object event GML (auto-creates objects + events by name).
        string[] files = Directory.GetFiles(gmlRoot, "gml_*.gml", SearchOption.AllDirectories);
        Array.Sort(files, StringComparer.Ordinal);
        if (files.Length == 0) throw new Exception("no gml_*.gml files found under " + gmlRoot);
        foreach (string f in files)
        {
            string name = Path.GetFileNameWithoutExtension(f);
            string code = File.ReadAllText(f);
            group.QueueReplace(name, code);
            Console.WriteLine($"[patcher] queued {name}");
        }

        // 2) Append the spawner to a boot controller (obj_gamecontroller Create,
        //    created in ROOM_INITIALIZE at startup) so networking inits at boot and
        //    persists everywhere. Fall back to obj_mainchara if not present.
        string[] spawnCandidates =
        {
            "gml_Object_obj_gamecontroller_Create_0",   // boot, preferred
            SpawnTargetEvent,                            // obj_mainchara Create
            "gml_Object_obj_mainchara_Step_0",
        };
        string? spawnTarget = null;
        foreach (var c in spawnCandidates)
            if (data.Code.ByName(c) is not null) { spawnTarget = c; break; }

        if (spawnTarget is not null)
        {
            group.QueueAppend(spawnTarget, SpawnerGml);
            Console.WriteLine($"[patcher] queued spawner append to {spawnTarget}");
        }
        else
        {
            Console.WriteLine("[patcher] WARNING: obj_mainchara Create/Step not found; " +
                "net manager will not auto-spawn. Place obj_mp_net manually or adjust target.");
        }

        // 3) Compile + apply everything.
        Console.WriteLine("[patcher] importing (compiling GML)...");
        group.Import();
        Console.WriteLine("[patcher] import OK");

        // 4) Mark the net manager persistent.
        var netObj = data.GameObjects.ByName("obj_mp_net");
        if (netObj is null) throw new Exception("obj_mp_net was not created by import");
        netObj.Persistent = true;
        Console.WriteLine("[patcher] obj_mp_net.Persistent = true");

        var remoteObj = data.GameObjects.ByName("obj_mp_remote");
        if (remoteObj is null) throw new Exception("obj_mp_remote was not created by import");

        // 5) Save.
        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(outPath))!);
        Console.WriteLine($"[patcher] saving {outPath}");
        using (var fs = new FileStream(outPath, FileMode.Create, FileAccess.Write))
            UndertaleIO.Write(fs, data);
        Console.WriteLine("[patcher] saved");

        // 6) Verify by reloading the written file.
        return Verify(outPath);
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

    private static int Verify(string path)
    {
        Console.WriteLine("[verify] reloading written file...");
        UndertaleData data;
        using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read))
            data = UndertaleIO.Read(fs);

        var net = data.GameObjects.ByName("obj_mp_net");
        var remote = data.GameObjects.ByName("obj_mp_remote");
        string[] expectCode =
        {
            "gml_Object_obj_mp_net_Create_0",
            "gml_Object_obj_mp_net_Step_0",
            "gml_Object_obj_mp_net_Other_68",
            "gml_Object_obj_mp_net_Draw_64",
            "gml_Object_obj_mp_net_Destroy_0",
            "gml_Object_obj_mp_remote_Create_0",
            "gml_Object_obj_mp_remote_Step_0",
            "gml_Object_obj_mp_remote_Draw_0",
        };

        bool ok = true;
        if (net is null) { Console.Error.WriteLine("[verify] MISSING obj_mp_net"); ok = false; }
        else Console.WriteLine($"[verify] obj_mp_net present (persistent={net.Persistent})");
        if (remote is null) { Console.Error.WriteLine("[verify] MISSING obj_mp_remote"); ok = false; }
        else Console.WriteLine("[verify] obj_mp_remote present");

        foreach (var c in expectCode)
        {
            var entry = data.Code.ByName(c);
            if (entry is null) { Console.Error.WriteLine($"[verify] MISSING code {c}"); ok = false; }
            else Console.WriteLine($"[verify] code {c}: {entry.Length} bytes compiled");
        }

        // Confirm the spawner made it into obj_mainchara (best-effort; bytecode present).
        var mc = data.Code.ByName("gml_Object_obj_mainchara_Create_0");
        if (mc is not null) Console.WriteLine($"[verify] obj_mainchara Create present ({mc.Length} bytes)");

        Console.WriteLine(ok ? "[verify] PASS — patched data.win is structurally valid" : "[verify] FAIL");
        return ok ? 0 : 3;
    }
}
