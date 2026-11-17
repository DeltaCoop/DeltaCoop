using DeltaCoop.Sidecar.Diagnostics;

namespace DeltaCoop.Sidecar.Runtime;

/// <summary>
/// The player's personal DeltaCoop settings (soul/HUD opacity, labels, markers...). They are
/// kept by the sidecar in %LOCALAPPDATA%\DeltaCoop\prefs.json - never in the game's save
/// folder - and handed to the game whenever it connects. The content is an opaque JSON
/// object owned by the game; the sidecar only stores it. DELTACOOP_PREFS overrides the path
/// (tests use it to keep each instance separate).
/// </summary>
public static class Prefs
{
    public static string PathName
    {
        get
        {
            var env = Environment.GetEnvironmentVariable("DELTACOOP_PREFS");
            if (!string.IsNullOrWhiteSpace(env)) return env;
            return System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "DeltaCoop", "prefs.json");
        }
    }

    public static string Load()
    {
        try { var p = PathName; if (File.Exists(p)) { var s = File.ReadAllText(p).Trim(); if (s.StartsWith('{') && s.Length < 4000) return s; } }
        catch (IOException) { } catch (UnauthorizedAccessException) { }
        return "{}";
    }

    public static void Save(string json, Log log)
    {
        json = (json ?? "").Trim();
        if (!json.StartsWith('{') || json.Length > 4000) return;
        try
        {
            var p = PathName;
            Directory.CreateDirectory(System.IO.Path.GetDirectoryName(p)!);
            File.WriteAllText(p, json);
            log.Info("saved personal settings to " + p);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { log.Warn("could not save settings: " + e.Message); }
    }
}
