using System.Diagnostics;
using System.Reflection;

namespace DeltaCoop.Sidecar.Tests;

/// <summary>Marks a public static void method as a unit test.</summary>
[AttributeUsage(AttributeTargets.Method)]
public sealed class TestAttribute : Attribute { }

public sealed class AssertFailed : Exception { public AssertFailed(string m) : base(m) { } }

public static class Assert
{
    public static void True(bool cond, string what) { if (!cond) throw new AssertFailed(what); }
    public static void False(bool cond, string what) { if (cond) throw new AssertFailed(what); }

    public static void Eq<T>(T got, T want, string what)
    {
        if (!EqualityComparer<T>.Default.Equals(got, want)) throw new AssertFailed($"{what}: got {Show(got)}, want {Show(want)}");
    }

    public static void Near(double got, double want, double tol, string what)
    {
        if (Math.Abs(got - want) > tol) throw new AssertFailed($"{what}: got {got}, want {want} ± {tol}");
    }

    public static void Seq<T>(IEnumerable<T> got, IEnumerable<T> want, string what)
    {
        var g = got.ToList(); var w = want.ToList();
        if (!g.SequenceEqual(w)) throw new AssertFailed($"{what}: got [{string.Join(",", g)}], want [{string.Join(",", w)}]");
    }

    public static void Throws<TEx>(Action a, string what) where TEx : Exception
    {
        try { a(); }
        catch (TEx) { return; }
        catch (Exception e) { throw new AssertFailed($"{what}: threw {e.GetType().Name} instead of {typeof(TEx).Name}"); }
        throw new AssertFailed($"{what}: did not throw {typeof(TEx).Name}");
    }

    private static string Show<T>(T v) => v is byte[] b ? Convert.ToHexString(b).ToLowerInvariant() : v?.ToString() ?? "null";
}

public static class Program
{
    /// <summary>Runs every [Test] (optionally only those whose name contains the filter).</summary>
    public static int Main(string[] args)
    {
        if (args.Length > 0 && args[0] == "--write-fixtures") return Contracts.WriteFixtures();
        string filter = args.Length > 0 ? args[0] : "";
        var tests = typeof(Program).Assembly.GetTypes()
            .SelectMany(t => t.GetMethods(BindingFlags.Public | BindingFlags.Static).Where(m => m.GetCustomAttribute<TestAttribute>() is not null))
            .Where(m => filter == "" || (m.DeclaringType!.Name + "." + m.Name).Contains(filter, StringComparison.OrdinalIgnoreCase))
            .OrderBy(m => m.DeclaringType!.Name).ThenBy(m => m.Name)
            .ToList();
        Console.WriteLine($"=== DeltaCoop sidecar unit tests ({tests.Count}) ===");
        int failed = 0;
        var sw = Stopwatch.StartNew();
        foreach (var m in tests)
        {
            string name = m.DeclaringType!.Name + "." + m.Name;
            try
            {
                m.Invoke(null, null);
                Console.WriteLine($"[PASS] {name}");
            }
            catch (TargetInvocationException e)
            {
                failed++;
                var inner = e.InnerException!;
                Console.WriteLine($"[FAIL] {name}");
                Console.WriteLine("       - " + (inner is AssertFailed ? inner.Message : inner.GetType().Name + ": " + inner.Message));
                if (inner is not AssertFailed) Console.WriteLine("         " + (inner.StackTrace ?? "").Split('\n').FirstOrDefault()?.Trim());
            }
        }
        Console.WriteLine(failed == 0 ? $"ALL {tests.Count} TESTS PASSED ({sw.ElapsedMilliseconds} ms)" : $"{failed} OF {tests.Count} TESTS FAILED");
        return failed == 0 ? 0 : 1;
    }
}
