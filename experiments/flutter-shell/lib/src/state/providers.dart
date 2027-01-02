import 'dart:async' show StreamSubscription, unawaited;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../models/models.dart';
import '../player/android_playback_bridge.dart';
import '../player/desktop_audio_engine.dart';
import '../player/media_session_reporter.dart';
import '../player/playback_url_fetcher.dart';
import 'account_providers.dart';

enum ZtView {
  library,
  explore,
  search,
  recent,
  liked,
  cloudDisk,
  dailyHistory,
  listeningStats,
  artist,
  album,
  localMusic,
  messages,
  settings,
  about,
}

/// 目标平台（Android 固定走手持端外壳）。测试里通过 override 指定平台。
final platformProvider =
    Provider<TargetPlatform>((ref) => defaultTargetPlatform);

final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.dark);

final activeViewProvider = StateProvider<ZtView>((ref) => ZtView.library);

/// 侧栏通知未读数（由消息页上报；0 时不显示角标）。
final notificationUnreadProvider = StateProvider<int>((ref) => 0);

class PlayerState {
  const PlayerState({
    required this.queue,
    required this.index,
    required this.playing,
    this.volume = 0.8,
    this.positionMs = 0,
    this.durationMs = 0,
    this.nativeConnected = false,
    this.buffering = false,
  });

  final List<ZtTrack> queue;
  final int index;
  final bool playing;

  /// 音量 0..1（对应原仓库 player.volume，键盘 ↑/↓/M 快捷键驱动）。
  final double volume;

  /// 原生播放进度/时长（毫秒）；非 Android 或未接入原生时保持 0。
  final int positionMs;
  final int durationMs;

  /// 原生 PlaybackService/MediaController 是否已连接，以及是否在缓冲。
  final bool nativeConnected;
  final bool buffering;

  /// 队列为空时的占位曲目，避免清空队列后读 `state.track` 越界。
  static const ZtTrack emptyTrack = ZtTrack(
    id: '',
    title: '未在播放',
    artist: '',
    album: '',
    duration: '0:00',
    coverColors: <Color>[Color(0xFF2C2C2E), Color(0xFF1C1C1E)],
    coverLabel: '♪',
  );

  bool get hasTrack => queue.isNotEmpty && index >= 0 && index < queue.length;

  ZtTrack get track => hasTrack ? queue[index] : emptyTrack;

  PlayerState copyWith({
    List<ZtTrack>? queue,
    int? index,
    bool? playing,
    double? volume,
    int? positionMs,
    int? durationMs,
    bool? nativeConnected,
    bool? buffering,
  }) {
    return PlayerState(
      queue: queue ?? this.queue,
      index: index ?? this.index,
      playing: playing ?? this.playing,
      volume: volume ?? this.volume,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      nativeConnected: nativeConnected ?? this.nativeConnected,
      buffering: buffering ?? this.buffering,
    );
  }
}

class PlayerController extends Notifier<PlayerState> {
  PlayerController({
    TrackUrlFetcher? urlFetcher,
    DesktopAudioEngine? desktopEngine,
    MediaSessionReporter? mediaSessionReporter,
  })  : _injectedUrlFetcher = urlFetcher,
        _injectedDesktopEngine = desktopEngine,
        _injectedMediaSessionReporter = mediaSessionReporter;

  double _lastVolume = 0.8;
  final AndroidPlaybackBridge _bridge = AndroidPlaybackBridge();
  final TrackUrlFetcher? _injectedUrlFetcher;
  final DesktopAudioEngine? _injectedDesktopEngine;
  final MediaSessionReporter? _injectedMediaSessionReporter;
  final PrepareSequence _prepareSequence = PrepareSequence();
  final PrepareSequence _desktopSequence = PrepareSequence();
  TrackUrlFetcher? _resolvedUrlFetcher;
  bool _urlFetcherResolved = false;
  DesktopAudioEngine? _desktopEngine;
  bool _desktopEngineResolved = false;
  MediaSessionReporter? _mediaSessionReporter;
  bool _mediaSessionResolved = false;
  bool _desktopHasMedia = false;
  bool _disposed = false;

  /// 桌面真实引擎：测试注入优先；否则仅在桌面运行时（非 Android/iOS、非 FLUTTER_TEST）创建。
  DesktopAudioEngine? get _desktop {
    if (!_desktopEngineResolved) {
      _desktopEngineResolved = true;
      _desktopEngine = _injectedDesktopEngine ??
          (isDesktopAudioRuntime ? MediaKitDesktopAudioEngine() : null);
    }
    return _desktopEngine;
  }

  /// 原生媒体会话上报器：注入优先；否则仅在桌面运行时创建。测试与 Android 下为 null，
  /// 于是所有上报路径整体短路（零副作用，也就不会去碰 `zt_core` 动态库）。
  MediaSessionReporter? get _mediaSession {
    if (!_mediaSessionResolved) {
      _mediaSessionResolved = true;
      _mediaSessionReporter = _injectedMediaSessionReporter ??
          (isDesktopAudioRuntime ? ZtCoreMediaSessionReporter() : null);
    }
    return _mediaSessionReporter;
  }

  @override
  PlayerState build() {
    _disposed = false;
    _desktopHasMedia = false;
    _mediaSessionResolved = false;
    _mediaSessionReporter = null;
    ref.onDispose(() {
      // 取消未触发的防抖 timer，并按 Rust 协议清空会话。
      // 保留 `_mediaSessionResolved = true`，免得 dispose 之后迟到的引擎流事件再懒创建一个。
      _mediaSessionReporter?.dispose();
      _mediaSessionReporter = null;
      _mediaSessionResolved = true;
    });
    if (_bridge.enabled) {
      final StreamSubscription<Map<String, dynamic>> subscription =
          _bridge.states.listen((Map<String, dynamic> event) {
        state = applyNativeState(state, event);
      });
      ref.onDispose(subscription.cancel);
    }
    final DesktopAudioEngine? engine = _desktop;
    if (engine != null) {
      final List<StreamSubscription<Object?>> subscriptions =
          <StreamSubscription<Object?>>[
        engine.positionStream.listen(
          (Duration position) {
            if (_disposed) return;
            state = state.copyWith(positionMs: durationToMs(position));
            _reportMediaPlayback();
          },
          onError: (Object _) {},
        ),
        engine.durationStream.listen(
          (Duration duration) {
            if (_disposed) return;
            final int ms = durationToMs(duration);
            if (ms <= 0) return;
            state = state.copyWith(durationMs: ms);
            // 时长变化在上报器里是「必发」条件，顺带把真实时长补给系统卡片。
            _reportMediaPlayback();
          },
          onError: (Object _) {},
        ),
        engine.playingStream.listen(
          (bool playing) {
            if (_disposed) return;
            state = state.copyWith(playing: playing);
            _reportMediaPlayback();
          },
          onError: (Object _) {},
        ),
        engine.completedStream.listen(
          (bool completed) {
            if (_disposed) return;
            if (completed) _onDesktopCompleted();
          },
          onError: (Object _) {},
        ),
      ];
      ref.onDispose(() {
        _disposed = true;
        for (final StreamSubscription<Object?> subscription in subscriptions) {
          unawaited(subscription.cancel());
        }
        unawaited(engine.dispose());
      });
    }
    return PlayerState(queue: ztTracks, index: 0, playing: false);
  }

  /// Android 播放路径取直链能力：优先用注入的 [_injectedUrlFetcher]（测试用），
  /// 否则懒读 `musicServiceProvider`。非 Android 不会调用到这里。
  TrackUrlFetcher? _resolveUrlFetcher() {
    final TrackUrlFetcher? injected = _injectedUrlFetcher;
    if (injected != null) return injected;
    if (!_urlFetcherResolved) {
      _urlFetcherResolved = true;
      try {
        _resolvedUrlFetcher =
            MusicServiceUrlFetcher(ref.read(musicServiceProvider)).fetch;
      } catch (_) {
        _resolvedUrlFetcher = null;
      }
    }
    return _resolvedUrlFetcher;
  }

  /// 仅 Android 下发原生命令；不 await、不抛异常，保证状态机先立即更新。
  void _dispatch(Future<void> Function() command) {
    if (!_bridge.enabled) return;
    unawaited(command());
  }

  /// 桌面真实引擎下发命令：引擎不可用或非桌面（测试未注入）时直接跳过。
  void _dispatchDesktop(
    Future<void> Function(DesktopAudioEngine engine) command,
  ) {
    final DesktopAudioEngine? engine = _desktop;
    if (engine == null || !engine.available) return;
    unawaited(_runDesktopCommand(engine, command));
  }

  Future<void> _runDesktopCommand(
    DesktopAudioEngine engine,
    Future<void> Function(DesktopAudioEngine engine) command,
  ) async {
    try {
      await command(engine);
    } catch (_) {
      // 引擎异常不向上冒泡，由 Dart 状态机兜底。
    }
  }

  /// 桌面切歌：状态先同步更新，再异步取当前曲目直链并交给引擎打开。
  /// 取不到直链（无核/未登录/失败）时不碰引擎；期间再次切歌则旧结果按序号丢弃。
  void _startDesktopCurrent() {
    final DesktopAudioEngine? engine = _desktop;
    if (engine == null) return;
    final List<ZtTrack> queue = state.queue;
    if (queue.isEmpty) return;
    final int index = state.index.clamp(0, queue.length - 1).toInt();
    final int sequence = _desktopSequence.begin();
    final ZtTrack current = queue[index];
    unawaited(_playDesktopCurrentAsync(engine, sequence, current));
  }

  Future<void> _playDesktopCurrentAsync(
    DesktopAudioEngine engine,
    int sequence,
    ZtTrack track,
  ) async {
    String? url;
    try {
      final TrackUrlFetcher? fetcher = _resolveUrlFetcher();
      url = fetcher == null ? null : await fetcher(track);
    } catch (_) {
      url = null;
    }
    if (_disposed || !_desktopSequence.isCurrent(sequence)) return;
    final String trimmed = url?.trim() ?? '';
    if (trimmed.isEmpty) return;
    if (!engine.available) return;
    _desktopHasMedia = true;
    await _runDesktopCommand(engine, (DesktopAudioEngine e) async {
      await e.setVolume(state.volume);
      await e.open(trimmed, play: state.playing);
    });
    if (_disposed || !_desktopSequence.isCurrent(sequence)) return;
    state = state.copyWith(nativeConnected: true);
    // 直链真正交给引擎了，此时把元数据补给系统卡片最有意义（引擎还没拿到轨道时
    // 上层已经先报过一次，重复的指纹会被上报器自己去重）。
    _reportMediaMetadata();
  }

  void _onDesktopCompleted() {
    final List<ZtTrack> queue = state.queue;
    if (queue.isEmpty) {
      _resetMediaSession();
      return;
    }
    if (queue.length > 1) {
      next();
      return;
    }
    state = state.copyWith(playing: false, positionMs: 0);
    _reportMediaPlayback();
    if (_desktopHasMedia) {
      _dispatchDesktop((DesktopAudioEngine engine) => engine.pause());
    }
  }

  /// 当前曲目 → 原生媒体会话元数据。没有上报器（测试/Android）时整体 no-op；
  /// 队列空则等价于「无可播曲目」，改发 reset。
  void _reportMediaMetadata() {
    final MediaSessionReporter? reporter = _mediaSession;
    if (reporter == null) return;
    final List<ZtTrack> queue = state.queue;
    if (queue.isEmpty) {
      reporter.reset();
      return;
    }
    final int index = state.index.clamp(0, queue.length - 1).toInt();
    final ZtTrack track = queue[index];
    reporter.updateMetadata(
      title: track.title,
      artist: track.artist,
      album: track.album,
      durationMs: _mediaDurationMs(),
      playing: state.playing,
      positionMs: state.positionMs,
    );
  }

  /// 当前播放态/进度 → 原生媒体会话。是否真的下发由上报器按阈值与防抖决定。
  void _reportMediaPlayback() {
    final MediaSessionReporter? reporter = _mediaSession;
    if (reporter == null) return;
    if (state.queue.isEmpty) {
      reporter.reset();
      return;
    }
    reporter.updatePlayback(
      playing: state.playing,
      positionMs: state.positionMs,
      durationMs: _mediaDurationMs(),
    );
  }

  /// 时长优先取引擎回报的 [PlayerState.durationMs]，为 0（刚切歌、引擎还没回报）时退回
  /// `ZtTrack.duration`（`m:ss`）的解析值——原版 `getMetadata()` 读的是 store 里的 duration，
  /// 同一个意思；喂 0 会让系统卡片停在 0:00。
  int _mediaDurationMs() {
    if (state.durationMs > 0) return state.durationMs;
    final List<ZtTrack> queue = state.queue;
    if (queue.isEmpty) return 0;
    final int index = state.index.clamp(0, queue.length - 1).toInt();
    return parseDurationMs(queue[index].duration);
  }

  void _resetMediaSession() {
    _mediaSession?.reset();
  }

  /// Android 切歌准备：状态先同步更新（UI 不阻塞），再异步取当前曲目直链并下发队列。
  /// 只取当前曲目直链，其余队列项 url 留空由原生 `StreamResolver` 解析；
  /// 取直链失败仍下发队列；期间再次切歌则旧结果按序号丢弃。
  void _prepareAndroidQueue() {
    if (!_bridge.enabled) return;
    final List<ZtTrack> queue = state.queue;
    if (queue.isEmpty) return;
    final int index = state.index.clamp(0, queue.length - 1).toInt();
    final int sequence = _prepareSequence.begin();
    final ZtTrack current = queue[index];
    unawaited(_prepareAndroidQueueAsync(sequence, queue, index, current));
  }

  Future<void> _prepareAndroidQueueAsync(
    int sequence,
    List<ZtTrack> queue,
    int index,
    ZtTrack current,
  ) async {
    final Map<String, String>? urls = await fetchCurrentTrackUrlMap(
      current,
      fetcher: _resolveUrlFetcher(),
      isStale: () => !_prepareSequence.isCurrent(sequence),
    );
    if (urls == null || !_prepareSequence.isCurrent(sequence)) return;
    await _bridge.prepareQueue(
      queue,
      index,
      playWhenReady: state.playing,
      urls: urls,
    );
  }

  void setVolume(double value) {
    final clamped = value.clamp(0.0, 1.0).toDouble();
    if (clamped > 0) _lastVolume = clamped;
    state = state.copyWith(volume: clamped);
    _dispatchDesktop(
      (DesktopAudioEngine engine) => engine.setVolume(clamped),
    );
  }

  void adjustVolume(double delta) => setVolume(state.volume + delta);

  void toggleMute() {
    if (state.volume > 0) {
      _lastVolume = state.volume;
      state = state.copyWith(volume: 0);
    } else {
      state = state.copyWith(volume: _lastVolume > 0 ? _lastVolume : 0.8);
    }
    _dispatchDesktop(
      (DesktopAudioEngine engine) => engine.setVolume(state.volume),
    );
  }

  void togglePlay() {
    if (!state.hasTrack) return;
    state = state.copyWith(playing: !state.playing);
    _reportMediaPlayback();
    _dispatch(() => state.playing ? _bridge.play() : _bridge.pause());
    _dispatchDesktop((DesktopAudioEngine engine) async {
      if (!_desktopHasMedia) return;
      if (state.playing) {
        await engine.play();
      } else {
        await engine.pause();
      }
    });
  }

  void next() {
    if (state.queue.isEmpty) return;
    final nextIndex = (state.index + 1) % state.queue.length;
    state = state.copyWith(index: nextIndex, positionMs: 0, durationMs: 0);
    _prepareAndroidQueue();
    _startDesktopCurrent();
    _reportMediaMetadata();
  }

  void previous() {
    if (state.queue.isEmpty) return;
    final prevIndex =
        (state.index - 1 + state.queue.length) % state.queue.length;
    state = state.copyWith(index: prevIndex, positionMs: 0, durationMs: 0);
    _prepareAndroidQueue();
    _startDesktopCurrent();
    _reportMediaMetadata();
  }

  /// 整张列表入列并从 [startIndex] 起播，对应原版「播放全部 / 随机播放 / 喜欢大卡播放」。
  /// 与 [playTrack] 的分工：playTrack 是单曲语义（命中现队列则跳位、否则追加到队尾），
  /// playQueue 用 [tracks] 整体替换队列。空列表直接返回——不动状态也不碰引擎，
  /// 免得把队列清空后 `track` getter 越界。
  /// 副作用顺序与 playTrack 一致：先同步换 state（UI 不阻塞），再下发 Android 队列、
  /// 桌面引擎取当前曲目直链、上报媒体元数据；进度/时长/原生连接态随新队列归零重建。
  void playQueue(List<ZtTrack> tracks, {int startIndex = 0}) {
    if (tracks.isEmpty) return;
    final int start = startIndex.clamp(0, tracks.length - 1).toInt();
    state = PlayerState(
      queue: List<ZtTrack>.of(tracks),
      index: start,
      playing: true,
      volume: state.volume,
    );
    _prepareAndroidQueue();
    _startDesktopCurrent();
    _reportMediaMetadata();
  }

  void playTrack(ZtTrack track) {
    final existing = state.queue.indexWhere((t) => t.id == track.id);
    if (existing >= 0) {
      state = state.copyWith(
        index: existing,
        playing: true,
        positionMs: 0,
        durationMs: 0,
      );
    } else {
      state = PlayerState(
        queue: [...state.queue, track],
        index: state.queue.length,
        playing: true,
        volume: state.volume,
      );
    }
    _prepareAndroidQueue();
    _startDesktopCurrent();
    _reportMediaMetadata();
  }

  /// 按下标移除队列中的单曲；保持当前曲目索引一致，移空时退回空态。
  /// 移除的是当前曲目时接着播放补位的那首（DEV `removeQueueItem` → `playTrack`）。
  ///
  /// 非当前曲目的增删与排序只改 Dart 队列：桌面切歌由 Dart 驱动，无需通知引擎；
  /// Android 原生服务自持队列且没有增量接口，所以队列面板在 Android 上不提供编辑入口。
  bool removeQueueItem(int index) {
    final List<ZtTrack> current = state.queue;
    if (index < 0 || index >= current.length) return false;
    final List<ZtTrack> nextQueue = List<ZtTrack>.of(current)..removeAt(index);
    if (nextQueue.isEmpty) {
      clearQueue();
      return true;
    }
    final bool removedCurrent = index == state.index;
    final int nextIndex = removedCurrent
        ? index.clamp(0, nextQueue.length - 1).toInt()
        : (index < state.index ? state.index - 1 : state.index);
    state = state.copyWith(
      queue: nextQueue,
      index: nextIndex,
      playing: removedCurrent ? true : state.playing,
      positionMs: removedCurrent ? 0 : state.positionMs,
      durationMs: removedCurrent ? 0 : state.durationMs,
    );
    if (removedCurrent) {
      _prepareAndroidQueue();
      _startDesktopCurrent();
      _reportMediaMetadata();
    }
    return true;
  }

  /// 在指定下标插回曲目（用于移除后撤销）。只恢复这一行：不重播、不切走正在播放的曲目
  /// （DEV `queue-edits.svelte.ts` 的 `undo`）；队列原本为空时它成为当前曲目但不自动播放。
  void insertQueueItem(int index, ZtTrack track) {
    final List<ZtTrack> nextQueue = List<ZtTrack>.of(state.queue);
    final int target = index.clamp(0, nextQueue.length).toInt();
    final bool wasEmpty = nextQueue.isEmpty;
    nextQueue.insert(target, track);
    final int nextIndex = wasEmpty
        ? target
        : (target <= state.index ? state.index + 1 : state.index);
    state = state.copyWith(
      queue: nextQueue,
      index: nextIndex,
    );
    if (wasEmpty) {
      _prepareAndroidQueue();
      _startDesktopCurrent();
      _reportMediaMetadata();
    }
  }

  /// 拖动或键盘调整队列顺序，同时让当前曲目索引跟随移动。
  bool moveQueueItem(int from, int to) {
    final List<ZtTrack> current = state.queue;
    if (from < 0 ||
        from >= current.length ||
        to < 0 ||
        to >= current.length ||
        from == to) {
      return false;
    }
    final List<ZtTrack> nextQueue = List<ZtTrack>.of(current);
    final ZtTrack moved = nextQueue.removeAt(from);
    nextQueue.insert(to, moved);
    int nextIndex = state.index;
    if (from == nextIndex) {
      nextIndex = to;
    } else if (from < nextIndex && to >= nextIndex) {
      nextIndex -= 1;
    } else if (from > nextIndex && to <= nextIndex) {
      nextIndex += 1;
    }
    state = state.copyWith(queue: nextQueue, index: nextIndex);
    return true;
  }

  /// 清空播放队列并停止当前播放。
  void clearQueue() {
    // 作废在途的取链请求，否则清空后旧曲目仍会被引擎打开。
    _desktopSequence.begin();
    _prepareSequence.begin();
    state = PlayerState(
      queue: const <ZtTrack>[],
      index: -1,
      playing: false,
      volume: state.volume,
    );
    _dispatch(() => _bridge.pause());
    _dispatchDesktop((DesktopAudioEngine engine) async {
      if (!_desktopHasMedia) return;
      await engine.pause();
    });
    _resetMediaSession();
  }

  /// 跳到指定进度（毫秒）；本地先更新，Android 上再下发原生 seek，桌面交给引擎。
  void seek(int ms) {
    final clamped = ms < 0 ? 0 : ms;
    state = state.copyWith(positionMs: clamped);
    _reportMediaPlayback();
    _dispatch(() => _bridge.seek(clamped));
    _dispatchDesktop(
      (DesktopAudioEngine engine) => engine.seek(msToDuration(clamped)),
    );
  }
}

final playerProvider =
    NotifierProvider<PlayerController, PlayerState>(PlayerController.new);

class PlaylistSelection {
  const PlaylistSelection(this.playlist);
  final ZtPlaylist playlist;
}

final openedPlaylistProvider = StateProvider<ZtPlaylist?>((ref) => null);

/// 当前打开的私信会话（对方昵称）；null 表示显示通知列表。
final openedChatProvider = StateProvider<String?>((ref) => null);
