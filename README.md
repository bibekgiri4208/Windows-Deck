# Win Deck

A Windows "Stream Deck" style dashboard. The Flutter app runs on a phone or
tablet in landscape and controls a Windows PC through a small tray agent.

```
phone (Flutter)  ── WebSocket + UDP discovery over Wi-Fi ──  Windows tray agent (C#)
```

The phone UI is `lib/`; the Windows agent is `agent/WinDeck.Agent/`.

## Run the phone app

```bash
flutter pub get
flutter run
```

The app is landscape-only and keeps the screen awake while it is open.

## Run the Windows agent

Requires the .NET 10 SDK (or newer).

```bash
dotnet run --project agent/WinDeck.Agent
```

Or publish the agent:

```bash
dotnet publish agent/WinDeck.Agent -c Release -r win-x64 --self-contained false
# agent/WinDeck.Agent/bin/Release/net10.0-windows10.0.19041.0/win-x64/publish/WinDeck.Agent.exe
```

The agent lives in the notification area and shows a pairing window the first
time it starts (or when you pick **Show pairing code…** from the tray menu).

### Desktop workspace

- **Connection** walks you through Wi-Fi pairing, with a copyable code,
  paired-device list and connection troubleshooting. There is no manual address entry.
- **Deck editor** lets you search PC apps, web links or Windows tools and drag them onto the
  phone preview. Hold and drag a preview tile to move it to any cell; dropping
  onto another tile swaps them. Empty cells keep their positions on the phone
  and after restarting. Adding from the library to an occupied cell moves the
  old occupant to the next free cell instead of deleting it.
- **Windows tools** includes Terminal, Windows PowerShell, Command Prompt,
  Power Options, Control Panel, Task Manager, Windows Settings, File Explorer,
  Device Manager, Disk Management, Services, Event Viewer, Resource Monitor and
  System Information. These open the tool interfaces, not power actions or
  preconfigured shell commands. Terminal requires Windows Terminal and its app
  execution alias; other tools use their built-in Windows entry points.
- **Save & use profile** saves and activates your changes; they sync when your
  phone connects. **Discard changes** restores the saved version. The window
  warns before closing with unsaved edits.
- Keyboard: **Ctrl+F** searches, **Enter** adds the selected library shortcut,
  arrow keys select preview tiles, **Delete** removes a selected tile, and
  **Ctrl+S** saves. **Esc** closes the window; the agent stays in the tray.
- **Motion** uses eased pixel scrolling for pages and the shortcut library,
  short hover/selection transitions, and lightweight page crossfades. Shift+wheel
  scrolls horizontally. Windows' animation and high-contrast preferences are
  respected. The shared animation timer stops when idle or the window is hidden;
  large/expensive page snapshots skip the fade. These are UI-only effects; the
  mobile connection and command handling do not wait for animations.

Run the Windows UI smoke checks (isolated settings, no agent server) and capture
screenshots at several window sizes:

```powershell
dotnet run --project agent/WinDeck.Agent.UiChecks -- "$env:TEMP\opencode\win-deck-ui-checks"
```

### Pairing

1. Run the agent on the PC. Allow it through the Windows Firewall prompt.
2. On the phone, tap **Connect** at the right end of the top bar.
3. Tap **Find my PC** and select the PC found on your Wi-Fi network.
4. Enter the 6-digit code from the agent window and tap **Pair**.

The button turns green and reads **Connected** once the link is up. The top bar
has three profiles: **Productivity** (app shortcuts), **Multimedia** (previous,
play/pause, next and volume controls) and **System** (live CPU and GPU usage
with device names, available/total memory, uptime and a storage list). The
pairing token is stored on the phone, so later sessions reconnect with one tap.
Both devices must be on the same Wi-Fi/LAN. The
WebSocket is plain `ws://` on the local network; do not expose the port to the
internet.

### Multimedia

The large left card has previous/play-pause/next controls and a live frequency
spectrum, with 32 logarithmic bands ordered bass → mids → treble. The right card controls the default Windows playback
endpoint's master volume and mute. Cards stack on narrow screens. Volume updates
from the PC are reflected on the phone; dragging coalesces changes instead of
sending a command for every pointer event.

The player reads Windows' current media session: song title, artist, actual
playing/paused state, elapsed time and duration. The main button changes between
Play and Pause from PC feedback, including playback changes made on the PC.
Playback commands target the displayed player when it exposes Windows media
controls. Players that do not publish Windows media-session metadata cannot
provide track details; media-key fallback remains available.

Rebuild/restart the updated PC agent to enable the slider and spectrum.
Older agents retain media keys and stepped volume controls. The PC analyzes its
default playback endpoint with WASAPI loopback and a Hann-windowed 2048-sample FFT.
It never uses the microphone, saves audio files, or sends raw audio to the phone.
Only 32 quantized band levels are sent, at up to 20 frames/second, while Multimedia
is visible. Capture stops on leaving the section, hiding/backgrounding or
disconnecting. An unfocused but still visible desktop window continues updating.
Reduced motion uses a lower live-data rate with interpolation disabled, rather
than freezing the equalizer. Capture follows default-output-device changes.

FFT processing runs on a low-priority worker; spectrum frames are dropped instead
of queued when the connection is busy. On the phone only the visualizer listens to
these frames, not the entire dashboard. Normal telemetry remains at one second.
An unavailable/busy device or stale stream displays an idle visualizer, not fake beats.

### Chrome tab status

To keep a Chrome preset's dot green while its page is open, choose **Chrome tab
setup…** from the Windows agent tray menu. In Chrome, open `chrome://extensions`,
enable **Developer mode**, then choose **Load unpacked** and select the
`ChromeExtension` folder opened by the agent. Repeat for each Chrome profile you
want to track. If the agent uses a custom port, set it in the extension's options.

Built-in presets match any open tab on their site; custom links match the saved
page and query. Background tabs count. The extension sends only matching
shortcut IDs to the agent over the PC's loopback connection.

## What the agent exposes

| Action | Payload | Description |
|---|---|---|
| `system.ping` | – | Liveness check |
| `system.info` | – | One-shot telemetry snapshot |
| `action.media` | `{ "command": "playpause" \| "next" \| "prev" \| "stop" \| "mute" \| "volumeup" \| "volumedown" }` | Media / volume keys |
| `action.volume` | `{ "level": 65 }` and/or `{ "muted": true }` | Absolute master volume (0–100) / mute; returns current audio state |
| `action.hotkey` | `{ "keys": "ctrl+shift+s" }` | Any key combination |
| `action.text` | `{ "text": "hello" }` | Types unicode text |
| `action.launch` | `{ "path": "notepad", "args": "", "workingDirectory": "" }` | Launches an app or URL |
| `action.lock` | – | Locks the workstation |
| `action.sleep` | – | Suspends the PC |

The phone subscribes to `telemetry` (CPU name and usage, per-GPU name and usage,
memory, drives, battery, network, audio) at a 1-second interval. The optional
`audio` object contains `available`, `volume` (0–100), `muted`, and `peak` (0–1).
Agents advertising `"audioSpectrum"` in the hello frame's `features` also accept
`{ "type": "subscribe", "event": "audioSpectrum", "intervalMs": 50 }` after
authentication. Its event payload contains `available` and `bands`: a base64
string encoding exactly 32 unsigned bytes (0–255), ordered low to high frequency.
Unsubscribe with `{ "type": "unsubscribe", "event": "audioSpectrum" }`; this does
not affect the independent normal telemetry subscription.
The `mediaSession` feature enables a separate authenticated `mediaSession`
subscription (250–1000 ms). Its payload contains `available`, `hasSession`,
`title`, `artist`, `album`, `source`, `playbackStatus`, `positionMs`, and
`durationMs`. Commands may include the displayed `source` alongside `command`;
successful playback responses also include the refreshed `mediaSession`.
The agent reports the
dedicated GPU as the primary adapter when both integrated and dedicated GPUs are
present, and devices show that adapter's name and utilisation. Messages are
versioned with `protocol: 1` in the `hello` frame.

Protocol example:

```jsonc
// phone → agent
{ "id": "7", "type": "invoke", "action": "action.media", "payload": { "command": "playpause" } }

// agent → phone
{ "id": "7", "type": "result", "ok": true, "payload": { "sent": true } }
```

## Configuration

The agent stores its settings in `%APPDATA%\WinDeck\agent.json`:

- `port` — WebSocket port (default `47800`)
- `discoveryPort` — UDP discovery port (default `47801`)
- `displayName` — name shown on the phone
- `authToken`, `pairingPin`, `pairedDevices`

The phone's pairing token is stored in Android `SharedPreferences` through the
existing `win_deck/storage` platform channel (no plugin dependency).

## Project layout

| Path | Purpose |
|---|---|
| `lib/home/` | Landscape dashboard, profile bar, app grid, media/telemetry tiles, PC connection panel |
| `lib/pc/` | Discovery, WebSocket client, telemetry models, token storage |
| `agent/WinDeck.Agent/` | C# tray agent: Kestrel WebSocket server, Win32 actions, WMI-free telemetry |
| `android/` | Landscape lock, keep-screen-on, storage channel |
