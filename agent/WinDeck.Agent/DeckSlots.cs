namespace WinDeck.Agent;

/// <summary>Stable cell positions, including gaps. Old sequential profiles remain valid.</summary>
internal static class DeckSlots
{
    internal const int Capacity = 30;

    public static DeckShortcut[] Normalize(IReadOnlyList<DeckShortcut> shortcuts)
    {
        var occupied = new HashSet<int>();
        var result = new List<DeckShortcut>();
        var unplaced = new List<DeckShortcut>();
        foreach (var shortcut in shortcuts)
        {
            if (shortcut.Slot is >= 0 and < Capacity && occupied.Add(shortcut.Slot.Value))
                result.Add(shortcut);
            else unplaced.Add(shortcut);
        }
        foreach (var shortcut in unplaced)
        {
            var slot = Enumerable.Range(0, Capacity).FirstOrDefault(index => !occupied.Contains(index), -1);
            if (slot < 0) break;
            occupied.Add(slot);
            result.Add(shortcut with { Slot = slot });
        }
        return result.OrderBy(item => item.Slot).ToArray();
    }

    public static DeckShortcut? At(IReadOnlyList<DeckShortcut> shortcuts, int slot)
        => shortcuts.FirstOrDefault(item => item.Slot == slot);

    public static int Extent(IReadOnlyList<DeckShortcut> shortcuts)
        => shortcuts.Count == 0 ? 0 : shortcuts.Max(item => item.Slot ?? 0) + 1;

    public static int FirstEmpty(IReadOnlyList<DeckShortcut> shortcuts)
        => Enumerable.Range(0, Capacity).FirstOrDefault(slot => At(shortcuts, slot) is null, -1);

    public static bool Place(List<DeckShortcut> shortcuts, DeckShortcut shortcut, int slot)
    {
        if (slot is < 0 or >= Capacity || shortcuts.Count >= AgentConfig.MaxShortcuts ||
            shortcuts.Any(item => item.Id == shortcut.Id)) return false;
        var occupant = At(shortcuts, slot);
        if (occupant is not null)
        {
            // Never silently replace an app when adding from the library.
            var free = Enumerable.Range(slot + 1, Capacity - slot - 1)
                .Concat(Enumerable.Range(0, slot)).First(index => At(shortcuts, index) is null);
            shortcuts[shortcuts.IndexOf(occupant)] = occupant with { Slot = free };
        }
        shortcuts.Add(shortcut with { Slot = slot });
        shortcuts.Sort((left, right) => left.Slot!.Value.CompareTo(right.Slot!.Value));
        return true;
    }

    public static bool Move(List<DeckShortcut> shortcuts, string id, int destination)
    {
        var source = shortcuts.FirstOrDefault(item => item.Id == id);
        if (source is null || destination is < 0 or >= Capacity || source.Slot == destination) return false;
        var occupant = At(shortcuts, destination);
        if (occupant is not null)
            shortcuts[shortcuts.IndexOf(occupant)] = occupant with { Slot = source.Slot };
        shortcuts[shortcuts.IndexOf(source)] = source with { Slot = destination };
        shortcuts.Sort((left, right) => left.Slot!.Value.CompareTo(right.Slot!.Value));
        return true;
    }
}
