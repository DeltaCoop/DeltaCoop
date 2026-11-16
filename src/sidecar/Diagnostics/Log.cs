namespace DeltaCoop.Sidecar.Diagnostics;

/// <summary>Tiny timestamped logger: console + optional file. Thread-safe enough for the PoC.</summary>
public sealed class Log
{
    private readonly string _tag;
    private readonly TextWriter? _file;
    private static readonly object Gate = new();

    public Log(string tag, string? filePath = null)
    {
        _tag = tag;
        if (filePath is not null)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(filePath))!);
            _file = new StreamWriter(filePath, append: true) { AutoFlush = true };
        }
    }

    public void Info(string msg) => Write("INFO", msg);
    public void Warn(string msg) => Write("WARN", msg);
    public void Err(string msg)  => Write("ERR ", msg);

    private void Write(string level, string msg)
    {
        string line = $"{DateTime.Now:HH:mm:ss.fff} [{level}] {_tag}: {msg}";
        lock (Gate) { Console.WriteLine(line); _file?.WriteLine(line); }
    }
}
