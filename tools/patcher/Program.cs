using System.Runtime.Loader;
using DeltaCoop.Patcher;

// DeltaCoop headless patcher.
// Applies the Phase 1 multiplayer GML to a COPY of a DELTARUNE data.win using the
// UndertaleModTool library directly (no GUI). Never point --in at the original.
//
//   DeltaCoopPatcher --in <data.win> --out <data.win> --gml <gmlRootDir> [--umt <dir>]
//
// It: imports the GML (auto-creating obj_mp_net + obj_mp_remote and their events),
// appends a guarded spawner to obj_mainchara's Create event, marks obj_mp_net
// persistent, saves, then reloads to verify.

const string DefaultUmt = @"C:\projects\DeltaCoop\UndertaleModTool";

string umtDir = GetArg(args, "--umt", DefaultUmt);

// Resolve UndertaleModLib + its dependencies from the UMT folder. Must be set
// BEFORE any UndertaleModLib type is touched, so the real work lives in Run(),
// a separate method JITed only after this handler is registered.
AssemblyLoadContext.Default.Resolving += (ctx, name) =>
{
    string candidate = Path.Combine(umtDir, name.Name + ".dll");
    return File.Exists(candidate) ? ctx.LoadFromAssemblyPath(candidate) : null;
};

try
{
    return Run(args);
}
catch (Exception e)
{
    Console.Error.WriteLine("PATCH FAILED: " + e.Message);
    Console.Error.WriteLine(e);
    return 1;
}

static int Run(string[] args)
{
    if (args.Length > 0 && args[0] == "inspect")
        return Patch.Inspect(GetArg(args, "--in", ""), GetArg(args, "--room", "ROOM_INITIALIZE"));

    if (args.Length > 0 && args[0] == "names")
        return Patch.Names(GetArg(args, "--in", ""), GetArg(args, "--out", ""));

    if (args.Length > 0 && args[0] == "dumpall")
        return Patch.DumpAll(GetArg(args, "--in", ""), GetArg(args, "--out", ""));

    if (args.Length > 0 && args[0] == "decompile")
    {
        string code = GetArg(args, "--code", "");
        string[] extra = code == "" ? Array.Empty<string>() : code.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        string outDir = GetArg(args, "--out", "");
        return Patch.Decompile(GetArg(args, "--in", ""), GetArg(args, "--obj", "obj_mainchara"), extra, outDir == "" ? null : outDir);
    }

    string inPath  = GetArg(args, "--in", "");
    string outPath = GetArg(args, "--out", "");
    string modRoot = GetArg(args, "--mod", "");
    string target  = GetArg(args, "--target", "");

    if (inPath == "" || outPath == "" || modRoot == "" || target == "")
    {
        Console.Error.WriteLine("usage: DeltaCoopPatcher --in <data.win> --out <data.win> --mod <src/game> --target <launcher|chapterN> [--savedir <name>] [--umt <dir>]");
        return 2;
    }
    if (!File.Exists(inPath)) throw new FileNotFoundException("input data.win not found", inPath);
    foreach (var mr in modRoot.Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
        if (!Directory.Exists(mr)) throw new DirectoryNotFoundException("mod root not found: " + mr);
    if (Path.GetFullPath(inPath).Equals(Path.GetFullPath(outPath), StringComparison.OrdinalIgnoreCase))
        throw new Exception("refusing to overwrite the input in place; choose a different --out");

    string save = GetArg(args, "--savedir", "");
    return Patch.Apply(inPath, outPath, modRoot, target, save == "" ? null : save);
}

static string GetArg(string[] a, string key, string def)
{
    int i = Array.IndexOf(a, key);
    return (i >= 0 && i + 1 < a.Length) ? a[i + 1] : def;
}
