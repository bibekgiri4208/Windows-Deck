using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text.Json;
using WinDeck.Agent.Native;

namespace WinDeck.Agent;

/// <summary>
/// Maps protocol actions onto Windows. Keep this as a plain registry so adding
/// a new control later is a single case plus a doc entry.
/// </summary>
internal static class ActionDispatcher
{
    public static object? Invoke(
        string? action,
        JsonElement? payload,
        TelemetryProvider telemetry,
        AgentConfig config)
    {
        switch (action)
        {
            case "system.ping":
                return new { pong = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() };

            case "system.info":
                return telemetry.Snapshot();

            case "action.launch":
                Launch(payload);
                return new { launched = true };

            case "action.shortcut":
                var id = RequireString(payload, "id");
                var shortcut = config.GetDeck().Active.Shortcuts?.FirstOrDefault(item => item.Id == id)
                    ?? throw new InvalidOperationException("This shortcut is no longer on the PC’s grid.");
                ShortcutCatalog.Launch(shortcut);
                return new { launched = true };

            case "action.profile":
                config.ActivateProfile(RequireString(payload, "id"));
                return new { selected = true };

            case "action.hotkey":
                InputActions.SendHotkey(RequireString(payload, "keys"));
                return new { sent = true };

            case "action.media":
                InputActions.SendMedia(RequireString(payload, "command"));
                return new { sent = true };

            case "action.volume":
                if (payload is not { ValueKind: JsonValueKind.Object } audio)
                    throw new ArgumentException("Supply a volume level or mute state.");
                double? level = null;
                bool? muted = null;
                if (audio.TryGetProperty("level", out var levelValue))
                {
                    if (levelValue.ValueKind != JsonValueKind.Number || !levelValue.TryGetDouble(out var number))
                        throw new ArgumentException("Volume level must be a number between 0 and 100.");
                    level = number;
                }
                if (audio.TryGetProperty("muted", out var muteValue))
                {
                    if (muteValue.ValueKind is not (JsonValueKind.True or JsonValueKind.False))
                        throw new ArgumentException("Mute state must be true or false.");
                    muted = muteValue.GetBoolean();
                }
                return WindowsAudio.Set(level, muted);

            case "action.text":
                InputActions.TypeText(RequireString(payload, "text"));
                return new { sent = true };

            case "action.lock":
                if (!NativeMethods.LockWorkStation())
                {
                    throw new Win32Exception(Marshal.GetLastWin32Error(), "Could not lock the workstation.");
                }

                return new { locked = true };

            case "action.sleep":
                if (!NativeMethods.SetSuspendState(false, false, false))
                {
                    throw new Win32Exception(Marshal.GetLastWin32Error(), "Could not suspend the PC.");
                }

                return new { sleeping = true };

            default:
                throw new InvalidOperationException($"Unknown action '{action}'.");
        }
    }

    private static void Launch(JsonElement? payload)
    {
        var path = RequireString(payload, "path");
        var arguments = OptionalString(payload, "args");
        var workingDirectory = OptionalString(payload, "workingDirectory");

        var startInfo = new ProcessStartInfo
        {
            FileName = path,
            UseShellExecute = true,
        };

        if (!string.IsNullOrWhiteSpace(arguments))
        {
            startInfo.Arguments = arguments;
        }

        if (!string.IsNullOrWhiteSpace(workingDirectory))
        {
            startInfo.WorkingDirectory = workingDirectory;
        }

        Process.Start(startInfo);
    }

    private static string RequireString(JsonElement? payload, string name)
    {
        if (payload is not { ValueKind: JsonValueKind.Object } obj
            || !obj.TryGetProperty(name, out var value)
            || value.ValueKind != JsonValueKind.String)
        {
            throw new ArgumentException($"Missing string payload field '{name}'.");
        }

        return value.GetString()!;
    }

    private static string? OptionalString(JsonElement? payload, string name)
    {
        if (payload is not { ValueKind: JsonValueKind.Object } obj
            || !obj.TryGetProperty(name, out var value)
            || value.ValueKind != JsonValueKind.String)
        {
            return null;
        }

        return value.GetString();
    }
}

/// <summary>
/// Synthesizes keyboard input with <c>SendInput</c>. Supports hotkeys such as
/// <c>ctrl+shift+s</c>, media/volume keys, and unicode text typing.
/// </summary>
internal static class InputActions
{
    private static readonly Dictionary<string, ushort> KeyMap = new(StringComparer.OrdinalIgnoreCase)
    {
        ["backspace"] = 0x08,
        ["tab"] = 0x09,
        ["enter"] = 0x0D,
        ["return"] = 0x0D,
        ["shift"] = 0x10,
        ["ctrl"] = 0x11,
        ["control"] = 0x11,
        ["alt"] = 0x12,
        ["pause"] = 0x13,
        ["capslock"] = 0x14,
        ["esc"] = 0x1B,
        ["escape"] = 0x1B,
        ["space"] = 0x20,
        ["pageup"] = 0x21,
        ["pagedown"] = 0x22,
        ["end"] = 0x23,
        ["home"] = 0x24,
        ["left"] = 0x25,
        ["up"] = 0x26,
        ["right"] = 0x27,
        ["down"] = 0x28,
        ["printscreen"] = 0x2C,
        ["insert"] = 0x2D,
        ["delete"] = 0x2E,
        ["del"] = 0x2E,
        ["win"] = 0x5B,
        ["lwin"] = 0x5B,
        ["rwin"] = 0x5C,
        ["apps"] = 0x5D,
        ["numlock"] = 0x90,
        ["scrolllock"] = 0x91,
        ["mute"] = 0xAD,
        ["volumeup"] = 0xAF,
        ["volumedown"] = 0xAE,
        ["playpause"] = 0xB3,
        ["next"] = 0xB0,
        ["nexttrack"] = 0xB0,
        ["prev"] = 0xB1,
        ["previoustrack"] = 0xB1,
        ["stop"] = 0xB2,
    };

    private static readonly HashSet<ushort> ExtendedKeys =
    [
        0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, // page/home/end/arrows
        0x2C, 0x2D, 0x2E,                               // printscreen/insert/delete
        0x5B, 0x5C, 0x5D,                               // win/apps
        0x90,                                           // numlock
        0xAD, 0xAE, 0xAF, 0xB0, 0xB1, 0xB2, 0xB3,       // volume/media
    ];

    static InputActions()
    {
        for (var i = 0; i < 26; i++)
        {
            KeyMap[((char)('a' + i)).ToString()] = (ushort)(0x41 + i);
        }

        for (var i = 0; i < 10; i++)
        {
            KeyMap[((char)('0' + i)).ToString()] = (ushort)(0x30 + i);
        }

        for (var i = 1; i <= 24; i++)
        {
            KeyMap[$"f{i}"] = (ushort)(0x70 + i - 1);
        }
    }

    public static void SendHotkey(string keys)
    {
        var parts = keys.Split(
            '+',
            StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

        if (parts.Length == 0)
        {
            throw new ArgumentException("No keys were provided.");
        }

        var key = Resolve(parts[^1]);
        var modifiers = parts[..^1].Select(Resolve).ToArray();

        var inputs = new List<NativeMethods.Input>(modifiers.Length * 2 + 2);
        foreach (var modifier in modifiers)
        {
            inputs.Add(KeyInput(modifier, down: true));
        }

        inputs.Add(KeyInput(key, down: true));
        inputs.Add(KeyInput(key, down: false));

        for (var i = modifiers.Length - 1; i >= 0; i--)
        {
            inputs.Add(KeyInput(modifiers[i], down: false));
        }

        Send(inputs);
    }

    public static void SendMedia(string command)
    {
        ushort virtualKey = command.Trim().ToLowerInvariant() switch
        {
            "playpause" or "play" or "pause" => 0xB3,
            "next" or "nexttrack" => 0xB0,
            "prev" or "previoustrack" => 0xB1,
            "stop" => 0xB2,
            "mute" => 0xAD,
            "volumeup" => 0xAF,
            "volumedown" => 0xAE,
            _ => throw new ArgumentException($"Unknown media command '{command}'."),
        };

        Send([KeyInput(virtualKey, down: true), KeyInput(virtualKey, down: false)]);
    }

    public static void TypeText(string text)
    {
        var inputs = new List<NativeMethods.Input>(text.Length * 2);
        foreach (var character in text)
        {
            inputs.Add(UnicodeInput(character, down: true));
            inputs.Add(UnicodeInput(character, down: false));
        }

        Send(inputs);
    }

    private static ushort Resolve(string name)
    {
        var normalized = name.Trim().ToLowerInvariant().Replace(" ", string.Empty);

        if (KeyMap.TryGetValue(normalized, out var virtualKey))
        {
            return virtualKey;
        }

        if (normalized.Length == 1)
        {
            var character = char.ToUpperInvariant(normalized[0]);
            if (character is >= 'A' and <= 'Z' or >= '0' and <= '9')
            {
                return character;
            }
        }

        throw new ArgumentException($"Unknown key '{name}'.");
    }

    private static NativeMethods.Input KeyInput(ushort virtualKey, bool down)
    {
        var flags = 0u;
        if (ExtendedKeys.Contains(virtualKey))
        {
            flags |= NativeMethods.KeyEventExtended;
        }

        if (!down)
        {
            flags |= NativeMethods.KeyEventKeyUp;
        }

        return new NativeMethods.Input
        {
            Type = NativeMethods.InputKeyboard,
            Data = new NativeMethods.InputUnion
            {
                Keyboard = new NativeMethods.KeyboardInput
                {
                    VirtualKey = virtualKey,
                    Flags = flags,
                },
            },
        };
    }

    private static NativeMethods.Input UnicodeInput(char character, bool down)
    {
        var flags = NativeMethods.KeyEventUnicode;
        if (!down)
        {
            flags |= NativeMethods.KeyEventKeyUp;
        }

        return new NativeMethods.Input
        {
            Type = NativeMethods.InputKeyboard,
            Data = new NativeMethods.InputUnion
            {
                Keyboard = new NativeMethods.KeyboardInput
                {
                    ScanCode = character,
                    Flags = flags,
                },
            },
        };
    }

    private static void Send(IReadOnlyList<NativeMethods.Input> inputs)
    {
        if (inputs.Count == 0)
        {
            return;
        }

        var array = inputs.ToArray();
        var sent = NativeMethods.SendInput(
            (uint)array.Length,
            array,
            Marshal.SizeOf<NativeMethods.Input>());

        if (sent != array.Length)
        {
            throw new Win32Exception(Marshal.GetLastWin32Error(), "Windows rejected the synthetic input.");
        }
    }
}
