import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'pc_store.dart';

/// Connection lifecycle for the WinDeck Windows agent.
enum PcConnectionState { idle, discovering, connecting, pairing, connected }

/// A PC found by Wi-Fi discovery, or restored after code pairing.
class PcDevice {
  const PcDevice({
    required this.name,
    required this.host,
    required this.port,
    this.paired = false,
  });

  final String name;
  final String host;
  final int port;
  final bool paired;

  String get address => '$host:$port';

  @override
  bool operator ==(Object other) =>
      other is PcDevice && other.host == host && other.port == port;

  @override
  int get hashCode => Object.hash(host, port);
}

/// One physical drive reported by the agent.
class PcDrive {
  const PcDrive({
    required this.name,
    required this.label,
    required this.type,
    required this.totalBytes,
    required this.freeBytes,
  });

  final String name;
  final String label;
  final String type;
  final int totalBytes;
  final int freeBytes;

  int get usedBytes => (totalBytes - freeBytes).clamp(0, totalBytes);

  double get usedFraction => totalBytes <= 0 ? 0 : usedBytes / totalBytes;

  /// Friendly drive name: the volume label when one is set, otherwise the same
  /// placeholder Explorer uses for that drive type.
  String get displayLabel {
    final trimmed = label.trim();
    if (trimmed.isNotEmpty) return trimmed;

    return switch (type.toLowerCase()) {
      'fixed' => 'Local Disk',
      'removable' => 'Removable Disk',
      'network' => 'Network Drive',
      _ => 'Drive',
    };
  }

  factory PcDrive.fromJson(Map<String, dynamic> json) {
    return PcDrive(
      name: json['name']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      type: json['type']?.toString() ?? '',
      totalBytes: _asInt(json['totalBytes']),
      freeBytes: _asInt(json['freeBytes']),
    );
  }
}

/// One GPU reported by the agent.
class PcGpu {
  const PcGpu({
    required this.name,
    required this.kind,
    required this.usagePercent,
    required this.dedicatedVideoMemory,
  });

  final String name;
  final String kind;
  final double usagePercent;
  final int dedicatedVideoMemory;

  bool get isDedicated => kind.toLowerCase() == 'dedicated';

  factory PcGpu.fromJson(Map<String, dynamic> json) {
    return PcGpu(
      name: json['name']?.toString() ?? 'GPU',
      kind: json['kind']?.toString() ?? 'integrated',
      usagePercent: _asDouble(json['usagePercent']).clamp(0, 100),
      dedicatedVideoMemory: _asInt(json['dedicatedVideoMemory']),
    );
  }
}

typedef PcAppGrid = ({int rows, int columns, String revision});
typedef PcShortcut = ({String id, String name, String icon, int slot});
typedef PcGridProfile = ({String id, String name});

List<PcGridProfile> _parsePcProfiles(Object? value) {
  if (value is! List) return const [];
  return List.unmodifiable([
    for (final entry in value)
      if (entry case {'id': final String id, 'name': final String name}
          when id.isNotEmpty && name.trim().isNotEmpty)
        (id: id, name: name),
  ]);
}

List<PcShortcut>? parsePcShortcuts(Object? value) {
  if (value is! List || value.length > 15) return null;
  final shortcuts = <PcShortcut>[];
  final ids = <String>{};
  final slots = <int>{};
  for (final item in value) {
    if (item is! Map) return null;
    final id = item['id'];
    final name = item['name'];
    final icon = item['icon'];
    final slot = item['slot'] ?? shortcuts.length;
    if (id is! String ||
        id.isEmpty ||
        !ids.add(id) ||
        name is! String ||
        name.trim().isEmpty ||
        icon is! String ||
        slot is! int ||
        slot < 0 ||
        slot >= 30 ||
        !slots.add(slot)) {
      return null;
    }
    shortcuts.add((id: id, name: name, icon: icon, slot: slot));
  }
  return List.unmodifiable(shortcuts);
}

const _shortcutIconSize = 256;
const _shortcutIconCacheLimit = 60; // Four presets of up to fifteen shortcuts.

Uint8List? parsePcShortcutIcon(Object? value) {
  // Enough for a full 256×256 RGBA PNG, even if it barely compresses.
  if (value is! String || value.length > 384 * 1024) return null;
  try {
    final png = base64Decode(value);
    const signature = [137, 80, 78, 71, 13, 10, 26, 10];
    if (png.length < 24 ||
        !listEquals(png.sublist(0, signature.length), signature)) {
      return null;
    }
    final header = ByteData.sublistView(png);
    if (header.getUint32(12) != 0x49484452) return null; // PNG IHDR.
    final width = header.getUint32(16);
    final height = header.getUint32(20);
    return width > 0 &&
            width <= _shortcutIconSize &&
            height > 0 &&
            height <= _shortcutIconSize
        ? png
        : null;
  } on FormatException {
    return null;
  }
}

/// Windows output endpoint state; older agents omit it.
class PcAudio {
  const PcAudio({
    required this.available,
    required this.volume,
    required this.muted,
    required this.peak,
  });

  final bool available;
  final double volume; // Windows master volume, 0–100.
  final bool muted;
  final double peak; // Sampled output level, 0–1; never raw audio.

  factory PcAudio.fromJson(Map<String, dynamic> json) {
    final volume = _asDouble(json['volume']);
    final peak = _asDouble(json['peak']);
    return PcAudio(
      available: json['available'] == true && volume.isFinite,
      volume: volume.isFinite ? volume.clamp(0, 100) : 0,
      muted: json['muted'] == true,
      peak: peak.isFinite ? peak.clamp(0, 1) : 0,
    );
  }
}

/// 32 quantized FFT bands, ordered from bass to treble. Never audio samples.
class PcSpectrum {
  const PcSpectrum({required this.available, required this.bands});
  const PcSpectrum.unavailable() : available = false, bands = const [];

  final bool available;
  final List<double> bands;

  static PcSpectrum? parse(Object? payload) {
    if (payload is! Map || payload['available'] is! bool) return null;
    if (payload['available'] == false) return const PcSpectrum.unavailable();
    final encoded = payload['bands'];
    if (encoded is! String || encoded.length != 44) return null;
    try {
      final bytes = base64Decode(encoded);
      if (bytes.length != 32) return null;
      return PcSpectrum(
        available: true,
        bands: List.unmodifiable(bytes.map((value) => value / 255)),
      );
    } on FormatException {
      return null;
    }
  }
}

/// Windows media-session metadata and playback state, independent of audio level.
class PcMediaSession {
  const PcMediaSession({
    required this.available,
    required this.hasSession,
    required this.title,
    required this.artist,
    required this.album,
    required this.source,
    required this.playbackStatus,
    required this.positionMs,
    required this.durationMs,
  });
  const PcMediaSession.unavailable()
    : available = false,
      hasSession = false,
      title = '',
      artist = '',
      album = '',
      source = '',
      playbackStatus = 'unknown',
      positionMs = 0,
      durationMs = 0;

  final bool available;
  final bool hasSession;
  final String title;
  final String artist;
  final String album;
  final String source;
  final String playbackStatus;
  final int positionMs;
  final int durationMs;
  bool get playing => hasSession && playbackStatus == 'playing';
  bool get knownPlayback =>
      hasSession &&
      const [
        'playing',
        'paused',
        'stopped',
        'closed',
        'opened',
      ].contains(playbackStatus);

  static PcMediaSession? parse(Object? payload) {
    if (payload is! Map || payload['available'] is! bool) return null;
    String text(String name) {
      final value = payload[name] is String
          ? (payload[name] as String).trim()
          : '';
      return value.substring(0, value.length.clamp(0, 256));
    }

    int milliseconds(String name) {
      final value = payload[name];
      return value is num && value.isFinite
          ? value.toInt().clamp(0, 604800000)
          : 0;
    }

    final duration = milliseconds('durationMs');
    return PcMediaSession(
      available: payload['available'] == true,
      hasSession: payload['available'] == true && payload['hasSession'] == true,
      title: text('title'),
      artist: text('artist'),
      album: text('album'),
      source: text('source'),
      playbackStatus: text('playbackStatus').toLowerCase(),
      positionMs: milliseconds('positionMs').clamp(0, duration),
      durationMs: duration,
    );
  }

  bool sameAs(PcMediaSession other) =>
      available == other.available &&
      hasSession == other.hasSession &&
      title == other.title &&
      artist == other.artist &&
      album == other.album &&
      source == other.source &&
      playbackStatus == other.playbackStatus &&
      positionMs == other.positionMs &&
      durationMs == other.durationMs;
}

/// Snapshot pushed by the agent on the `telemetry` event.
class PcTelemetry {
  const PcTelemetry({
    required this.machine,
    required this.os,
    required this.cpuName,
    required this.cpuPercent,
    required this.memoryPercent,
    required this.memoryUsedBytes,
    required this.memoryTotalBytes,
    required this.uptimeSeconds,
    required this.drives,
    required this.gpus,
    required this.batteryPresent,
    required this.batteryPercent,
    required this.charging,
    required this.receivedAt,
    this.appGrid,
    this.shortcuts,
    this.shortcutIconIds,
    this.openShortcutIds,
    this.profiles = const [],
    this.activeProfileId,
    this.audio,
  });

  final String machine;
  final String os;
  final String cpuName;
  final double cpuPercent;
  final double memoryPercent;
  final int memoryUsedBytes;
  final int memoryTotalBytes;
  final int uptimeSeconds;
  final List<PcDrive> drives;
  final List<PcGpu> gpus;
  final bool batteryPresent;
  final int? batteryPercent;
  final bool charging;
  final DateTime receivedAt;
  final PcAppGrid? appGrid;
  final List<PcShortcut>? shortcuts;
  final Set<String>? shortcutIconIds;
  final Set<String>? openShortcutIds;
  final List<PcGridProfile> profiles;
  final String? activeProfileId;
  final PcAudio? audio;

  int get memoryAvailableBytes =>
      (memoryTotalBytes - memoryUsedBytes).clamp(0, memoryTotalBytes);

  /// The GPU shown on the System dashboard: prefer a dedicated card, and fall
  /// back to the integrated adapter when the machine only has one.
  PcGpu? get primaryGpu {
    if (gpus.isEmpty) return null;
    for (final gpu in gpus) {
      if (gpu.isDedicated) return gpu;
    }
    return gpus.first;
  }

  factory PcTelemetry.fromJson(Map<String, dynamic> json) {
    final memory = _asMap(json['memory']);
    final battery = _asMap(json['battery']);
    final drives = (json['drives'] as List? ?? const [])
        .whereType<Map>()
        .map((drive) => PcDrive.fromJson(drive.cast<String, dynamic>()))
        .toList(growable: false);
    final gpus = (json['gpus'] as List? ?? const [])
        .whereType<Map>()
        .map((gpu) => PcGpu.fromJson(gpu.cast<String, dynamic>()))
        .toList(growable: false);

    final batteryPercent = _asNullableInt(battery['percent']);
    final grid = _asMap(json['appGrid']);
    final rows = grid['rows'];
    final columns = grid['columns'];
    final revision = grid['revision'];
    final iconIds = json['shortcutIconIds'];
    final openIds = json['openShortcutIds'];

    return PcTelemetry(
      machine: json['machine']?.toString() ?? 'Windows PC',
      os: json['os']?.toString() ?? '',
      cpuName: json['cpuName']?.toString() ?? '',
      cpuPercent: _asDouble(json['cpuPercent']).clamp(0, 100),
      memoryPercent: _asDouble(memory['usedPercent']).clamp(0, 100),
      memoryUsedBytes: _asInt(memory['usedBytes']),
      memoryTotalBytes: _asInt(memory['totalBytes']),
      uptimeSeconds: _asInt(json['uptimeSeconds']),
      drives: drives,
      gpus: gpus,
      batteryPresent: battery['present'] == true,
      batteryPercent: batteryPercent,
      charging: battery['charging'] == true,
      receivedAt: DateTime.now(),
      appGrid:
          rows is int &&
              columns is int &&
              revision is String &&
              revision.isNotEmpty &&
              !revision.contains('|')
          ? (rows: rows, columns: columns, revision: revision)
          : null,
      shortcuts: parsePcShortcuts(json['shortcuts']),
      shortcutIconIds: iconIds is List
          ? iconIds.whereType<String>().take(_shortcutIconCacheLimit).toSet()
          : null,
      openShortcutIds: openIds is List
          ? openIds.whereType<String>().toSet()
          : null,
      profiles: _parsePcProfiles(json['profiles']),
      activeProfileId: json['activeProfileId']?.toString(),
      audio: json['audio'] is Map
          ? PcAudio.fromJson(_asMap(json['audio']))
          : null,
    );
  }
}

/// WebSocket client for the WinDeck Agent, plus UDP discovery.
///
/// The service is lazy: constructing it performs no network or storage work.
/// Call [discover], [restoreSaved] or [connect] to make it active.
class PcService extends ChangeNotifier {
  PcService({Duration? discoveryWindow})
    : _discoveryWindow = discoveryWindow ?? const Duration(milliseconds: 2000);

  static const int discoveryPort = 47801;
  static const int defaultPort = 47800;
  static const int _historyLength = 45;
  static const String _keyHost = 'pc.host';
  static const String _keyPort = 'pc.port';
  static const String _keyName = 'pc.name';
  static const String _keyToken = 'pc.token';

  final Duration _discoveryWindow;
  final List<PcDevice> _devices = [];
  final Map<String, Completer<Map<String, dynamic>?>> _pending = {};
  final List<double> _cpuHistory = <double>[];
  final List<double> _memoryHistory = <double>[];
  final List<double> _gpuHistory = <double>[];
  PcAudio? _audio;
  final _spectrum = ValueNotifier<PcSpectrum?>(null);
  bool _spectrumSupported = false;
  bool _spectrumWanted = false;
  bool _spectrumSubscribed = false;
  int _spectrumInterval = 50;
  Timer? _spectrumStaleTimer;
  final _nowPlaying = ValueNotifier<PcMediaSession?>(null);
  bool _mediaSupported = false;
  bool _mediaWanted = false;
  bool _mediaSubscribed = false;
  Timer? _mediaStaleTimer;

  PcConnectionState _state = PcConnectionState.idle;
  PcDevice? _device;
  PcDevice? _savedDevice;
  PcTelemetry? _telemetry;
  final _shortcutIcons = <String, Uint8List>{};
  String? _error;
  String? _token;

  WebSocket? _socket;
  StreamSubscription<dynamic>? _socketSubscription;
  Completer<bool>? _helloCompleter;
  Completer<Map<String, dynamic>?>? _authCompleter;
  Completer<Map<String, dynamic>?>? _pairCompleter;
  int _nextRequestId = 0;
  bool _disposed = false;

  PcConnectionState get state => _state;
  List<PcDevice> get devices => List.unmodifiable(_devices);
  PcDevice? get device => _device;
  PcDevice? get savedDevice => _savedDevice;
  PcTelemetry? get telemetry => _telemetry;
  Uint8List? shortcutIcon(String id) => _shortcutIcons[id];
  List<double> get cpuHistory => List.unmodifiable(_cpuHistory);
  List<double> get memoryHistory => List.unmodifiable(_memoryHistory);
  List<double> get gpuHistory => List.unmodifiable(_gpuHistory);
  PcAudio? get audio => _audio;
  ValueListenable<PcSpectrum?> get spectrum => _spectrum;
  bool get supportsAudioSpectrum => _spectrumSupported;
  ValueListenable<PcMediaSession?> get nowPlaying => _nowPlaying;
  bool get supportsMediaSession => _mediaSupported;
  String? get error => _error;
  bool get isConnected => _state == PcConnectionState.connected;
  bool get isDiscovering => _state == PcConnectionState.discovering;

  /// Feeds a telemetry snapshot as if the agent had just sent it. Used by
  /// widget tests to render the connected System dashboard without a PC.
  @visibleForTesting
  void debugApplyTelemetry(PcTelemetry telemetry) {
    _state = PcConnectionState.connected;
    _device ??= const PcDevice(
      name: 'Test PC',
      host: '127.0.0.1',
      port: defaultPort,
    );
    _applyTelemetry(telemetry);
    _notify();
  }

  @visibleForTesting
  void debugApplySpectrum(PcSpectrum frame) => _publishSpectrum(frame);
  @visibleForTesting
  void debugApplyMediaSession(PcMediaSession state) =>
      _publishMediaSession(state);

  void watchNowPlaying(bool enabled) {
    if (_disposed || _mediaWanted == enabled) return;
    _mediaWanted = enabled;
    _updateMediaSubscription();
  }

  void _updateMediaSubscription() {
    final wanted = _mediaWanted && isConnected && supportsMediaSession;
    if (wanted == _mediaSubscribed) return;
    _mediaSubscribed = wanted;
    _send({
      'id': 'mediaSession',
      'type': wanted ? 'subscribe' : 'unsubscribe',
      'event': 'mediaSession',
      if (wanted) 'intervalMs': 250,
    });
    if (!wanted) {
      _mediaStaleTimer?.cancel();
      _nowPlaying.value = null;
    }
  }

  void _publishMediaSession(PcMediaSession state) {
    if (_nowPlaying.value?.sameAs(state) != true) _nowPlaying.value = state;
  }

  /// Only the foreground Multimedia view asks for the higher-rate FFT stream.
  void watchSpectrum(bool enabled, {int intervalMs = 50}) {
    final interval = intervalMs.clamp(50, 250);
    if (_disposed ||
        (_spectrumWanted == enabled && _spectrumInterval == interval)) {
      return;
    }
    final intervalChanged = _spectrumInterval != interval;
    _spectrumInterval = interval;
    _spectrumWanted = enabled;
    _updateSpectrumSubscription(force: intervalChanged);
  }

  void _updateSpectrumSubscription({bool force = false}) {
    final wanted = _spectrumWanted && isConnected && supportsAudioSpectrum;
    if (wanted == _spectrumSubscribed && !force) return;
    if (!wanted && !_spectrumSubscribed) return;
    _spectrumSubscribed = wanted;
    if (wanted) {
      _send({
        'id': 'spectrum',
        'type': 'subscribe',
        'event': 'audioSpectrum',
        'intervalMs': _spectrumInterval,
      });
    } else {
      _send({
        'id': 'spectrum',
        'type': 'unsubscribe',
        'event': 'audioSpectrum',
      });
      _spectrumStaleTimer?.cancel();
      _spectrum.value = null;
    }
  }

  void _publishSpectrum(PcSpectrum frame) {
    final previous = _spectrum.value;
    if (previous?.available != frame.available ||
        !listEquals(previous?.bands, frame.bands)) {
      _spectrum.value = frame;
    }
  }

  void _resetSpectrumConnection() {
    _spectrumStaleTimer?.cancel();
    _spectrumSupported = _spectrumSubscribed = false;
    _spectrum.value = null;
    _mediaStaleTimer?.cancel();
    _mediaSupported = _mediaSubscribed = false;
    _nowPlaying.value = null;
  }

  /// Reads the last successful pairing from local storage.
  Future<void> restoreSaved() async {
    final host = await PcStore.read(_keyHost);
    final token = await PcStore.read(_keyToken);
    if (host == null || host.isEmpty || token == null || token.isEmpty) {
      return;
    }

    final port =
        int.tryParse(await PcStore.read(_keyPort) ?? '') ?? defaultPort;
    final name = await PcStore.read(_keyName);

    _savedDevice = PcDevice(
      name: name == null || name.isEmpty ? host : name,
      host: host,
      port: port,
      paired: true,
    );
    _token = token;
    _error = null;
    _notify();
  }

  Future<bool> reconnectSaved() async {
    final saved = _savedDevice;
    if (saved == null) return false;
    return connect(saved);
  }

  Future<void> forgetSaved() async {
    _savedDevice = null;
    _token = null;
    _notify();
    await Future.wait([
      PcStore.remove(_keyHost),
      PcStore.remove(_keyPort),
      PcStore.remove(_keyName),
      PcStore.remove(_keyToken),
    ]);
  }

  /// Broadcasts a UDP probe and collects PC responses.
  Future<List<PcDevice>> discover() async {
    if (_disposed || _state == PcConnectionState.discovering) {
      return devices;
    }

    _devices.clear();
    _error = null;
    _setState(PcConnectionState.discovering);

    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      final localSocket = socket;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = localSocket.receive();
        if (datagram != null) {
          _handleDiscoveryResponse(datagram);
        }
      });

      final probe = utf8.encode('WINDECK_DISCOVER');
      final targets = await _broadcastTargets();
      final deadline = DateTime.now().add(_discoveryWindow);
      while (DateTime.now().isBefore(deadline) && !_disposed) {
        for (final target in targets) {
          try {
            localSocket.send(probe, target, discoveryPort);
          } on SocketException {
            // Some networks reject broadcasts; keep waiting for replies.
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    } catch (error) {
      _error = 'Could not search the network: ${_describe(error)}';
    } finally {
      socket?.close();
      if (_state == PcConnectionState.discovering) {
        _setState(PcConnectionState.idle);
      }
    }

    return devices;
  }

  /// Opens the WebSocket and authenticates with a stored token when possible.
  /// Returns true when fully connected; false means [state] is [pairing] (a
  /// PIN is needed) or the connection failed (see [error]).
  Future<bool> connect(PcDevice target) async {
    if (_disposed) return false;

    await _teardownSocket();
    _device = target;
    _error = null;
    _clearTelemetry();
    _setState(PcConnectionState.connecting);

    try {
      final socket = await WebSocket.connect(
        'ws://${target.host}:${target.port}/ws',
      ).timeout(const Duration(seconds: 6));

      _socket = socket;
      _socketSubscription = socket.listen(
        _handleMessage,
        onDone: _handleSocketClosed,
        onError: (Object _, StackTrace _) => _handleSocketClosed(),
      );

      final helloReceived = await _waitForHello();
      if (!helloReceived) {
        throw TimeoutException('The PC did not send a greeting.');
      }

      final token = await _tokenFor(target);
      if (token != null && token.isNotEmpty) {
        final authenticated = await _authenticate(token);
        if (authenticated) {
          _token = token;
          _clearTelemetry();
          _setState(PcConnectionState.connected);
          _subscribeTelemetry();
          return true;
        }
      }

      // Paired already or first run: ask the agent for a PIN handshake.
      _setState(PcConnectionState.pairing);
      return false;
    } catch (error) {
      _error = _describe(error);
      await _teardownSocket();
      _setState(PcConnectionState.idle);
      return false;
    }
  }

  /// Exchanges the 6-digit tray PIN for a long-lived token.
  Future<bool> pair(String pin) async {
    final target = _device;
    final socket = _socket;
    if (target == null || socket == null || pin.trim().isEmpty) {
      return false;
    }

    _error = null;
    _setState(PcConnectionState.pairing);

    final completer = Completer<Map<String, dynamic>?>();
    _pairCompleter = completer;
    _send({'type': 'pair', 'pin': pin.trim(), 'device': _clientName});

    Map<String, dynamic>? response;
    try {
      response = await completer.future.timeout(const Duration(seconds: 8));
    } on TimeoutException {
      _error = 'The PC did not answer the pairing request.';
      _notify();
      return false;
    } finally {
      _pairCompleter = null;
    }

    if (response == null) return false;

    if (response['ok'] == true) {
      final token = response['token']?.toString();
      if (token != null && token.isNotEmpty) {
        _token = token;
        await _saveConnection(target, token);
      }
      _setState(PcConnectionState.connected);
      _subscribeTelemetry();
      return true;
    }

    _error = response['error']?.toString() ?? 'Pairing failed.';
    _notify();
    return false;
  }

  /// Sends a raw action and waits for the agent's result.
  Future<Map<String, dynamic>?> invoke(
    String action, {
    Map<String, dynamic>? payload,
  }) async {
    if (_socket == null) return null;

    final id = (++_nextRequestId).toString();
    final completer = Completer<Map<String, dynamic>?>();
    _pending[id] = completer;

    _send({'id': id, 'type': 'invoke', 'action': action, 'payload': ?payload});

    try {
      return await completer.future.timeout(const Duration(seconds: 8));
    } on TimeoutException {
      _error = 'The PC did not confirm "$action".';
      _notify();
      return null;
    } finally {
      _pending.remove(id);
    }
  }

  Future<bool> sendAction(
    String action, {
    Map<String, dynamic>? payload,
  }) async {
    final response = await invoke(action, payload: payload);
    if (response == null) return false;
    if (response['ok'] == true) return true;

    _error = response['error']?.toString() ?? 'The action failed on the PC.';
    _notify();
    return false;
  }

  Future<bool> media(String command) async {
    final state = _nowPlaying.value;
    final response = await invoke(
      'action.media',
      payload: {
        'command': command,
        if (state?.hasSession == true && state!.source.isNotEmpty)
          'source': state.source,
      },
    );
    if (response == null) return false;
    if (response['ok'] != true) {
      _error =
          response['error']?.toString() ?? 'Could not control PC playback.';
      _notify();
      return false;
    }
    if (response['payload'] case final Map result) {
      final state = PcMediaSession.parse(result['mediaSession']);
      if (state != null) _publishMediaSession(state);
    }
    return true;
  }

  Future<bool> setVolume(double level) {
    if (!level.isFinite) return Future.value(false);
    return _setAudio({'level': level.clamp(0, 100)});
  }

  Future<bool> setMuted(bool muted) => _setAudio({'muted': muted});

  Future<bool> _setAudio(Map<String, dynamic> payload) async {
    final response = await invoke('action.volume', payload: payload);
    if (response == null) return false;
    if (response['ok'] != true) {
      _error = response['error']?.toString() ?? 'Could not adjust PC volume.';
      _notify();
      return false;
    }
    if (response['payload'] case final Map result) {
      _audio = PcAudio.fromJson(result.cast<String, dynamic>());
    }
    _error = null;
    _notify();
    return true;
  }

  Future<bool> hotkey(String keys) =>
      sendAction('action.hotkey', payload: {'keys': keys});

  Future<bool> launch(String path) =>
      sendAction('action.launch', payload: {'path': path});

  Future<bool> launchShortcut(String id) =>
      sendAction('action.shortcut', payload: {'id': id});

  Future<bool> selectGridProfile(String id) =>
      sendAction('action.profile', payload: {'id': id});

  Future<bool> lockPc() => sendAction('action.lock');

  Future<bool> sleepPc() => sendAction('action.sleep');

  Future<void> disconnect() async {
    await _teardownSocket();
    _clearTelemetry();
    _error = null;
    _setState(PcConnectionState.idle);
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    _notify();
  }

  // --- Discovery -----------------------------------------------------------

  /// Global broadcast plus the /24 subnet broadcast of every IPv4 interface,
  /// since some access points filter 255.255.255.255.
  Future<List<InternetAddress>> _broadcastTargets() async {
    final targets = <InternetAddress>{InternetAddress('255.255.255.255')};

    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );

      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          final bytes = address.rawAddress;
          if (bytes.length == 4) {
            targets.add(
              InternetAddress('${bytes[0]}.${bytes[1]}.${bytes[2]}.255'),
            );
          }
        }
      }
    } catch (_) {
      // Keep the global broadcast only.
    }

    return targets.toList(growable: false);
  }

  void _handleDiscoveryResponse(Datagram datagram) {
    try {
      final decoded = jsonDecode(utf8.decode(datagram.data));
      if (decoded is! Map) return;
      final json = decoded.cast<String, dynamic>();
      if (json['service'] != 'windeck') return;

      final target = PcDevice(
        name: json['name']?.toString() ?? datagram.address.address,
        host: datagram.address.address,
        port: _asInt(json['port'], fallback: defaultPort),
        paired: json['paired'] == true,
      );

      if (_devices.contains(target)) return;
      _devices.add(target);
      _notify();
    } on FormatException {
      // Not one of our probes.
    }
  }

  // --- Socket plumbing -----------------------------------------------------

  Future<bool> _waitForHello() async {
    _helloCompleter ??= Completer<bool>();

    try {
      return await _helloCompleter!.future.timeout(const Duration(seconds: 5));
    } on TimeoutException {
      return false;
    } finally {
      _helloCompleter = null;
    }
  }

  Future<bool> _authenticate(String token) async {
    final completer = Completer<Map<String, dynamic>?>();
    _authCompleter = completer;
    _send({'type': 'auth', 'token': token});

    Map<String, dynamic>? response;
    try {
      response = await completer.future.timeout(const Duration(seconds: 6));
    } on TimeoutException {
      return false;
    } finally {
      _authCompleter = null;
    }

    return response?['ok'] == true;
  }

  void _handleMessage(dynamic data) {
    // A malformed frame must never bubble up as an uncaught stream error.
    try {
      _handleMessageSafely(data);
    } catch (_) {
      // Ignore frames we cannot parse.
    }
  }

  void _handleMessageSafely(dynamic data) {
    if (data is! String || _disposed) return;

    Map<String, dynamic> message;
    try {
      final decoded = jsonDecode(data);
      if (decoded is! Map) return;
      message = decoded.cast<String, dynamic>();
    } on FormatException {
      return;
    }

    switch (message['type']) {
      case 'hello':
        _spectrumSupported =
            message['features'] is List &&
            (message['features'] as List).contains('audioSpectrum');
        _mediaSupported =
            message['features'] is List &&
            (message['features'] as List).contains('mediaSession');
        final completer = _helloCompleter;
        if (completer != null && !completer.isCompleted) {
          completer.complete(true);
        }
      case 'authResult':
        final auth = _authCompleter;
        if (auth != null && !auth.isCompleted) {
          auth.complete(message);
          break;
        }

        final pairing = _pairCompleter;
        if (pairing != null && !pairing.isCompleted) {
          pairing.complete(message);
        }
      case 'result':
        final id = message['id']?.toString();
        if (id != null) {
          _pending.remove(id)?.complete(message);
        }
      case 'event':
        final payload = message['payload'];
        if (message['event'] == 'mediaSession') {
          if (isConnected && _mediaWanted && _mediaSubscribed) {
            final state = PcMediaSession.parse(payload);
            if (state != null) {
              _publishMediaSession(state);
              _mediaStaleTimer?.cancel();
              _mediaStaleTimer = Timer(const Duration(seconds: 3), () {
                if (!_disposed && _mediaSubscribed) {
                  _publishMediaSession(const PcMediaSession.unavailable());
                }
              });
            }
          }
        } else if (message['event'] == 'audioSpectrum') {
          if (isConnected && _spectrumWanted && _spectrumSubscribed) {
            final frame = PcSpectrum.parse(payload);
            if (frame != null) {
              _publishSpectrum(frame);
              _spectrumStaleTimer?.cancel();
              _spectrumStaleTimer = Timer(
                Duration(
                  milliseconds: (_spectrumInterval * 4).clamp(750, 2000),
                ),
                () {
                  if (!_disposed && _spectrumSubscribed) {
                    _publishSpectrum(const PcSpectrum.unavailable());
                  }
                },
              );
            }
          }
        } else if (message['event'] == 'telemetry') {
          if (payload is Map) {
            _applyTelemetry(
              PcTelemetry.fromJson(payload.cast<String, dynamic>()),
            );
            _notify();
          }
        } else if (message['event'] == 'shortcutIcons' &&
            isConnected &&
            payload is Map) {
          _cacheShortcutIcons(payload);
        }
      case 'error':
        if (message['id'] == 'mediaSession') {
          _mediaSubscribed = false;
          _mediaStaleTimer?.cancel();
          _publishMediaSession(const PcMediaSession.unavailable());
          break;
        }
        if (message['id'] == 'spectrum') {
          _spectrumSubscribed = false;
          _spectrumStaleTimer?.cancel();
          _publishSpectrum(const PcSpectrum.unavailable());
          break;
        }
        _error = message['error']?.toString() ?? 'The PC reported an error.';
        _notify();
    }
  }

  void _cacheShortcutIcons(Map<dynamic, dynamic> payload) {
    final activeIds = {
      for (final shortcut in _telemetry?.shortcuts ?? <PcShortcut>[])
        shortcut.id,
    };
    final allowedIds = _telemetry?.shortcutIconIds ?? activeIds;
    var activeChanged = false;
    for (final id in allowedIds) {
      final icon = parsePcShortcutIcon(payload[id]);
      if (icon == null || listEquals(icon, _shortcutIcons[id])) continue;
      _shortcutIcons[id] = icon;
      activeChanged |= activeIds.contains(id);
    }
    while (_shortcutIcons.length > _shortcutIconCacheLimit) {
      final oldestInactive = _shortcutIcons.keys.firstWhere(
        (id) => !activeIds.contains(id),
      );
      _shortcutIcons.remove(oldestInactive);
    }
    if (activeChanged) _notify();
  }

  void _handleSocketClosed() {
    if (_disposed) return;

    _socket = null;
    _socketSubscription = null;
    _resetSpectrumConnection();
    _clearTelemetry();
    _completePending();

    if (_state != PcConnectionState.idle) {
      _state = PcConnectionState.idle;
      _error ??= 'Lost the connection to ${_device?.name ?? 'the PC'}.';
      _notify();
    }
  }

  void _send(Map<String, dynamic> message) {
    final socket = _socket;
    if (socket == null) return;
    try {
      socket.add(jsonEncode(message));
    } on StateError {
      // Socket closed between the check and the write.
    }
  }

  void _applyTelemetry(PcTelemetry telemetry) {
    _telemetry = telemetry;
    _audio = telemetry.audio;
    final allowedIds = telemetry.shortcutIconIds;
    if (allowedIds != null) {
      _shortcutIcons.removeWhere((id, _) => !allowedIds.contains(id));
    }

    void record(List<double> history, double percent) {
      history.add(percent.clamp(0, 100).toDouble());
      if (history.length > _historyLength) history.removeAt(0);
    }

    record(_cpuHistory, telemetry.cpuPercent);
    record(_memoryHistory, telemetry.memoryPercent);
    record(_gpuHistory, telemetry.primaryGpu?.usagePercent ?? 0);
  }

  void _clearTelemetry() {
    _telemetry = null;
    _shortcutIcons.clear();
    _cpuHistory.clear();
    _memoryHistory.clear();
    _gpuHistory.clear();
    _audio = null;
    _spectrumStaleTimer?.cancel();
    _spectrum.value = null;
    _mediaStaleTimer?.cancel();
    _nowPlaying.value = null;
  }

  void _subscribeTelemetry() {
    _send({
      'type': 'subscribe',
      'event': 'telemetry',
      'intervalMs': 1000,
      'shortcutIcons': true,
      'prefetchShortcutIcons': true,
      'shortcutIconSize': _shortcutIconSize,
    });
    _updateSpectrumSubscription();
    _updateMediaSubscription();
  }

  Future<void> _teardownSocket() async {
    _resetSpectrumConnection();
    final subscription = _socketSubscription;
    _socketSubscription = null;
    await subscription?.cancel();

    final socket = _socket;
    _socket = null;
    if (socket != null) {
      try {
        await socket.close();
      } catch (_) {
        // Already closed.
      }
    }

    _completePending();
  }

  void _completePending() {
    for (final completer in _pending.values) {
      if (!completer.isCompleted) completer.complete(null);
    }
    _pending.clear();

    final hello = _helloCompleter;
    if (hello != null && !hello.isCompleted) hello.complete(false);
    _helloCompleter = null;

    final auth = _authCompleter;
    if (auth != null && !auth.isCompleted) auth.complete(null);
    _authCompleter = null;

    final pairing = _pairCompleter;
    if (pairing != null && !pairing.isCompleted) pairing.complete(null);
    _pairCompleter = null;
  }

  // --- Persistence ---------------------------------------------------------

  Future<String?> _tokenFor(PcDevice target) async {
    final host = await PcStore.read(_keyHost);
    final port = int.tryParse(await PcStore.read(_keyPort) ?? '');
    if (host == target.host && port == target.port) {
      return _token ?? await PcStore.read(_keyToken);
    }

    return null;
  }

  Future<void> _saveConnection(PcDevice target, String token) async {
    _savedDevice = target;
    _token = token;

    await PcStore.write(_keyHost, target.host);
    await PcStore.write(_keyPort, target.port.toString());
    await PcStore.write(_keyName, target.name);
    await PcStore.write(_keyToken, token);
  }

  // --- Helpers -------------------------------------------------------------

  String get _clientName {
    if (Platform.isAndroid) return 'Android device';
    if (Platform.isIOS) return 'iPhone';
    return Platform.localHostname;
  }

  void _setState(PcConnectionState value) {
    _state = value;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _spectrumStaleTimer?.cancel();
    _spectrum.dispose();
    _mediaStaleTimer?.cancel();
    _nowPlaying.dispose();
    _socketSubscription?.cancel();
    _socketSubscription = null;
    _socket?.close();
    _socket = null;
    _completePending();
    super.dispose();
  }
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map) return value.cast<String, dynamic>();
  return const {};
}

int _asInt(Object? value, {int fallback = 0}) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

int? _asNullableInt(Object? value) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

double _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? 0;
  return 0;
}

String _describe(Object error) {
  if (error is TimeoutException) return 'The PC did not respond in time.';
  if (error is SocketException) return 'Could not reach the PC on the network.';
  if (error is WebSocketException) return 'The PC closed the connection.';
  return error.toString();
}
