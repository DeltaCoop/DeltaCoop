namespace DeltaCoop.Sidecar.Steam;

/// <summary>Order of the lobby's friend list: playing this game, then online, then offline;
/// by name (case-insensitive) inside each group.</summary>
public static class FriendOrder
{
    public static List<(T id, string name, byte status)> Sort<T>(IEnumerable<(T id, string name, byte status)> friends)
        => friends.OrderByDescending(f => f.status)
                  .ThenBy(f => f.name ?? "", StringComparer.OrdinalIgnoreCase)
                  .ToList();
}
