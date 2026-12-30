import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../models/models.dart';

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
  });

  final List<ZtTrack> queue;
  final int index;
  final bool playing;

  ZtTrack get track => queue[index];

  PlayerState copyWith({List<ZtTrack>? queue, int? index, bool? playing}) {
    return PlayerState(
      queue: queue ?? this.queue,
      index: index ?? this.index,
      playing: playing ?? this.playing,
    );
  }
}

class PlayerController extends Notifier<PlayerState> {
  @override
  PlayerState build() {
    return PlayerState(queue: ztTracks, index: 0, playing: false);
  }

  void togglePlay() {
    state = state.copyWith(playing: !state.playing);
  }

  void next() {
    final nextIndex = (state.index + 1) % state.queue.length;
    state = state.copyWith(index: nextIndex);
  }

  void previous() {
    final prevIndex =
        (state.index - 1 + state.queue.length) % state.queue.length;
    state = state.copyWith(index: prevIndex);
  }

  void playTrack(ZtTrack track) {
    final existing = state.queue.indexWhere((t) => t.id == track.id);
    if (existing >= 0) {
      state = state.copyWith(index: existing, playing: true);
    } else {
      state = PlayerState(
        queue: [...state.queue, track],
        index: state.queue.length,
        playing: true,
      );
    }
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
