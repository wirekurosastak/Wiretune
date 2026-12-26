// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';
import 'dart:typed_data';

import '../localization/localizer.dart';
import '../models/audio_format.dart';
import '../models/library_models.dart';
import '../services/download_service.dart';
import '../services/stream_cache.dart';
import '../services/wiretune_log.dart';
import '../util/event.dart';
import '../util/text.dart';
import 'audio_driver.dart';
import 'equalizer.dart';

/// Holds the current track, the output device, the mode switches (exclusive, bit-perfect) and the volume, and gives a
/// platform [AudioDriver] the commands.
///
/// Bit-perfect switches exclusive on; switching exclusive off switches bit-perfect off. If no device supports a mode,
/// the engine says so through [playbackFailed] and the mode stays off. Changing mode or device mid-track restarts the
/// track at the current position.
class WiretuneAudioEngine {
  WiretuneAudioEngine(this._driver) {
    _subscriptions.addAll([
      _driver.stateChanged.listen(stateChanged.emit),
      _driver.positionChanged.listen(positionChanged.emit),
      _driver.spectrumDataAvailable.listen(spectrumDataAvailable.emit),
      _driver.trackEnded.listen((_) {
        unawaited(_finishCaching(_currentTrack));
        trackEnded.emit(null);
      }),
      _driver.advanced.listen((_) => _onAdvanced()),
      _driver.playbackFailed.listen((message) => playbackFailed.emit(_explain(message))),
    ]);
    _initialDeviceScan = refreshDevices();
  }

  final AudioDriver _driver;
  final List<void Function()> _subscriptions = [];
  late final Future<void> _initialDeviceScan;

  List<AudioOutputDevice> _availableDevices = const [];
  Track? _currentTrack;

  /// What follows the current track without a gap ([setNextTrack]), and what the driver was given for it.
  Track? _nextTrack;
  String? _nextSource;
  AudioOutputDevice? _currentDevice;
  bool _isExclusiveMode = false;
  bool _isBitPerfect = false;
  double _volume = 1.0;
  double _volumeBeforeBitPerfect = 1.0;
  bool _isMuted = false;
  VolumeNormalization _normalization = VolumeNormalization.off;
  String? _streamToken;
  Future<String?> Function()? _streamTokenProvider;
  String? Function(Track track)? _offlineCopy;
  StreamCache? _streamCache;
  bool _disposed = false;

  // Counts the requests to play or stop: a track whose start waited for a stream token is not started once another
  // request came meanwhile (a downloaded track skipped to needs no token, and would otherwise start first).
  int _request = 0;

  final Event<PlaybackState> stateChanged = Event<PlaybackState>();
  final Event<Duration> positionChanged = Event<Duration>();
  final Event<Track?> trackChanged = Event<Track?>();
  final Event<bool> bitPerfectChanged = Event<bool>();
  final Event<bool> exclusiveModeChanged = Event<bool>();
  final Event<Float32List> spectrumDataAvailable = Event<Float32List>();
  final Event<void> trackEnded = Event<void>();

  /// The track ended and the one given to [setNextTrack] took over without a gap (it is in [trackChanged] too).
  final Event<Track> advanced = Event<Track>();
  final Event<void> devicesChanged = Event<void>();
  final Event<String> playbackFailed = Event<String>();

  /// The output of the track playing now was read ([measuredOutput] has it).
  final Event<void> outputMeasured = Event<void>();

  AudioDriver get driver => _driver;
  Track? get currentTrack => _currentTrack;
  PlaybackState get state => _driver.state;
  Duration get currentPosition => _driver.currentPosition;
  double get volume => _isBitPerfect ? 1.0 : (_isMuted ? 0.0 : _volume);
  bool get isMuted => _isMuted;
  bool get isExclusiveMode => _isExclusiveMode;
  bool get isBitPerfect => _isBitPerfect;

  /// How much of a server track is asked for; bit-perfect output always plays the file.
  StreamingQuality get streamingQuality => _streamingQuality;
  StreamingQuality _streamingQuality = StreamingQuality.original;

  /// From the next track on: the one playing goes on as it is.
  Future<void> setStreamingQuality(StreamingQuality quality) async {
    if (quality == _streamingQuality) return;
    _streamingQuality = quality;
    _nextSource = null;
    await _offerNext(); // the next track is handed over again, as the new quality
  }

  /// Whether the server converts at all ([ServerInfo.converts]); one that can't is asked for the files, whatever the
  /// quality chosen. From the next track on, as with the quality.
  bool get serverConverts => _serverConverts;
  bool _serverConverts = true;
  Future<void> setServerConverts(bool converts) async {
    if (converts == _serverConverts) return;
    _serverConverts = converts;
    _nextSource = null;
    await _offerNext();
  }

  /// Whether the server is asked to convert [track]: not for a download, a local file, bit-perfect output or a lossy
  /// file that is at or below the bitrate already (the server sends such a file as it is), and not when the server
  /// can't convert.
  bool isConverted(Track track) => _converted(track) != null;

  /// Offline mode: a track plays from the [StreamCache] in whatever quality it was kept.
  bool _isOffline = false;
  set isOffline(bool value) {
    if (value == _isOffline) return;
    _isOffline = value;
    _nextSource = null;
    unawaited(_offerNext());
  }

  /// Whether a track heard in a lower quality is cached as the file it is: everywhere but on mobile data.
  bool cachesOriginals = true;

  /// The chosen volume normalization; bit-perfect output skips it.
  VolumeNormalization get normalization => _normalization;
  AudioOutputDevice? get currentDevice => _currentDevice;
  List<AudioOutputDevice> get availableDevices => _availableDevices;

  /// Waits for the device scan started by the constructor.
  Future<void> get ready => _initialDeviceScan;

  /// What the output was opened with for the current track, read from the player once it plays; null before that, or
  /// when the driver can't tell.
  AudioOutputInfo? get measuredOutput => _measuredOutput;
  AudioOutputInfo? _measuredOutput;

  /// Reads what the driver opened for [request]'s track, once it has: the output opens a moment after playing starts.
  Future<void> _measureOutput(int request) async {
    _measuredOutput = null;
    if (!_driver.reportsOutput) return;
    for (var attempt = 0; attempt < 20; attempt++) {
      if (request != _request || _disposed) return;
      if (_driver.state == PlaybackState.playing) {
        final info = await _driver.readOutput();
        if (request != _request || _disposed) return;
        if (info != null) {
          _measuredOutput = info;
          outputMeasured.emit(null);
          return;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }

  /// The line that says what the output really is, and whether that is what the file holds: a rate or a bit depth
  /// that changed on the way is said, so "bit-perfect" is not taken on trust.
  String? _outputLine(Track track) {
    final output = _measuredOutput;
    if (output == null) return null;
    final bits = output.bitsPerSample;
    final channels = output.channels;
    final parts = [
      '${_kilohertz(output.sampleRate)} kHz',
      output.sampleFormat,
      if (channels != null) Localizer.format('SignalChannels', [channels]),
      if (output.backend != null) output.backend!,
    ];
    final format = track.format;
    final notes = <String>[];
    if (format.isLossless) {
      if (format.sampleRate > 0 && format.sampleRate != output.sampleRate) {
        notes.add(Localizer.format('SignalOutputResampled', [_kilohertz(format.sampleRate)]));
      }
      if (bits != null && format.bitsPerSample > bits) notes.add(Localizer.get('SignalOutputShallower'));
    }
    final line = Localizer.format('SignalOutput', [parts.join(', ')]);
    return notes.isEmpty ? line : '$line – ${notes.join(', ')}';
  }

  static String _kilohertz(int rate) {
    final text = (rate / 1000.0).toStringAsFixed(1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  /// The signal path of the current track as the player describes it: what Wiretune requested, and below it, once the
  /// output is open, what the player says it opened.
  String get signalPathDescription {
    final track = _currentTrack;
    if (track == null) return Localizer.get('SignalNone');

    final isLossless = track.format.isLossless;
    final device = _currentDevice?.displayTitle ?? Localizer.get('DefaultOutput');
    var processing = Localizer.get(
      _isBitPerfect
          ? (isLossless ? 'SignalProcessingBitPerfect' : 'SignalProcessingBitPerfectLossy')
          : 'SignalProcessingMixer',
    );
    if (!_isBitPerfect && _normalization != VolumeNormalization.off) {
      processing = Localizer.format('SignalProcessingNormalized', [
        processing,
        Localizer.get(_normalization == VolumeNormalization.album ? 'NormalizationAlbum' : 'NormalizationTrack'),
      ]);
    }
    if (!_isBitPerfect && !_equalizer.isFlat) {
      processing = Localizer.format('SignalProcessingEqualizer', [processing]);
    }
    final access = Localizer.get(_isExclusiveMode ? 'SignalAccessExclusive' : 'SignalAccessShared');
    final converted = _playingAs;
    final transport = converted != null
        ? Localizer.format('SignalTransportServerConverted', [converted.kbps])
        : Localizer.get(
            track.isLocal
                ? 'SignalTransportLocal'
                : (!streams(track)
                      ? 'SignalTransportDownloaded'
                      : (isLossless ? 'SignalTransportServer' : 'SignalTransportServerLossy')),
          );

    return [
      Localizer.format('SignalSource', [track.format.tagSpec]),
      Localizer.format('SignalTransport', [transport]),
      Localizer.format('SignalProcessing', [processing]),
      Localizer.format('SignalAccess', [access]),
      Localizer.format('SignalTarget', [device]),
      ?_outputLine(track),
    ].join('\n');
  }

  /// Supplies the token appended to stream URLs. It is asked for each time a server track starts, so a long-running
  /// player always uses a token that is still valid.
  void setStreamTokenProvider(Future<String?> Function()? provider) => _streamTokenProvider = provider;

  /// Supplies the path of a downloaded copy of a server track: a track that has one plays from it, without the server.
  void setOfflineCopyProvider(String? Function(Track track)? provider) => _offlineCopy = provider;

  /// Server tracks stream through [cache], which keeps them for the next time.
  void setStreamCache(StreamCache? cache) => _streamCache = cache;

  /// Whether [track] comes over the network now: it [streams], and the [StreamCache] hasn't kept it yet.
  bool fetches(Track track) => streams(track) && !_isKept(track, _converted(track));

  /// Whether [track] can play now: in offline mode only what is on the device does.
  bool canPlay(Track track) => !_isOffline || !fetches(track);

  /// What the current track and the next one were asked for in; the quality chosen since holds from the one after.
  StreamingQuality? _playingAs, _nextAs;

  /// What the current track plays as: its file, or what the server converts it to.
  AudioFormat? get playingFormat => _playingAs == null
      ? _currentTrack?.format
      : AudioFormat(codec: 'OPUS', sampleRate: 48000, isLossless: false, bitrateKbps: _playingAs!.kbps);

  /// The quality [track] is converted to ([isConverted]); null for its file as it is, also when the cache has that.
  StreamingQuality? _converted(Track track) {
    if (_isBitPerfect || !streams(track) || _isKept(track, null)) return null;
    final kbps = _streamingQuality.kbps;
    final asked = kbps > 0 && _serverConverts && (track.format.isLossless || track.format.bitrateKbps > kbps)
        ? _streamingQuality
        : null;
    if (!_isOffline) return asked;
    final conversions = StreamingQuality.values.where((quality) => quality.kbps > 0);
    return [asked, ...conversions].firstWhere((quality) => _isKept(track, quality), orElse: () => asked);
  }

  bool _isKept(Track track, StreamingQuality? converted) =>
      _streamCache?.has(cacheKey(track, converted), _cacheExtension(track, converted)) ?? false;

  /// The kept file's extension: Opus for a conversion, else the track's own format's.
  static String _cacheExtension(Track track, StreamingQuality? converted) =>
      converted != null ? 'opus' : DownloadService.extensionOf(track.format.codec);

  /// Whether [track] plays over the network: a server track without a downloaded copy.
  bool streams(Track track) => !track.isLocal && _offlineCopy?.call(track) == null;

  /// What the driver's [message] means to the user: one with an address is about a stream (the current track or the
  /// next), which is the server's doing, and the address says nothing to them.
  static String _explain(String message) =>
      _addressInMessage.hasMatch(message) ? Localizer.get('EngineStreamFailed') : message;

  static final RegExp _addressInMessage = RegExp('(https?|tcp)://');

  Future<void> refreshDevices() async {
    List<AudioOutputDevice> devices;
    try {
      devices = await _driver.detectDevices();
    } catch (e) {
      WiretuneLog.warn('AudioEngine', 'Audio device detection failed: $e');
      devices = [];
    }

    _availableDevices = devices;
    final current = _currentDevice;
    _currentDevice = current == null || !devices.any((d) => d.id == current.id)
        ? (devices.where((d) => d.isDefault).firstOrNull ?? devices.firstOrNull)
        : devices.firstWhere((d) => d.id == current.id);

    final device = _currentDevice;
    // The device a mode was set up on may be gone (a DAC unplugged): the default one that takes its place must not be
    // reported as exclusive or bit-perfect.
    if (device != null) _dropModesTheDeviceLacks(device);
    if (device != null) {
      try {
        await _driver.initialize(device, exclusive: _isExclusiveMode, bitPerfect: _isBitPerfect);
      } catch (e, s) {
        WiretuneLog.error('AudioEngine', "Initialising output '${device.name}' failed: $e", e, s);
        playbackFailed.emit(Localizer.format('EngineDeviceInitFailed', [device.name, '$e']));
      }
    }
    devicesChanged.emit(null);
  }

  /// Starts [track], at [start] (another device handing its playback over continues where it was).
  Future<void> playTrack(Track track, {Duration start = Duration.zero}) async {
    final request = ++_request;
    _currentTrack = track;
    _playingAs = _converted(track);
    trackChanged.emit(track);

    // A downloaded copy or a track the cache has kept needs no token, and must not wait for a server that may be out of
    // reach.
    if (_streamTokenProvider != null && fetches(track)) {
      await _refreshStreamToken();
      if (request != _request || _disposed) return;
    }

    final source = _resolveSource(track, _playingAs);
    if (source == null || source.isEmpty) {
      playbackFailed.emit(Localizer.format('EngineNoSource', [track.title]));
      return;
    }

    WiretuneLog.info('AudioEngine', "PlayTrack: '${track.artist} - ${track.title}' (${track.format.tagSpec})");
    await _driver.play(source, track.format, start);
    // The driver forgot the next track: it is given again for this one.
    _nextSource = null;
    if (request == _request) unawaited(_measureOutput(request));
    if (request == _request) await _offerNext();
  }

  /// Has [track] start right when the current one ends, without a gap (the driver permitting); null for nothing. It
  /// stays until changed, also across new tracks: the player keeps it up to date.
  Future<void> setNextTrack(Track? track) async {
    _nextTrack = track;
    await _offerNext();
  }

  Future<void> _offerNext() async {
    final track = _nextTrack;
    if (track != null && _streamTokenProvider != null && fetches(track)) {
      await _refreshStreamToken();
      if (_disposed || !identical(track, _nextTrack)) return;
    }
    _nextAs = track == null ? null : _converted(track);
    final source = track == null ? null : _resolveSource(track, _nextAs);
    if (source == _nextSource) return;
    _nextSource = source;
    await _driver.setNext(source);
  }

  /// [track] played to its end: the cache fills in what jumps in it skipped, and keeps it; or the file itself, for one
  /// heard in a lower quality ([cachesOriginals]).
  Future<void> _finishCaching(Track? track) async {
    final cache = _streamCache;
    if (track == null || cache == null || _isOffline || !streams(track)) return;
    if (_playingAs == null || !cachesOriginals) {
      return cache.finish(cacheKey(track, _playingAs), _cacheExtension(track, _playingAs));
    }
    // It may have played from the cache, which takes no token.
    if (_streamTokenProvider != null) await _refreshStreamToken();
    await cache.fetch(_resolveSource(track, null)!);
  }

  void _onAdvanced() {
    final track = _nextTrack;
    if (track == null) return;
    unawaited(_finishCaching(_currentTrack));
    _request++;
    _currentTrack = track;
    _playingAs = _nextAs;
    _nextTrack = null;
    _nextSource = null;
    WiretuneLog.info('AudioEngine', "Gapless: '${track.artist} - ${track.title}' (${track.format.tagSpec})");
    unawaited(_measureOutput(_request));
    trackChanged.emit(track);
    advanced.emit(track);
  }

  Future<void> pause() => _driver.pause();

  Future<void> resume() {
    unawaited(_renewStreams());
    return _driver.resume();
  }

  /// A pause may outlast the token the tracks stream with (a night does): the rest of this one, and the next, are asked
  /// for with a valid one from here on.
  Future<void> _renewStreams() async {
    final track = _currentTrack;
    if (track != null && _streamTokenProvider != null && fetches(track)) {
      await _refreshStreamToken();
      if (identical(track, _currentTrack)) _resolveSource(track, _playingAs); // tells the relay
    }
    await _offerNext();
  }

  Future<void> stop() {
    _request++;
    _currentTrack = null;
    _measuredOutput = null;
    trackChanged.emit(null);
    return _driver.stop();
  }

  Future<void> seek(Duration position) => _driver.seek(position);

  void setVolume(double volume) {
    if (_isBitPerfect) {
      _driver.setVolume(1.0);
      return;
    }
    _volume = volume.clamp(0.0, 1.0);
    _driver.setVolume(_isMuted ? 0.0 : _volume);
  }

  void setNormalization(VolumeNormalization mode) {
    _normalization = mode;
    _driver.setNormalization(mode);
  }

  /// The equalizer; bit-perfect output never uses it (the driver plays flat then).
  Equalizer get equalizer => _equalizer;
  Equalizer _equalizer = Equalizer.flat();

  /// Tells the driver whether a spectrum is on screen ([AudioDriver.spectrumShown]).
  set spectrumShown(bool shown) => _driver.spectrumShown = shown;

  void setEqualizer(Equalizer equalizer) {
    _equalizer = equalizer;
    _driver.setEqualizer(equalizer);
  }

  void setMuted(bool muted) {
    _isMuted = muted;
    if (!_isBitPerfect) _driver.setVolume(_isMuted ? 0.0 : _volume);
  }

  Future<void> setExclusiveMode(bool enabled) async {
    await _initialDeviceScan;
    if (_isExclusiveMode == enabled) return;

    if (enabled) {
      final exclusiveDevice = _preferredExclusiveDevice();
      if (exclusiveDevice == null) {
        playbackFailed.emit(Localizer.get('EngineNoExclusive'));
        exclusiveModeChanged.emit(false);
        return;
      }
      _currentDevice = exclusiveDevice;
    } else {
      if (_isBitPerfect) _disableBitPerfect();
      _currentDevice =
          _availableDevices.where((d) => d.isDefault).firstOrNull ?? _availableDevices.firstOrNull ?? _currentDevice;
    }

    _isExclusiveMode = enabled;
    exclusiveModeChanged.emit(enabled);
    await _reinitializeOutput();
  }

  Future<void> setBitPerfectMode(bool enabled) async {
    await _initialDeviceScan;
    if (_isBitPerfect == enabled) return;

    if (!enabled) {
      _disableBitPerfect();
      await _reinitializeOutput();
      return;
    }

    final current = _currentDevice;
    final device = current != null && current.isBitPerfectSupported && current.isExclusiveSupported
        ? current
        : _preferredExclusiveDevice(requireBitPerfect: true);
    if (device == null) {
      playbackFailed.emit(Localizer.get('EngineNoBitPerfect'));
      bitPerfectChanged.emit(false);
      return;
    }

    _currentDevice = device;
    if (!_isExclusiveMode) {
      _isExclusiveMode = true;
      exclusiveModeChanged.emit(true);
    }

    _volumeBeforeBitPerfect = _volume;
    _isBitPerfect = true;
    _volume = 1.0;
    _driver.setVolume(1.0);
    bitPerfectChanged.emit(true);
    await _reinitializeOutput();
  }

  Future<void> setOutputDevice(AudioOutputDevice device) async {
    _currentDevice = device;
    _dropModesTheDeviceLacks(device);
    await _reinitializeOutput();
  }

  void _dropModesTheDeviceLacks(AudioOutputDevice device) {
    if (_isBitPerfect && !(device.isBitPerfectSupported && device.isExclusiveSupported)) _disableBitPerfect();
    if (_isExclusiveMode && !device.isExclusiveSupported) {
      _isExclusiveMode = false;
      exclusiveModeChanged.emit(false);
    }
  }

  void _disableBitPerfect() {
    _isBitPerfect = false;
    _volume = _volumeBeforeBitPerfect;
    _driver.setVolume(_isMuted ? 0.0 : _volume);
    bitPerfectChanged.emit(false);
  }

  AudioOutputDevice? _preferredExclusiveDevice({bool requireBitPerfect = false}) {
    final candidates = _availableDevices
        .where((d) => d.isExclusiveSupported && (!requireBitPerfect || d.isBitPerfectSupported))
        .toList();
    if (candidates.isEmpty) return null;

    final current = _currentDevice;
    // 1. The current device, when it can do it.
    if (current != null) {
      final match = candidates.where((d) => d.id == current.id).firstOrNull;
      if (match != null) return match;

      // 2. A shared sink (a PipeWire sink, the system default): the hardware device of the same card.
      final sameCard = candidates
          .where(
            (d) =>
                (d.hardwareCard.isNotEmpty && containsIgnoreCase(current.name, d.hardwareCard)) ||
                (current.hardwareCard.isNotEmpty && containsIgnoreCase(d.name, current.hardwareCard)),
          )
          .firstOrNull;
      if (sameCard != null) return sameCard;
    }

    // 3. A USB DAC rather than HDMI or the motherboard's audio.
    final usb = candidates
        .where((d) => containsIgnoreCase(d.name, 'USB') || containsIgnoreCase(d.hardwareCard, 'USB'))
        .firstOrNull;
    if (usb != null) return usb;

    // 4. Any direct hardware device.
    return candidates.where((d) => d.driverType.contains('ALSA') || d.id.contains('hw:')).firstOrNull ??
        candidates.first;
  }

  /// Applies the current device and mode to the driver, and restarts playback in place if a track is playing.
  Future<void> _reinitializeOutput() async {
    final device = _currentDevice;
    if (device == null) return;

    // As it was before: Linux's sound server pauses the players of an output that goes, as one taken exclusively does.
    final playing = state == PlaybackState.playing;
    await _driver.initialize(device, exclusive: _isExclusiveMode, bitPerfect: _isBitPerfect);

    final track = _currentTrack;
    if (track != null && playing) {
      _playingAs = _converted(track);
      // It may have played from the cache so far, which takes no token: bit-perfect plays the original, not a conversion.
      if (_streamTokenProvider != null && fetches(track)) {
        final request = _request;
        await _refreshStreamToken();
        if (request != _request || _disposed) return;
      }
      final source = _resolveSource(track, _playingAs);
      if (source != null) {
        await _driver.play(source, track.format, currentPosition);
        _nextSource = null;
        unawaited(_measureOutput(_request));
        await _offerNext();
      }
    }
  }

  Future<void> _refreshStreamToken() async {
    try {
      final token = await _streamTokenProvider!();
      _streamToken = token == null || token.isEmpty ? null : token;
    } catch (e) {
      // Keep the token we have: it may still be valid, and if not the server's refusal is reported by playback.
      WiretuneLog.warn('AudioEngine', 'Could not refresh the stream token: $e');
    }
  }

  /// The file path of a local track; for a server track the downloaded copy, or else the stream URL with the stream
  /// token appended (through the [StreamCache], which gives its kept copy once it has one), [converted] to a quality.
  String? _resolveSource(Track track, StreamingQuality? converted) {
    final url = track.streamUrl;
    if (url == null || url.isEmpty) return track.filePath.isEmpty ? null : track.filePath;
    final copy = _offlineCopy?.call(track);
    if (copy != null) return copy;
    final token = _streamToken;
    final convert = converted == null ? null : 'format=opus&bitrate=${converted.kbps}';
    final query = [?convert, if (token != null) 'token=${Uri.encodeQueryComponent(token)}'];
    final upstream = query.isEmpty ? url : '$url${url.contains('?') ? '&' : '?'}${query.join('&')}';
    return _streamCache?.sourceFor(cacheKey(track, converted), _cacheExtension(track, converted), upstream) ?? upstream;
  }

  /// What a server track is kept as in the [StreamCache]: the track, its file's size and time (a changed file is
  /// another), and the quality it was converted to, if it was.
  static String cacheKey(Track track, StreamingQuality? converted) => [
    track.id,
    track.fileSizeBytes,
    track.fileModifiedAt?.millisecondsSinceEpoch ?? 0,
    if (converted != null) 'opus${converted.kbps}',
  ].join('-');

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final unsubscribe in _subscriptions) {
      unsubscribe();
    }
    await _driver.dispose();
  }
}
