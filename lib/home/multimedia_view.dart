import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../pc/pc_service.dart';

const _blue = Color(0xFF2F86FF);
const _green = Color(0xFF43DD82);
const _muted = Color(0xFF9AA1AC);

typedef MediaEntrance = Widget Function(Widget child, Rect bounds);

/// Remote playback controls, live output spectrum and Windows master volume.
class MultimediaView extends StatefulWidget {
  const MultimediaView({
    super.key,
    required this.service,
    required this.onConnect,
    required this.entrance,
    required this.entranceProgress,
  });

  final PcService service;
  final VoidCallback onConnect;
  final MediaEntrance entrance;
  final Animation<double> entranceProgress;

  @override
  State<MultimediaView> createState() => _MultimediaViewState();
}

class _MultimediaViewState extends State<MultimediaView>
    with WidgetsBindingObserver {
  Timer? _volumeTimer;
  double? _volumeOverride;
  double? _queuedVolume;
  bool _draggingVolume = false;
  bool _sendingVolume = false;
  bool _sendingMute = false;
  bool _sendingMedia = false;
  bool _foreground = true;
  bool _reducedMotion = false;
  bool _tickerEnabled = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground =
        lifecycle != AppLifecycleState.paused &&
        lifecycle != AppLifecycleState.hidden &&
        lifecycle != AppLifecycleState.detached;
    _updateSpectrum();
  }

  @override
  void didUpdateWidget(covariant MultimediaView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service) {
      oldWidget.service.watchSpectrum(false);
      oldWidget.service.watchNowPlaying(false);
      _updateSpectrum();
    }
  }

  void _updateSpectrum() {
    widget.service.watchNowPlaying(_foreground && _tickerEnabled);
    widget.service.watchSpectrum(
      _foreground && _tickerEnabled,
      intervalMs: _reducedMotion ? 250 : 50,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground =
        state != AppLifecycleState.paused &&
        state != AppLifecycleState.hidden &&
        state != AppLifecycleState.detached;
    _updateSpectrum();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.service.watchSpectrum(false);
    widget.service.watchNowPlaying(false);
    _volumeTimer?.cancel();
    _queuedVolume = null;
    super.dispose();
  }

  void _showError(String fallback) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(widget.service.error ?? fallback)));
  }

  Future<void> _command(String command) async {
    if (!widget.service.isConnected) {
      widget.onConnect();
      return;
    }
    if (_sendingMedia) return;
    setState(() => _sendingMedia = true);
    try {
      if (!await widget.service.media(command)) {
        _showError('Could not send the playback command.');
      }
    } catch (_) {
      _showError('Could not send the playback command.');
    } finally {
      if (mounted) setState(() => _sendingMedia = false);
    }
  }

  void _queueVolume(double value) {
    if (!widget.service.isConnected ||
        widget.service.audio?.available != true) {
      return;
    }
    setState(() => _volumeOverride = value.clamp(0, 100));
    _queuedVolume = value.clamp(0, 100).roundToDouble();
    // One small command at a time; don't flood the connection while dragging.
    _volumeTimer ??= Timer(const Duration(milliseconds: 100), _flushVolume);
  }

  Future<void> _flushVolume() async {
    _volumeTimer?.cancel();
    _volumeTimer = null;
    if (!mounted || _sendingVolume || _queuedVolume == null) return;
    if (!widget.service.isConnected) {
      _queuedVolume = null;
      setState(() => _volumeOverride = null);
      return;
    }
    final value = _queuedVolume!;
    _queuedVolume = null;
    _sendingVolume = true;
    var succeeded = false;
    try {
      succeeded = await widget.service.setVolume(value);
      if (!succeeded) _showError('Could not change PC volume.');
    } catch (_) {
      _showError('Could not change PC volume.');
    } finally {
      _sendingVolume = false;
      if (mounted) {
        if (!succeeded) _queuedVolume = null;
        if (!_draggingVolume && _queuedVolume == null) {
          setState(() => _volumeOverride = null);
        }
        if (_queuedVolume != null) unawaited(_flushVolume());
      }
    }
  }

  Future<void> _mute() async {
    if (_sendingMute || !widget.service.isConnected) return;
    setState(() => _sendingMute = true);
    try {
      final audio = widget.service.audio;
      final success = audio?.available == true
          ? await widget.service.setMuted(!audio!.muted)
          : await widget.service.media('mute');
      if (!success) _showError('Could not change PC mute.');
    } catch (_) {
      _showError('Could not change PC mute.');
    } finally {
      if (mounted) setState(() => _sendingMute = false);
    }
  }

  void _stepVolume(int step) {
    final audio = widget.service.audio;
    if (audio?.available != true) {
      unawaited(_command(step > 0 ? 'volumeup' : 'volumedown'));
      return;
    }
    _queueVolume((_volumeOverride ?? audio!.volume) + step);
    unawaited(_flushVolume());
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.service;
    final connected = service.isConnected;
    final audio = connected ? service.audio : null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width <= 0) return const SizedBox.shrink();
        final wide = width >= 480;
        final gap = (width * 0.024).clamp(10.0, 22.0);
        final height = wide ? math.max(220.0, constraints.maxHeight) : 260.0;
        final volumeWidth = wide ? (width * 0.25).clamp(150.0, 230.0) : width;
        final playerWidth = wide ? width - gap - volumeWidth : width;
        final playerBounds = Rect.fromLTWH(0, 0, playerWidth, height);
        final volumeBounds = wide
            ? Rect.fromLTWH(playerWidth + gap, 0, volumeWidth, height)
            : Rect.fromLTWH(0, height + gap, width, 154);
        final player = widget.entrance(
          _PlayerCard(
            service: service,
            enabled: connected && !_sendingMedia,
            onCommand: _command,
            onConnect: widget.onConnect,
          ),
          playerBounds,
        );
        final volume = widget.entrance(
          _VolumeCard(
            connected: connected,
            audio: audio,
            volume: _volumeOverride ?? audio?.volume ?? 0,
            vertical: wide,
            sendingMute: _sendingMute,
            onChangeStart: (_) => _draggingVolume = true,
            onChanged: _queueVolume,
            onChangeEnd: (value) {
              _draggingVolume = false;
              _queueVolume(value);
              unawaited(_flushVolume());
            },
            onMute: _mute,
            onStep: _stepVolume,
          ),
          volumeBounds,
        );
        final content = SizedBox(
          width: width,
          height: volumeBounds.bottom,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fromRect(rect: playerBounds, child: player),
              Positioned.fromRect(rect: volumeBounds, child: volume),
            ],
          ),
        );
        return AnimatedBuilder(
          animation: widget.entranceProgress,
          child: content,
          builder: (context, child) => SingleChildScrollView(
            clipBehavior: widget.entranceProgress.isCompleted
                ? Clip.hardEdge
                : Clip.none,
            child: child,
          ),
        );
      },
    );
  }
}

BoxDecoration _cardDecoration() => BoxDecoration(
  gradient: const LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1F2226), Color(0xFF15171A)],
  ),
  borderRadius: BorderRadius.circular(24),
  border: Border.all(color: const Color(0xFF2A2D32)),
);

class _PlayerCard extends StatelessWidget {
  const _PlayerCard({
    required this.service,
    required this.enabled,
    required this.onCommand,
    required this.onConnect,
  });

  final PcService service;
  final bool enabled;
  final Future<void> Function(String) onCommand;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<PcMediaSession?>(
    valueListenable: service.nowPlaying,
    builder: (context, media, _) => Container(
      key: const ValueKey('media-player-card'),
      decoration: _cardDecoration(),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final roomy =
              constraints.maxHeight >= 260 && constraints.maxWidth >= 380;
          final connected = service.isConnected;
          final audio = connected ? service.audio : null;
          final sounding =
              audio?.available == true && !audio!.muted && audio.peak > 0.005;
          final pc = connected
              ? service.telemetry?.machine ?? service.device?.name ?? 'Your PC'
              : 'Connect to your PC to control playback';
          final needsUpdate =
              connected &&
              (!service.supportsMediaSession || !service.supportsAudioSpectrum);
          final activePlayback = media?.knownPlayback == true
              ? media!.playing
              : sounding;
          final title = !connected
              ? 'Connect your PC'
              : !service.supportsMediaSession
              ? 'Update Win Deck Agent'
              : media == null
              ? 'Reading now playing…'
              : !media.available
              ? 'Media details unavailable'
              : !media.hasSession
              ? 'Nothing playing'
              : media.title.isNotEmpty
              ? media.title
              : 'Untitled track';
          final artist = media?.hasSession == true
              ? (media!.artist.isNotEmpty
                    ? media.artist
                    : media.album.isNotEmpty
                    ? media.album
                    : _mediaSource(media.source))
              : needsUpdate
              ? 'The running PC agent needs the live-media update.'
              : media?.available == true
              ? 'Start music in Spotify, YouTube or your player.'
              : pc;
          final playbackLabel = media?.knownPlayback == true
              ? (media!.playing ? 'Pause' : 'Play')
              : 'Play / Pause';
          return MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: Padding(
              padding: EdgeInsets.all(roomy ? 22 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.graphic_eq_rounded,
                        color: _blue,
                        size: 22,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'MUSIC PLAYER',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _muted,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ),
                      if (!connected)
                        TextButton(
                          onPressed: onConnect,
                          style: TextButton.styleFrom(
                            foregroundColor: _blue,
                            minimumSize: const Size(0, 28),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text('Connect PC'),
                        )
                      else ...[
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color:
                                !needsUpdate &&
                                    activePlayback &&
                                    audio?.muted != true
                                ? _green
                                : _muted,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          needsUpdate
                              ? 'AGENT UPDATE NEEDED'
                              : audio?.muted == true
                              ? 'MUTED'
                              : media?.knownPlayback == true
                              ? (media!.playing ? 'PLAYING' : 'PAUSED')
                              : sounding
                              ? 'LIVE'
                              : 'PC AUDIO',
                          style: TextStyle(
                            color: activePlayback && audio?.muted != true
                                ? _green
                                : _muted,
                            fontSize: 9,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    flex: 3,
                    child: Row(
                      children: [
                        if (roomy) ...[
                          const AspectRatio(
                            aspectRatio: 1,
                            child: _RecordArtwork(),
                          ),
                          const SizedBox(width: 18),
                        ],
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, hero) => Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Flexible(
                                  child: Tooltip(
                                    message: title,
                                    child: Text(
                                      title,
                                      key: const ValueKey('now-playing-title'),
                                      maxLines: hero.maxHeight >= 90 ? 2 : 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Color(0xFFF5F5F6),
                                        fontSize: hero.maxHeight < 56 ? 18 : 24,
                                        height: 1.1,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: -0.7,
                                      ),
                                    ),
                                  ),
                                ),
                                if (hero.maxHeight >= 45) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    artist,
                                    key: const ValueKey('now-playing-artist'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: _muted,
                                      fontSize: 11,
                                      height: 1.1,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (roomy)
                          const Text(
                            'FREQUENCY SPECTRUM',
                            style: TextStyle(
                              color: _muted,
                              fontSize: 9,
                              letterSpacing: 1.4,
                            ),
                          ),
                        Expanded(child: _SpectrumDisplay(service: service)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (media?.hasSession == true && media!.durationMs > 0) ...[
                    _PlaybackTimeline(media: media),
                    const SizedBox(height: 6),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: _PlaybackButton(
                          label: 'Previous',
                          icon: Icons.skip_previous_rounded,
                          enabled: enabled,
                          onPressed: () => onCommand('prev'),
                        ),
                      ),
                      Expanded(
                        child: _PlaybackButton(
                          label: playbackLabel,
                          icon: media?.playing == true
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          enabled: enabled,
                          primary: true,
                          onPressed: () => onCommand('playpause'),
                        ),
                      ),
                      Expanded(
                        child: _PlaybackButton(
                          label: 'Next',
                          icon: Icons.skip_next_rounded,
                          enabled: enabled,
                          onPressed: () => onCommand('next'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

String _mediaSource(String source) {
  final lower = source.toLowerCase();
  if (lower.contains('spotify')) return 'Spotify';
  if (lower.contains('chrome')) return 'Chrome';
  if (lower.contains('msedge')) return 'Microsoft Edge';
  return source.replaceAll(RegExp(r'\.exe$', caseSensitive: false), '');
}

class _PlaybackTimeline extends StatelessWidget {
  const _PlaybackTimeline({required this.media});
  final PcMediaSession media;
  String _time(int milliseconds) {
    final seconds = milliseconds ~/ 1000;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Playback progress',
    value: '${_time(media.positionMs)} of ${_time(media.durationMs)}',
    child: Column(
      children: [
        LinearProgressIndicator(
          key: const ValueKey('media-playback-progress'),
          value: media.durationMs == 0
              ? 0
              : media.positionMs / media.durationMs,
          minHeight: 2,
          color: _blue,
          backgroundColor: const Color(0xFF30343B),
        ),
        const SizedBox(height: 3),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              _time(media.positionMs),
              style: const TextStyle(color: _muted, fontSize: 9),
            ),
            Text(
              _time(media.durationMs),
              style: const TextStyle(color: _muted, fontSize: 9),
            ),
          ],
        ),
      ],
    ),
  );
}

class _PlaybackButton extends StatelessWidget {
  const _PlaybackButton({
    required this.label,
    required this.icon,
    required this.enabled,
    required this.onPressed,
    this.primary = false,
  });
  final String label;
  final IconData icon;
  final bool enabled;
  final bool primary;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: true,
    enabled: enabled,
    excludeSemantics: true,
    onTap: enabled ? onPressed : null,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: primary ? const ValueKey('media-play-pause') : null,
          tooltip: label,
          onPressed: enabled ? onPressed : null,
          style: IconButton.styleFrom(
            backgroundColor: primary
                ? (enabled ? _blue : const Color(0xFF25282D))
                : Colors.transparent,
            foregroundColor: Colors.white,
            disabledForegroundColor: const Color(0xFF6F747E),
            minimumSize: const Size(44, 44),
          ),
          icon: Icon(icon, size: primary ? 30 : 24),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: _muted, fontSize: 10),
        ),
      ],
    ),
  );
}

class _RecordArtwork extends StatelessWidget {
  const _RecordArtwork();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: const RadialGradient(
        colors: [Color(0xFF28394E), Color(0xFF111315)],
      ),
      border: Border.all(color: const Color(0xFF3B4654)),
    ),
    child: const Padding(
      padding: EdgeInsets.all(14),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color(0xFF1A2B43),
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.music_note_rounded,
          color: Color(0xFFA1C5FF),
          size: 26,
        ),
      ),
    ),
  );
}

class _VolumeCard extends StatelessWidget {
  const _VolumeCard({
    required this.connected,
    required this.audio,
    required this.volume,
    required this.vertical,
    required this.sendingMute,
    required this.onChangeStart,
    required this.onChanged,
    required this.onChangeEnd,
    required this.onMute,
    required this.onStep,
  });
  final bool connected;
  final PcAudio? audio;
  final double volume;
  final bool vertical;
  final bool sendingMute;
  final ValueChanged<double> onChangeStart;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;
  final VoidCallback onMute;
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) {
    final available = connected && audio?.available == true;
    final muted = audio?.muted == true;
    final slider = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 6,
        activeTrackColor: muted ? _muted : _blue,
        inactiveTrackColor: const Color(0xFF30343B),
        thumbColor: const Color(0xFFEAF2FF),
        overlayColor: _blue.withValues(alpha: 0.14),
      ),
      child: Semantics(
        label: 'PC volume',
        child: Slider(
          key: const ValueKey('pc-volume-slider'),
          value: volume.clamp(0, 100),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          min: 0,
          max: 100,
          semanticFormatterCallback: (value) => '${value.round()} percent',
          onChangeStart: available ? onChangeStart : null,
          onChanged: available ? onChanged : null,
          onChangeEnd: available ? onChangeEnd : null,
        ),
      ),
    );
    final stepButtons = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: 'Volume −',
          onPressed: connected ? () => onStep(-5) : null,
          icon: const Icon(Icons.remove_rounded, size: 19),
          visualDensity: VisualDensity.compact,
        ),
        IconButton(
          tooltip: 'Volume +',
          onPressed: connected ? () => onStep(5) : null,
          icon: const Icon(Icons.add_rounded, size: 19),
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
    final mute = TextButton.icon(
      onPressed: connected && !sendingMute ? onMute : null,
      style: TextButton.styleFrom(
        foregroundColor: muted ? _blue : _muted,
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      icon: Icon(
        muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
        size: 18,
      ),
      label: Text(
        muted ? 'Unmute' : 'Mute',
        style: const TextStyle(fontSize: 12),
      ),
    );
    return Container(
      key: const ValueKey('media-volume-card'),
      decoration: _cardDecoration(),
      padding: EdgeInsets.all(vertical ? 14 : 12),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.volume_up_outlined, size: 18, color: _muted),
                const SizedBox(width: 7),
                const Expanded(
                  child: Text(
                    'VOLUME',
                    maxLines: 1,
                    style: TextStyle(
                      color: _muted,
                      fontSize: 10,
                      letterSpacing: 1.3,
                    ),
                  ),
                ),
                if (!vertical)
                  Text(
                    available ? '${volume.round()}%' : '—',
                    style: const TextStyle(color: Colors.white, fontSize: 20),
                  ),
              ],
            ),
            if (vertical) ...[
              const SizedBox(height: 8),
              Text(
                available ? '${volume.round()}%' : '—',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w500,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              Expanded(child: RotatedBox(quarterTurns: 3, child: slider)),
              Center(child: mute),
              if (!available) stepButtons,
            ] else ...[
              Expanded(child: slider),
              Row(children: [mute, const Spacer(), stepButtons]),
            ],
            if (!available && connected)
              Text(
                audio == null
                    ? 'Update PC agent for slider'
                    : 'No audio output',
                textAlign: TextAlign.center,
                maxLines: 2,
                style: const TextStyle(color: _muted, fontSize: 9),
              ),
          ],
        ),
      ),
    );
  }
}

class _SpectrumDisplay extends StatelessWidget {
  const _SpectrumDisplay({required this.service});
  final PcService service;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<PcSpectrum?>(
    valueListenable: service.spectrum,
    builder: (context, frame, _) {
      final audible = service.isConnected && service.audio?.muted != true;
      final hint = !service.isConnected
          ? 'Connect your PC for live audio'
          : !service.supportsAudioSpectrum
          ? 'Update PC agent for live spectrum'
          : frame == null
          ? 'Waiting for PC audio…'
          : !frame.available
          ? 'Audio spectrum unavailable'
          : service.audio?.muted == true
          ? 'PC audio is muted'
          : !frame.bands.any((value) => value > 0.01)
          ? 'No audio detected from the PC output'
          : null;
      return Column(
        children: [
          Expanded(
            child: AudioVisualizer(
              levels: audible && frame?.available == true
                  ? frame!.bands
                  : const [],
            ),
          ),
          if (hint != null)
            Text(
              hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: _muted, fontSize: 9),
            )
          else
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'BASS',
                  style: TextStyle(
                    color: _muted,
                    fontSize: 8,
                    letterSpacing: 1,
                  ),
                ),
                Text(
                  'MIDS',
                  style: TextStyle(
                    color: _muted,
                    fontSize: 8,
                    letterSpacing: 1,
                  ),
                ),
                Text(
                  'TREBLE',
                  style: TextStyle(
                    color: _muted,
                    fontSize: 8,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
        ],
      );
    },
  );
}

/// Actual FFT bands ordered low-to-high frequency, interpolated between frames.
class AudioVisualizer extends StatefulWidget {
  const AudioVisualizer({super.key, required this.levels});
  final List<double> levels;

  @override
  State<AudioVisualizer> createState() => _AudioVisualizerState();
}

class _AudioVisualizerState extends State<AudioVisualizer> {
  List<double> _target = List.filled(32, 0);
  @override
  void initState() {
    super.initState();
    _updateTarget();
  }

  @override
  void didUpdateWidget(covariant AudioVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateTarget();
  }

  void _updateTarget() {
    final values = List<double>.filled(32, 0);
    for (var i = 0; i < math.min(32, widget.levels.length); i++) {
      values[i] = widget.levels[i].isFinite ? widget.levels[i].clamp(0, 1) : 0;
    }
    if (!listEquals(values, _target)) _target = values;
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: TweenAnimationBuilder<List<double>>(
          tween: _LevelsTween(end: _target),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 80),
          curve: Curves.easeOutCubic,
          builder: (context, levels, _) => CustomPaint(
            key: const ValueKey('media-visualizer'),
            painter: _VisualizerPainter(levels),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _LevelsTween extends Tween<List<double>> {
  _LevelsTween({required List<double> end}) : super(begin: end, end: end);
  @override
  List<double> lerp(double t) => [
    for (var i = 0; i < end!.length; i++) begin![i] + (end![i] - begin![i]) * t,
  ];
}

class _VisualizerPainter extends CustomPainter {
  const _VisualizerPainter(this.levels);
  final List<double> levels;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final stride = size.width / levels.length;
    final barWidth = math.max(1.0, stride * 0.55);
    final paint = Paint();
    for (var i = 0; i < levels.length; i++) {
      final level = levels[i];
      final height = math.max(3.0, level * size.height * 0.85);
      paint.color = Color.lerp(
        const Color(0xFF343A43),
        Color.lerp(_blue, _green, i / (levels.length - 1))!,
        level,
      )!;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            i * stride + (stride - barWidth) / 2,
            size.height - height,
            barWidth,
            height,
          ),
          const Radius.circular(4),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VisualizerPainter oldDelegate) =>
      oldDelegate.levels != levels;
}
