import 'dart:async' show StreamSubscription, unawaited;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../models/models.dart';
import '../player/android_playback_bridge.dart';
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

  ZtTrack get track => queue[index];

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
  PlayerController({TrackUrlFetcher? urlFetcher})
      : _injectedUrlFetcher = urlFetcher;

  double _lastVolume = 0.8;
  final AndroidPlaybackBridge _bridge = AndroidPlaybackBridge();
  final TrackUrlFetcher? _injectedUrlFetcher;
  final PrepareSequence _prepareSequence = PrepareSequence();
  TrackUrlFetcher? _resolvedUrlFetcher;
  bool _urlFetcherResolved = false;

  @override
  PlayerState build() {
    if (_bridge.enabled) {
      final StreamSubscription<Map<String, dynamic>> subscription =
          _bridge.states.listen((Map<String, dynamic> event) {
        state = applyNativeState(state, event);
      });
      ref.onDispose(subscription.cancel);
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
  }

  void adjustVolume(double delta) => setVolume(state.volume + delta);

  void toggleMute() {
    if (state.volume > 0) {
      _lastVolume = state.volume;
      state = state.copyWith(volume: 0);
    } else {
      state = state.copyWith(volume: _lastVolume > 0 ? _lastVolume : 0.8);
    }
  }

  void togglePlay() {
    state = state.copyWith(playing: !state.playing);
    _dispatch(() => state.playing ? _bridge.play() : _bridge.pause());
  }

  void next() {
    final nextIndex = (state.index + 1) % state.queue.length;
    state = state.copyWith(index: nextIndex, positionMs: 0);
    _prepareAndroidQueue();
  }

  void previous() {
    final prevIndex =
        (state.index - 1 + state.queue.length) % state.queue.length;
    state = state.copyWith(index: prevIndex, positionMs: 0);
    _prepareAndroidQueue();
  }

  void playTrack(ZtTrack track) {
    final existing = state.queue.indexWhere((t) => t.id == track.id);
    if (existing >= 0) {
      state = state.copyWith(index: existing, playing: true, positionMs: 0);
    } else {
      state = PlayerState(
        queue: [...state.queue, track],
        index: state.queue.length,
        playing: true,
        volume: state.volume,
      );
    }
    _prepareAndroidQueue();
  }

  /// 跳到指定进度（毫秒）；本地先更新，Android 上再下发原生 seek。
  void seek(int ms) {
    final clamped = ms < 0 ? 0 : ms;
    state = state.copyWith(positionMs: clamped);
    _dispatch(() => _bridge.seek(clamped));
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
