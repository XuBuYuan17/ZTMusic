import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/player/fallback.dart';
import 'package:zt_flutter_exp/src/player/queue.dart';
import 'package:zt_flutter_exp/src/player/url_resolver.dart';
import 'package:zt_flutter_exp/src/models/models.dart';

/// 假音源：按 `档位|是否unblock` 回灌预置响应，并记录调用顺序。
class _FakeFetcher extends UrlFetcher {
  _FakeFetcher(
    this.responses, {
    this.matchPayload,
    this.legacyPayload,
    this.throwing = const <String>{},
    this.onFetch,
  });

  final Map<String, Map<String, dynamic>?> responses;
  final Map<String, dynamic>? matchPayload;
  final Map<String, dynamic>? legacyPayload;
  final Set<String> throwing;
  final void Function(String key)? onFetch;

  final List<String> calls = <String>[];
  int matchCalls = 0;
  int legacyCalls = 0;

  @override
  Future<Map<String, dynamic>?> fetch(ZtTrack track, String quality,
      {bool unblock = false}) async {
    final String key = '$quality|${unblock ? 1 : 0}';
    calls.add(key);
    if (throwing.contains(key)) throw StateError('network down: $key');
    onFetch?.call(key);
    return responses[key];
  }

  @override
  Future<Map<String, dynamic>?> fetchMatch(ZtTrack track) async {
    matchCalls++;
    return matchPayload;
  }

  @override
  Future<Map<String, dynamic>?> fetchLegacy(ZtTrack track) async {
    legacyCalls++;
    return legacyPayload;
  }
}

class _FakeStore extends UrlCacheStore {
  final Map<String, UrlCacheEntry> entries = <String, UrlCacheEntry>{};
  final List<String> saved = <String>[];
  final List<String> removed = <String>[];
  int loads = 0;
  bool failLoad = false;

  @override
  Future<UrlCacheEntry?> load(String trackId) async {
    loads++;
    if (failLoad) throw StateError('db locked');
    return entries[trackId];
  }

  @override
  Future<void> save(String trackId, UrlCacheEntry entry) async {
    saved.add(trackId);
    entries[trackId] = entry;
  }

  @override
  Future<void> remove(String trackId, {String? url}) async {
    final String? target = url;
    removed.add(target == null ? trackId : '$trackId|$target');
    final UrlCacheEntry? entry = entries[trackId];
    if (target == null) {
      entries.remove(trackId);
      return;
    }
    if (entry == null) return;
    final List<String> rest =
        entry.urls.where((String item) => item != target).toList();
    if (rest.isEmpty) {
      entries.remove(trackId);
      return;
    }
    entries[trackId] = UrlCacheEntry(
      urls: rest,
      expiresAt: entry.expiresAt,
      level: entry.level,
      source: entry.source,
      isTrial: entry.isTrial,
      loudnessAttenuationDb: entry.loudnessAttenuationDb,
    );
  }
}

class _FakeClock {
  _FakeClock(this.now);

  DateTime now;

  DateTime read() => now;

  void advance(Duration by) {
    now = now.add(by);
  }
}

ZtTrack _track(String id) => ZtTrack(
      id: id,
      title: '曲目 $id',
      artist: '歌手',
      album: '专辑',
      duration: '3:00',
      coverColors: const [],
      coverLabel: '',
    );

List<QueueTrack> _songs(int count, [int offset = 0]) {
  return <QueueTrack>[
    for (int i = offset; i < offset + count; i++)
      QueueTrack(
        id: 't$i',
        name: 'Track $i',
        artists: const <QueueArtist>[],
        album: const QueueAlbum(name: 'Album', picUrl: ''),
        durationMs: 1000 + i,
        picUrl: '',
      ),
  ];
}

List<String> idsOf(List<QueueTrack> tracks) =>
    tracks.map((QueueTrack track) => track.id).toList();

void main() {
  group('FallbackMachine —— URL 候选遍历', () {
    test('空列表与脏输入直接耗尽', () {
      expect(FallbackMachine(<String>[]).next().isExhausted, isTrue);
      expect(FallbackMachine(null).next().status, FallbackStatus.exhausted);
      final FallbackMachine dirty =
          FallbackMachine(<Object?>['', '   ', 42, null, 'https://a']);
      expect(dirty.length, 1);
      expect(dirty.next().url, 'https://a');
      expect(dirty.next().isExhausted, isTrue);
    });

    test('按顺序遍历候选，走完即耗尽且不回绕', () {
      final FallbackMachine machine =
          FallbackMachine(<String>['https://a', 'https://b', 'https://c']);
      expect(machine.next().url, 'https://a');
      expect(machine.next().url, 'https://b');
      expect(machine.next().url, 'https://c');
      expect(machine.next().isExhausted, isTrue);
      expect(machine.next().isExhausted, isTrue);
    });

    test('fillPending 期间返回 waiting，取消后才算耗尽', () {
      final FallbackMachine machine = FallbackMachine(<String>['https://a']);
      machine.setFillPending(true);
      expect(machine.next().url, 'https://a');
      expect(machine.next().isWaiting, isTrue);
      machine.setFillPending(false);
      machine.setFillPending(true);
      expect(machine.next().isWaiting, isTrue);
      machine.cancelFill();
      expect(machine.next().isExhausted, isTrue);
    });

    test('updateUrls 复位游标、清掉等待并允许重试同名 URL', () {
      final FallbackMachine machine = FallbackMachine(<String>['https://a']);
      expect(machine.next().url, 'https://a');
      machine.setFillPending(true);
      machine.updateUrls(<String>['https://b', 'https://c']);
      expect(machine.fillPending, isFalse);
      expect(machine.next().url, 'https://b');
      expect(machine.next().url, 'https://c');
      expect(machine.next().isExhausted, isTrue);

      machine.markFailed('https://b');
      expect(machine.hasFailedUrl('https://b'), isTrue);
      machine.updateUrls(<String>['https://b']);
      expect(machine.hasFailedUrl('https://b'), isFalse);
      expect(machine.failures, 0);
      expect(machine.next().url, 'https://b');
    });

    test('移除中段候选后跳过它', () {
      final FallbackMachine machine =
          FallbackMachine(<String>['https://a', 'https://b', 'https://c']);
      expect(machine.next().url, 'https://a');
      machine.removeUrl('https://b');
      expect(machine.getUrls(), <String>['https://a', 'https://c']);
      expect(machine.next().url, 'https://c');
      expect(machine.next().isExhausted, isTrue);
    });

    test('移除当前失败项后游标自动校正', () {
      final FallbackMachine machine =
          FallbackMachine(<String>['https://a', 'https://b']);
      expect(machine.next().url, 'https://a');
      machine.markFailed('https://a');
      expect(machine.index, -1);
      expect(machine.next().url, 'https://b');
      // 移除列表里根本没有的地址：只记失败，不动游标和列表。
      machine.removeUrl('https://nope');
      expect(machine.getUrls(), <String>['https://b']);
      expect(machine.currentUrl, 'https://b');
      expect(machine.failures, 2);
      expect(machine.hasFailedUrl('https://nope'), isTrue);
    });

    test('mergeUrls 不回填失败项、不回退游标', () {
      final FallbackMachine machine = FallbackMachine(<String>['https://expired']);
      expect(machine.next().url, 'https://expired');
      machine.setFillPending(true);
      machine.markFailed('https://expired');
      expect(machine.next().isWaiting, isTrue);

      machine.mergeUrls(<String>['https://expired', 'https://fresh']);
      expect(machine.getUrls(), <String>['https://fresh']);
      expect(machine.next().url, 'https://fresh');

      machine.mergeUrls(<String>['https://fresh', 'https://next']);
      expect(machine.next().url, 'https://next');
      machine.setFillPending(false);
      expect(machine.next().isExhausted, isTrue);
    });

    test('连续失败达到上限后要求停止自动跳歌', () {
      final FallbackMachine machine = FallbackMachine(
          <String>['https://a', 'https://b', 'https://c', 'https://d']);
      machine.next();
      machine.markFailed('https://a');
      machine.next();
      machine.markFailed('https://b');
      expect(machine.failureLimitReached, isFalse);
      machine.next();
      machine.markFailed('https://c');
      expect(machine.failureLimitReached, isTrue);
      expect(machine.failures, 3);
      expect(machine.getUrls(), <String>['https://d']);
      expect(machine.next().url, 'https://d');
    });

    test('getUrls 返回副本，state 是快照', () {
      final FallbackMachine machine = FallbackMachine(<String>['https://a', 'https://b']);
      machine.next();
      machine.getUrls().add('https://c');
      expect(machine.length, 2);

      final FallbackState state = machine.state;
      expect(state.index, 0);
      expect(state.total, 2);
      expect(state.fillPending, isFalse);
      expect(state.attempts, 1);
      expect(state.failures, 0);
      expect(state.urls, <String>['https://a', 'https://b']);
    });

    test('耗尽回调只在瞬间触发一次', () {
      int calls = 0;
      int totalAtCall = -1;
      final FallbackMachine machine = FallbackMachine(
        <String>['https://a'],
        onExhausted: (FallbackState state) {
          calls++;
          totalAtCall = state.total;
        },
      );
      expect(machine.next().isPlaying, isTrue);
      expect(calls, 0);
      expect(machine.next().isExhausted, isTrue);
      expect(machine.next().isExhausted, isTrue);
      expect(calls, 1);
      expect(totalAtCall, 1);

      machine.mergeUrls(<String>['https://b']);
      expect(machine.next().url, 'https://b');
      expect(machine.next().isExhausted, isTrue);
      expect(calls, 2);
    });
  });

  group('Queue —— 紧凑模型', () {
    test('compactTrack 容错并保留本地/WebDAV 定位字段', () {
      final QueueTrack? local = QueueTrack.compact(<String, dynamic>{
        'id': 'local:1234',
        'localId': 'local:1234',
        'source': 'local',
        'name': '本地歌曲',
        'ar': <Object?>[
          <String, dynamic>{'id': 'a1', 'name': '歌手'},
          <String, dynamic>{'name': '没有 id'},
          5,
        ],
        'al': <String, dynamic>{
          'id': 99,
          'name': '专辑',
          'picUrl': 'http://p3.music.126.net/cover.jpg',
        },
        'dt': 120000,
        'fileName': 'song.mp3',
        'relativePath': 'album/song.mp3',
        'mime': 'audio/mpeg',
        'fileSize': 2048,
      });
      expect(local, isNotNull);
      expect(local!.source, 'local');
      expect(local.localId, 'local:1234');
      expect(local.webdavId, 'local:1234');
      expect(local.artists.length, 1);
      expect(local.artistText, '歌手');
      expect(local.album.id, '99');
      // 网易云图片：http 升 https + pN 归一到 p1
      expect(local.picUrl, 'https://p1.music.126.net/cover.jpg');
      expect(local.album.picUrl, local.picUrl);
      expect(local.durationMs, 120000);
      expect(local.fileName, 'song.mp3');
      expect(local.fileSize, 2048);
      expect(local.identity, 'local|local:1234');
      expect(local.sameAs(local), isTrue);

      expect(QueueTrack.compact(null), isNull);
      expect(QueueTrack.compact('oops'), isNull);
      final QueueTrack? bare =
          QueueTrack.compact(<String, dynamic>{'id': '', 'duration': 30});
      expect(bare, isNotNull);
      expect(bare!.durationMs, 30);
      expect(bare.picUrl, '');
      expect(bare.identity, isNull);
      expect(bare.sameAs(local), isFalse);

      // 脏 source 不认：bilibili 必须是 BV 号形态。
      final QueueTrack? fake = QueueTrack.compact(
          <String, dynamic>{'id': '123', 'name': 'x', 'source': 'bilibili'});
      expect(fake!.source, isNull);
      final QueueTrack? bv = QueueTrack.compact(<String, dynamic>{
        'id': 'BV1xx411c7mD',
        'name': 'x',
        'source': 'bilibili',
      });
      expect(bv!.source, 'bilibili');
    });

    test('compactQueue 按上限截断且丢掉非法项', () {
      expect(compactQueue(null), isEmpty);
      expect(compactQueue(<Object?>[null, 'x', <String, dynamic>{'id': '1'}]).length, 1);
      expect(compactQueue(_songs(maxQueueLength + 100)).length, maxQueueLength);
    });
  });

  group('Queue —— 增删改', () {
    test('替换队列时以选中曲为中心开窗', () {
      final QueueController beginning = QueueController(tracks: _songs(1000));
      expect(beginning.length, maxQueueLength);
      expect(beginning.index, 0);
      expect(beginning.tracks.first.id, 't0');

      final QueueController middle =
          QueueController(tracks: _songs(1000), startIndex: 500);
      expect(middle.current!.id, 't500');
      expect(middle.tracks.first.id, 't250');
      expect(middle.tracks.last.id, 't749');
      expect(middle.peekNext(), isNot(middle.index));
      expect(middle.tracks[middle.peekNext()].id, 't501');
      expect(middle.tracks[middle.peekPrev()].id, 't499');

      final QueueController end =
          QueueController(tracks: _songs(600), startIndex: 599);
      expect(end.length, maxQueueLength);
      expect(end.index, maxQueueLength - 1);
      expect(end.current!.id, 't599');

      final QueueController sparse = QueueController(
          tracks: <Object?>[null, <String, dynamic>{'id': '1'}, {'id': '2'}],
          startIndex: 1);
      expect(sparse.current!.id, '1');

      final QueueController empty = QueueController();
      expect(empty.length, 0);
      expect(empty.index, -1);
      expect(empty.current, isNull);
      expect(empty.peekNext(), -1);
      expect(empty.peekPrev(), -1);
      expect(empty.advanceNext(), -1);
    });

    test('insertNext 插到当前之后，insertAt 越界按首尾裁剪', () {
      final QueueController controller = QueueController(tracks: _songs(3));
      expect(controller.index, 0);
      expect(controller.insertNext(<String, dynamic>{'id': 'next', 'name': '下一首'}),
          isTrue);
      expect(idsOf(controller.tracks), <String>['t0', 'next', 't1', 't2']);
      expect(controller.index, 0);
      expect(controller.tracks[controller.peekNext()].id, 'next');

      expect(controller.insertAt(999, <String, dynamic>{'id': 'tail'}), isTrue);
      expect(controller.tracks.last.id, 'tail');
      expect(controller.index, 0);
      expect(controller.insertAt(0, <String, dynamic>{'id': 'head'}), isTrue);
      expect(controller.tracks.first.id, 'head');
      // 插到当前之前会把当前索引顶后一格，播的还是同一首。
      expect(controller.current!.id, 't0');

      expect(controller.insertNext(null), isFalse);
      expect(controller.insertNext(<String, dynamic>{}), isFalse);

      final QueueController fresh = QueueController();
      expect(fresh.insertAt(7, <String, dynamic>{'id': 'only'}), isTrue);
      expect(fresh.index, 0);
      expect(fresh.current!.id, 'only');
    });

    test('删除当前曲目顶上同位置下一首，删末项退到前一首', () {
      final QueueController controller = QueueController(tracks: _songs(4));
      controller.selectTrack(controller.tracks[1], 1);
      expect(controller.index, 1);
      expect(controller.removeAt(1), isTrue);
      expect(controller.index, 1);
      expect(controller.current!.id, 't2');
      expect(controller.shuffleState.isEmpty, isTrue);

      expect(controller.removeAt(9), isFalse);
      expect(controller.removeAt(-1), isFalse);

      // 删当前之前的项，当前索引左移但仍指向同一首。
      expect(controller.removeAt(0), isTrue);
      expect(controller.index, 0);
      expect(controller.current!.id, 't2');

      final QueueController tail = QueueController(tracks: _songs(4));
      tail.selectTrack(tail.tracks[3], 3);
      tail.removeAt(3);
      expect(tail.index, 2);
      expect(tail.current!.id, 't2');
      tail.removeAt(2);
      tail.removeAt(1);
      tail.removeAt(0);
      expect(tail.length, 0);
      expect(tail.index, -1);
      expect(tail.current, isNull);
    });

    test('移动条目时当前曲目跟着自己走', () {
      final QueueController controller = QueueController(tracks: _songs(5));
      controller.selectTrack(controller.tracks[1], 1);
      controller.shuffleState.order.addAll(<int>[4, 3, 2, 1, 0]);
      controller.shuffleState.position = 2;
      expect(controller.moveItem(1, 3), isTrue);
      expect(controller.index, 3);
      expect(controller.current!.id, 't1');
      expect(controller.tracks[3].id, 't1');
      // 重排让旧的随机顺序失效。
      expect(controller.shuffleState.isEmpty, isTrue);

      final QueueController crossed = QueueController(tracks: _songs(5));
      crossed.selectTrack(crossed.tracks[2], 2);
      expect(crossed.moveItem(0, 4), isTrue);
      expect(crossed.index, 1);
      expect(crossed.current!.id, 't2');

      expect(crossed.moveItem(2, 2), isFalse);
      expect(crossed.moveItem(9, 0), isFalse);
      expect(crossed.moveItem(0, 9), isFalse);
    });

    test('追加曲目受容量约束，随机区段插入不产生脏下标', () {
      final QueueController controller = QueueController(tracks: _songs(5));
      controller.selectTrack(controller.tracks[4], 4);
      expect(controller.append(_songs(3, 100)), 3);
      expect(controller.length, 8);
      expect(controller.index, 4);
      expect(controller.current!.id, 't4');
      expect(controller.tracks.last.id, 't102');
      expect(controller.append(<Object?>[]), 0);

      final QueueController full = QueueController(tracks: _songs(maxQueueLength));
      full.selectTrack(full.tracks[maxQueueLength - 1], maxQueueLength - 1);
      expect(full.append(_songs(10, 1000)), 0);
      expect(full.length, maxQueueLength);

      final QueueController shuffled = QueueController(
        tracks: _songs(4),
        mode: PlayMode.shuffle,
        random: math.Random(11),
      );
      shuffled.advanceNext();
      final List<int> before = List<int>.from(shuffled.shuffleState.order);
      final int position = shuffled.shuffleState.position;
      expect(shuffled.append(_songs(2, 10)), 2);
      expect(shuffled.shuffleState.order.length, 6);
      expect(shuffled.shuffleState.order.toSet().length, 6);
      expect(shuffled.shuffleState.order.every((int i) => i >= 0 && i < 6), isTrue);
      expect(shuffled.shuffleState.order.sublist(0, position + 1),
          before.sublist(0, position + 1));
    });

    test('点播与队列不一致时退化成单曲队列', () {
      final QueueController controller = QueueController(tracks: _songs(3));
      controller.selectTrack(controller.tracks[1], 1);
      expect(controller.index, 1);
      controller.selectTrack(controller.tracks[1], 1);
      expect(controller.length, 3);

      controller.selectTrack(_songs(1, 77)[0], 1);
      expect(controller.length, 1);
      expect(controller.index, 0);
      expect(controller.current!.id, 't77');
    });

    test('随机游标不在所点曲目上时只清历史、保留队列', () {
      final QueueController controller =
          QueueController(tracks: _songs(3), mode: PlayMode.shuffle);
      controller.shuffleState.order.addAll(<int>[2, 0, 1]);
      controller.shuffleState.position = 0;

      controller.selectTrack(controller.tracks[2], 2);
      expect(controller.index, 2);
      expect(controller.shuffleState.position, 0);

      controller.selectTrack(controller.tracks[0], 0);
      expect(controller.index, 0);
      expect(controller.length, 3);
      expect(controller.shuffleState.isEmpty, isTrue);
    });
  });

  group('Queue —— 播放模式下的索引推进', () {
    test('列表循环首尾环绕', () {
      final QueueController controller = QueueController(tracks: _songs(3));
      expect(controller.peekNext(), 1);
      expect(controller.advanceNext(), 1);
      expect(controller.advanceNext(), 2);
      expect(controller.peekNext(), 0);
      expect(controller.advanceNext(), 0);
      expect(controller.peekPrev(), 2);
      expect(controller.advancePrev(), 2);
      expect(controller.index, 2);
    });

    test('单曲循环停在原地', () {
      final QueueController controller =
          QueueController(tracks: _songs(3), mode: PlayMode.repeat);
      controller.selectTrack(controller.tracks[1], 1);
      expect(controller.peekNext(), 1);
      expect(controller.advanceNext(), 1);
      expect(controller.current!.id, 't1');
      expect(controller.shuffleState.isEmpty, isTrue);
    });

    test('随机 peek 幂等，commit 之后才前进', () {
      final ShuffleState state = ShuffleState();
      final math.Random random = math.Random(2026);
      final int first = nextQueueIndex(
        currentIndex: 0,
        queueLength: 6,
        mode: PlayMode.shuffle,
        shuffleState: state,
        random: random,
      );
      expect(
          nextQueueIndex(
            currentIndex: 0,
            queueLength: 6,
            mode: PlayMode.shuffle,
            shuffleState: state,
            random: random,
          ),
          first);
      expect(state.position, -1);
      expect(state.order.length, 6);

      commitNextIndex(mode: PlayMode.shuffle, shuffleState: state);
      expect(state.position, 0);
      final int second = nextQueueIndex(
        currentIndex: first,
        queueLength: 6,
        mode: PlayMode.shuffle,
        shuffleState: state,
        random: random,
      );
      expect(second, isNot(first));
      expect(second, state.order[1]);
    });

    test('随机一轮覆盖全部下标且不立刻重复当前曲', () {
      final int queueLength = 8;
      final ShuffleState state = ShuffleState();
      final math.Random random = math.Random(7);
      int current = 0;
      final List<int> visited = <int>[];
      for (int i = 0; i < queueLength; i++) {
        final int idx = nextQueueIndex(
          currentIndex: current,
          queueLength: queueLength,
          mode: PlayMode.shuffle,
          shuffleState: state,
          random: random,
        );
        commitNextIndex(mode: PlayMode.shuffle, shuffleState: state);
        visited.add(idx);
        current = idx;
      }
      expect(visited.length, queueLength);
      expect(visited.toSet().length, queueLength);
      expect(visited.first, isNot(0));
      expect(visited.every((int i) => i >= 0 && i < queueLength), isTrue);

      for (int trial = 0; trial < 30; trial++) {
        final int idx = nextQueueIndex(
          currentIndex: 2,
          queueLength: 4,
          mode: PlayMode.shuffle,
          shuffleState: ShuffleState(),
          random: math.Random(trial),
        );
        expect(idx, isNot(2));
      }
    });

    test('走完一轮或队列变短都触发重新洗牌', () {
      final ShuffleState state = ShuffleState();
      final math.Random random = math.Random(5);
      for (int i = 0; i < 4; i++) {
        nextQueueIndex(
          currentIndex: 0,
          queueLength: 4,
          mode: PlayMode.shuffle,
          shuffleState: state,
          random: random,
        );
        commitNextIndex(mode: PlayMode.shuffle, shuffleState: state);
      }
      expect(state.position, 3);
      nextQueueIndex(
        currentIndex: 0,
        queueLength: 4,
        mode: PlayMode.shuffle,
        shuffleState: state,
        random: random,
      );
      expect(state.position, -1);
      expect(state.order.length, 4);

      final ShuffleState shrink = ShuffleState();
      nextQueueIndex(
        currentIndex: 0,
        queueLength: 5,
        mode: PlayMode.shuffle,
        shuffleState: shrink,
        random: random,
      );
      commitNextIndex(mode: PlayMode.shuffle, shuffleState: shrink);
      final int idx = nextQueueIndex(
        currentIndex: 0,
        queueLength: 3,
        mode: PlayMode.shuffle,
        shuffleState: shrink,
        random: random,
      );
      expect(shrink.order.length, 3);
      expect(idx, inInclusiveRange(0, 2));

      expect(
          nextQueueIndex(
              currentIndex: 0,
              queueLength: 1,
              mode: PlayMode.shuffle,
              shuffleState: ShuffleState()),
          0);
      expect(
          nextQueueIndex(
              currentIndex: 0,
              queueLength: 5,
              mode: PlayMode.shuffle,
              random: math.Random(3)),
          inInclusiveRange(0, 4));
      expect(nextQueueIndex(currentIndex: 3, queueLength: 0, mode: PlayMode.list), -1);
    });

    test('随机模式上一首按已播历史回退，下一首原路返回', () {
      final ShuffleState state = ShuffleState();
      final math.Random random = math.Random(3);
      final int first = nextQueueIndex(
        currentIndex: 0,
        queueLength: 6,
        mode: PlayMode.shuffle,
        shuffleState: state,
        random: random,
      );
      commitNextIndex(mode: PlayMode.shuffle, shuffleState: state);
      final int second = nextQueueIndex(
        currentIndex: first,
        queueLength: 6,
        mode: PlayMode.shuffle,
        shuffleState: state,
        random: random,
      );
      commitNextIndex(mode: PlayMode.shuffle, shuffleState: state);

      final int previous = prevQueueIndex(
        currentIndex: second,
        queueLength: 6,
        mode: PlayMode.shuffle,
        shuffleState: state,
      );
      expect(previous, first);
      commitPrevIndex(mode: PlayMode.shuffle, shuffleState: state);
      expect(state.position, 0);
      expect(
          nextQueueIndex(
            currentIndex: previous,
            queueLength: 6,
            mode: PlayMode.shuffle,
            shuffleState: state,
            random: random,
          ),
          second);

      // 没有历史时上一首停在当前曲。
      final ShuffleState fresh = ShuffleState();
      final int only = nextQueueIndex(
        currentIndex: 0,
        queueLength: 4,
        mode: PlayMode.shuffle,
        shuffleState: fresh,
        random: random,
      );
      commitNextIndex(mode: PlayMode.shuffle, shuffleState: fresh);
      expect(
          prevQueueIndex(
            currentIndex: only,
            queueLength: 4,
            mode: PlayMode.shuffle,
            shuffleState: fresh,
          ),
          only);

      commitNextIndex(mode: PlayMode.list, shuffleState: fresh);
      expect(fresh.position, 0);
      commitNextIndex(mode: PlayMode.shuffle, shuffleState: null);
      commitPrevIndex(mode: PlayMode.shuffle, shuffleState: null);
    });

    test('restore 只接受完整合法的排列', () {
      final ShuffleState ok = ShuffleState.restore(
          <String, dynamic>{'order': <int>[2, 0, 1], 'position': 1}, 3,
          currentIndex: 0);
      expect(ok.order, <int>[2, 0, 1]);
      expect(ok.position, 1);

      expect(
          ShuffleState.restore(<String, dynamic>{'order': <int>[0, 0, 2], 'position': 1}, 3)
              .order,
          isEmpty);
      expect(
          ShuffleState.restore(<String, dynamic>{'order': <int>[0, 1], 'position': 0}, 3).order,
          isEmpty);
      expect(
          ShuffleState.restore(
              <String, dynamic>{'order': <int>[0, 1, 3], 'position': 0}, 3)
              .order,
          isEmpty);
      expect(
          ShuffleState.restore(
                  <String, dynamic>{'order': <int>[2, 0, 1], 'position': 1}, 3,
                  currentIndex: 2)
              .order,
          isEmpty);
      expect(ShuffleState.restore(null, 3).order, isEmpty);
      expect(
          ShuffleState.restore(<String, dynamic>{'order': 'no', 'position': 1}, 3).order,
          isEmpty);
      expect(
          ShuffleState.restore(<String, dynamic>{'order': <int>[0, 1, 2], 'position': 1.5}, 3)
              .order,
          isEmpty);
      expect(ShuffleState.restore(<String, dynamic>{'order': <int>[0, 1], 'position': -1}, 2).order,
          <int>[0, 1]);

      final ShuffleState state = ShuffleState(order: <int>[1, 0], position: 1);
      expect(state.toMap()['order'], <int>[1, 0]);
      expect(state.toMap()['position'], 1);
      state.reset();
      expect(state.isEmpty, isTrue);
      expect(state.position, -1);
    });
  });

  group('UrlResolver —— 阶段顺序', () {
    test('normalizePlayUrl / isPlayableUrl / 档位归类', () {
      expect(normalizePlayUrl('  http://p3.music.126.net/a?x=1 '),
          'https://p3.music.126.net/a?x=1');
      expect(normalizePlayUrl('http://example.com/a'), 'http://example.com/a');
      expect(normalizePlayUrl(null), '');
      expect(normalizePlayUrl('   '), '');
      expect(isPlayableUrl('https://a.example/x'), isTrue);
      expect(isPlayableUrl('ftp://a.example/x'), isFalse);
      expect(isPlayableUrl('https://user:pass@a.example/x'), isFalse);
      expect(isPlayableUrl(''), isFalse);
      expect(sourceKindForLevel('standard+unblock'), UrlSourceKind.standard);
      expect(sourceKindForLevel('higher'), UrlSourceKind.higher);
      expect(sourceKindForLevel('lossless'), UrlSourceKind.ex);
      expect(sourceKindForLevel('match'), UrlSourceKind.fallback);
      expect(sourceKindForLevel(''), UrlSourceKind.fallback);
      expect(isBetterThanLevel('exhigh', 'standard'), isTrue);
      expect(isBetterThanLevel('standard', 'exhigh'), isFalse);
      expect(isBetterThanLevel('standard', ''), isTrue);
      expect(isBetterThanLevel('bogus', 'standard'), isFalse);
      expect(orderedLevels('exhigh'),
          <String>['exhigh', 'lossless', 'higher', 'standard']);
      expect(orderedLevels('unknown'), qualityOrder);
      expect(defaultFallbackUrlTemplate('42'),
          'https://music.163.com/song/media/outer/url?id=42.mp3');
    });

    test('预取缓存命中时不发任何请求，且命中即消费', () async {
      final _FakeClock clock = _FakeClock(DateTime(2026, 12, 31));
      final _FakeFetcher fetcher = _FakeFetcher(<String, Map<String, dynamic>?>{});
      final UrlMemoryCache cache = UrlMemoryCache(clock: clock.read);
      cache.putUrls('a1', <String>['https://fast.example/a.mp3'],
          level: 'higher');
      final UrlResolver resolver =
          UrlResolver(fetcher: fetcher, cache: cache, now: clock.read);

      final ResolvedUrl result = await resolver.resolve(_track('a1'));
      expect(result.hasUrl, isTrue);
      expect(result.source, UrlSourceKind.cache);
      expect(result.level, 'higher');
      expect(result.urls, <String>['https://fast.example/a.mp3']);
      expect(result.isTrial, isFalse);
      expect(result.trace.first, 'prefetch-hit:higher');
      expect(fetcher.calls, isEmpty);
      expect(cache.length, 0);
    });

    test('预取过期后退回网络链路，全失败时用官方模板兜底', () async {
      final _FakeClock clock = _FakeClock(DateTime(2026, 12, 31));
      final _FakeFetcher fetcher = _FakeFetcher(<String, Map<String, dynamic>?>{});
      final UrlMemoryCache cache = UrlMemoryCache(clock: clock.read);
      cache.putUrls('a2', <String>['https://stale.example/a.mp3'], level: 'standard');
      final UrlResolver resolver =
          UrlResolver(fetcher: fetcher, cache: cache, now: clock.read);

      clock.advance(const Duration(hours: 2));
      final ResolvedUrl result = await resolver.resolve(_track('a2'));
      expect(result.trace.first, 'prefetch-miss');
      expect(result.level, '');
      expect(result.source, UrlSourceKind.fallback);
      expect(result.isTrial, isFalse);
      expect(result.urls, <String>[
        'https://music.163.com/song/media/outer/url?id=a2.mp3',
      ]);
      // Phase 1 与 Phase 2 各问一轮 standard/higher。
      expect(fetcher.calls, <String>[
        'standard|0',
        'higher|0',
        'standard|1',
        'higher|1',
      ]);
    });

    test('Phase 1 按 standard → higher → 偏好档 顺序，成功即停', () async {
      final _FakeFetcher fetcher = _FakeFetcher(<String, Map<String, dynamic>?>{
        'standard|0': <String, dynamic>{'url': ''},
        'higher|0': <String, dynamic>{
          'url': 'http://m10.music.126.net/song.mp3',
          'level': 'higher',
          'loudnessAttenuationDb': -9,
        },
      });
      final UrlResolver resolver = UrlResolver(fetcher: fetcher);
      final ResolvedUrl result =
          await resolver.resolve(_track('s1'), quality: 'lossless');

      expect(fetcher.calls, <String>['standard|0', 'higher|0']);
      expect(result.urls, <String>['https://m10.music.126.net/song.mp3']);
      expect(result.level, 'higher');
      expect(result.source, UrlSourceKind.higher);
      expect(result.isTrial, isFalse);
      expect(result.loudnessAttenuationDb, -9);
      expect(result.trace, contains('phase1:standard:empty'));
      expect(result.trace, contains('phase1:higher:ok:official'));
      expect(result.trace, contains('cache-write:1'));
      expect(resolver.memoryCache.peek('s1'), isNotNull);
    });

    test('Phase 1 全空才走 Phase 2 unblock', () async {
      final _FakeFetcher fetcher = _FakeFetcher(<String, Map<String, dynamic>?>{
        'standard|1': <String, dynamic>{
          'url': 'https://u.example/s.mp3',
          'level': 'standard',
        },
      });
      final UrlResolver resolver = UrlResolver(fetcher: fetcher);
      final ResolvedUrl result =
          await resolver.resolve(_track('s2'), quality: 'higher');

      expect(fetcher.calls,
          <String>['standard|0', 'higher|0', 'standard|1']);
      expect(result.level, 'standard+unblock');
      expect(result.source, UrlSourceKind.standard);
      expect(result.urls, <String>['https://u.example/s.mp3']);
      expect(result.firstUrl, 'https://u.example/s.mp3');
      expect(result.trace, contains('phase2:standard+unblock:ok:official-unblock'));
    });

    test('音源抛异常算该档失败并继续下一档', () async {
      final _FakeFetcher fetcher = _FakeFetcher(
        <String, Map<String, dynamic>?>{
          'higher|0': <String, dynamic>{'url': 'https://ok.example/h.mp3'},
        },
        throwing: <String>{'standard|0'},
      );
      final UrlResolver resolver = UrlResolver(fetcher: fetcher);
      final ResolvedUrl result = await resolver.resolve(_track('s3'));
      expect(result.trace, contains('phase1:standard:error'));
      expect(result.level, 'higher');
      expect(result.hasUrl, isTrue);
    });

    test('Phase 3 解灰命中就不再问老接口', () async {
      final _FakeFetcher fetcher = _FakeFetcher(
        <String, Map<String, dynamic>?>{},
        matchPayload: <String, dynamic>{'url': 'https://match.example/x.mp3'},
        legacyPayload: <String, dynamic>{'url': 'https://old.example/x.mp3'},
      );
      final UrlResolver resolver = UrlResolver(fetcher: fetcher);
      final ResolvedUrl result = await resolver.resolve(_track('s4'));
      expect(result.urls, <String>['https://match.example/x.mp3']);
      expect(result.level, 'match');
      expect(result.source, UrlSourceKind.fallback);
      expect(fetcher.matchCalls, 1);
      expect(fetcher.legacyCalls, 0);
    });

    test('只剩老接口时不可缓存', () async {
      final _FakeStore store = _FakeStore();
      final _FakeFetcher fetcher = _FakeFetcher(
        <String, Map<String, dynamic>?>{},
        legacyPayload: <String, dynamic>{'url': 'https://old.example/x.mp3'},
      );
      final UrlResolver resolver =
          UrlResolver(fetcher: fetcher, cacheStore: store);
      final ResolvedUrl result = await resolver.resolve(_track('s5'));
      expect(result.level, 'old-api');
      expect(result.urls, <String>['https://old.example/x.mp3']);
      expect(store.saved, isEmpty);
      expect(resolver.memoryCache.length, 0);
      expect(result.trace.any((String item) => item.startsWith('cache-write')),
          isFalse);
    });

    test('只有试听片段时标 isTrial 且不写缓存', () async {
      final _FakeFetcher fetcher = _FakeFetcher(<String, Map<String, dynamic>?>{
        'standard|0': <String, dynamic>{
          'url': 'https://trial.example/t.mp3',
          'level': 'standard',
          'freeTrialInfo': <String, dynamic>{'start': 0, 'end': 30},
        },
      });
      final UrlResolver resolver = UrlResolver(fetcher: fetcher);
      final ResolvedUrl result = await resolver.resolve(_track('s6'));
      expect(result.isTrial, isTrue);
      expect(result.level, 'standard');
      expect(result.source, UrlSourceKind.standard);
      expect(result.urls, <String>['https://trial.example/t.mp3']);
      expect(result.trace, contains('phase1:standard:trial'));
      expect(result.trace, contains('phase5:trial:1'));
      expect(resolver.memoryCache.length, 0);
    });

    test('forceRefresh 跳过缓存并从偏好档往下问', () async {
      final _FakeStore store = _FakeStore();
      store.entries['s7'] = UrlCacheEntry(
        urls: <String>['https://old-cache.example/x.mp3'],
        expiresAt: DateTime(2027, 1, 1),
        level: 'standard',
      );
      final _FakeFetcher fetcher = _FakeFetcher(<String, Map<String, dynamic>?>{
        'lossless|0': <String, dynamic>{
          'url': 'https://hi.example/l.flac',
          'level': 'lossless',
        },
      });
      final UrlResolver resolver =
          UrlResolver(fetcher: fetcher, cacheStore: store);
      final ResolvedUrl result = await resolver.resolve(_track('s7'),
          quality: 'lossless', forceRefresh: true);

      expect(fetcher.calls, <String>['lossless|0']);
      expect(store.loads, 0);
      expect(result.level, 'lossless');
      expect(result.source, UrlSourceKind.ex);
      expect(result.urls, <String>['https://hi.example/l.flac']);
      expect(resolver.memoryCache.peek('s7')!.urls,
          <String>['https://hi.example/l.flac']);
    });

    test('请求过期时丢弃已拿到的结果', () async {
      bool stale = false;
      final _FakeFetcher fetcher = _FakeFetcher(
        <String, Map<String, dynamic>?>{
          'standard|0': <String, dynamic>{'url': 'https://ok.example/a.mp3'},
        },
        onFetch: (String key) => stale = true,
      );
      final UrlResolver resolver = UrlResolver(fetcher: fetcher);
      final ResolvedUrl result =
          await resolver.resolve(_track('s8'), isStale: () => stale);
      expect(result.hasUrl, isFalse);
      expect(result.trace, contains('aborted'));
      expect(fetcher.calls, <String>['standard|0']);
      expect(resolver.memoryCache.length, 0);
    });

    test('持久缓存命中会回填内存缓存，过期后重新解析', () async {
      final _FakeClock clock = _FakeClock(DateTime(2026, 12, 31));
      final _FakeFetcher fetcher = _FakeFetcher(<String, Map<String, dynamic>?>{});
      final _FakeStore store = _FakeStore();
      store.entries['s9'] = UrlCacheEntry(
        urls: <String>['https://cache.example/a.mp3'],
        expiresAt: DateTime(2026, 12, 31, 12),
        level: 'higher',
        source: 'official',
      );
      final UrlResolver resolver = UrlResolver(
          fetcher: fetcher, cacheStore: store, now: clock.read);

      final ResolvedUrl hit = await resolver.resolve(_track('s9'));
      expect(hit.source, UrlSourceKind.cache);
      expect(hit.level, 'higher');
      expect(hit.trace, contains('prefetch-miss'));
      expect(hit.trace, contains('cache-hit:higher'));
      expect(fetcher.calls, isEmpty);
      expect(resolver.memoryCache.peek('s9'), isNotNull);
      expect(store.loads, 1);

      clock.advance(const Duration(hours: 13));
      final ResolvedUrl miss = await resolver.resolve(_track('s9'));
      expect(miss.trace, contains('prefetch-miss'));
      expect(miss.trace, contains('cache-miss'));
      expect(miss.source, UrlSourceKind.fallback);
      expect(fetcher.calls.length, 4);
      expect(store.loads, 2);
    });

    test('持久缓存读取失败不致命', () async {
      final _FakeStore store = _FakeStore()..failLoad = true;
      final _FakeFetcher fetcher = _FakeFetcher(<String, Map<String, dynamic>?>{
        'standard|0': <String, dynamic>{'url': 'https://ok.example/a.mp3'},
      });
      final UrlResolver resolver =
          UrlResolver(fetcher: fetcher, cacheStore: store);
      final ResolvedUrl result = await resolver.resolve(_track('s10'));
      expect(result.trace, contains('cache-load-error'));
      expect(result.trace, contains('cache-miss'));
      expect(result.urls, <String>['https://ok.example/a.mp3']);
      expect(store.saved, <String>['s10']);
    });

    test('fillUrls 后台补齐并升级音质，接回 FallbackMachine 继续遍历', () async {
      final _FakeFetcher fetcher = _FakeFetcher(<String, Map<String, dynamic>?>{
        'standard|0': <String, dynamic>{
          'url': 'https://a.example/std.mp3',
          'level': 'standard',
        },
        'exhigh|0': <String, dynamic>{
          'url': 'https://a.example/hq.flac',
          'level': 'exhigh',
        },
      });
      final UrlResolver resolver = UrlResolver(fetcher: fetcher);
      final FallbackMachine machine =
          FallbackMachine(<String>['https://a.example/first.mp3']);
      machine.next();
      machine.setFillPending(true);
      expect(machine.next().isWaiting, isTrue);

      final UrlFillResult filled = await resolver.fillUrls(
        _track('s11'),
        currentUrls: machine.getUrls(),
        firstUrlLevel: 'standard',
        quality: 'exhigh',
      );
      expect(filled.upgraded, isTrue);
      expect(filled.upgradedUrl, 'https://a.example/hq.flac');
      expect(filled.level, 'exhigh');
      expect(filled.urls.first, 'https://a.example/hq.flac');
      expect(filled.discovered, <String>[
        'https://a.example/hq.flac',
        'https://a.example/std.mp3',
        'https://music.163.com/song/media/outer/url?id=s11.mp3',
      ]);
      expect(filled.trace, contains('fill-official:upgrade:exhigh'));
      expect(resolver.memoryCache.peek('s11'), isNotNull);

      machine.mergeUrls(filled.discovered);
      machine.setFillPending(false);
      expect(machine.length, 4);
      expect(machine.next().url, 'https://a.example/hq.flac');
      expect(machine.next().url, 'https://a.example/std.mp3');
      expect(machine.next().isExhausted, isFalse);
    });

    test('fillUrls 会跳过已失败的地址', () async {
      final _FakeFetcher fetcher = _FakeFetcher(<String, Map<String, dynamic>?>{
        'standard|0': <String, dynamic>{
          'url': 'https://a.example/bad.mp3',
          'level': 'standard',
        },
        'higher|0': <String, dynamic>{
          'url': 'https://a.example/good.mp3',
          'level': 'higher',
        },
      });
      final UrlResolver resolver = UrlResolver(fetcher: fetcher);
      final UrlFillResult filled = await resolver.fillUrls(
        _track('s12'),
        firstUrlLevel: 'standard',
        isUrlFailed: (String url) => url.endsWith('bad.mp3'),
      );
      expect(filled.urls, isNot(contains('https://a.example/bad.mp3')));
      expect(filled.discovered, contains('https://a.example/good.mp3'));
      expect(filled.upgraded, isFalse);
    });

    test('invalidate 同时清内存与持久缓存，并规范化地址', () async {
      final _FakeStore store = _FakeStore();
      final UrlResolver resolver =
          UrlResolver(fetcher: _FakeFetcher(<String, Map<String, dynamic>?>{}),
              cacheStore: store);
      resolver.memoryCache.putUrls('v1', <String>[
        'https://m8.music.126.net/a.mp3',
        'https://m8.music.126.net/b.mp3',
      ]);
      store.entries['v1'] = UrlCacheEntry(
        urls: <String>[
          'https://m8.music.126.net/a.mp3',
          'https://m8.music.126.net/b.mp3',
        ],
        expiresAt: DateTime(2027, 1, 1),
      );

      resolver.invalidateCache('v1', 'https://m8.music.126.net/a.mp3');
      expect(resolver.memoryCache.peek('v1')!.urls,
          <String>['https://m8.music.126.net/b.mp3']);

      await resolver.invalidate('v1', 'http://m8.music.126.net/a.mp3');
      expect(store.removed, <String>['v1|https://m8.music.126.net/a.mp3']);
      expect(store.entries['v1']!.urls, <String>['https://m8.music.126.net/b.mp3']);

      resolver.invalidateCache('v1', 'https://m8.music.126.net/b.mp3');
      expect(resolver.memoryCache.peek('v1'), isNull);
    });

    test('UrlCacheEntry 序列化往返', () {
      final UrlCacheEntry entry = UrlCacheEntry(
        urls: <String>[
          'https://a.example/1.mp3',
          'https://a.example/1.mp3',
          'https://a.example/2.mp3',
        ],
        expiresAt: DateTime(2027),
        level: 'standard+unblock',
        source: 'official-unblock',
        loudnessAttenuationDb: -6,
      );
      expect(entry.urls.length, 3);
      final UrlCacheEntry? restored = UrlCacheEntry.fromMap(entry.toMap());
      expect(restored, isNotNull);
      // 反序列化顺带去重，脏数据不会带着同一个地址进缓存。
      expect(restored!.urls,
          <String>['https://a.example/1.mp3', 'https://a.example/2.mp3']);
      expect(restored.level, 'standard+unblock');
      expect(restored.source, 'official-unblock');
      expect(restored.loudnessAttenuationDb, -6);
      expect(restored.isTrial, isFalse);

      expect(
          UrlCacheEntry.fromMap(<String, dynamic>{
            'urls': <String>[],
            'expiresAt': '2027-01-01T00:00:00.000',
          }),
          isNull);
      expect(UrlCacheEntry.fromMap('nope'), isNull);
      expect(
          UrlCacheEntry.fromMap(<String, dynamic>{'urls': <String>['https://x']}),
          isNull);
      expect(
          UrlCacheEntry.fromMap(<String, dynamic>{
            'urls': <String>['https://x'],
            'expiresAt': 'not-a-date',
          }),
          isNull);
    });

    test('UrlMemoryCache 是带 TTL 的 LRU', () {
      final _FakeClock clock = _FakeClock(DateTime(2026, 12, 31));
      final UrlMemoryCache cache =
          UrlMemoryCache(maxEntries: 2, ttl: const Duration(minutes: 5), clock: clock.read);
      cache.putUrls('a', <String>['https://a']);
      cache.putUrls('b', <String>['https://b']);
      expect(cache.keys, <String>['a', 'b']);
      expect(cache.peek('a'), isNotNull);
      cache.putUrls('c', <String>['https://c']);
      expect(cache.keys, <String>['a', 'c']);
      expect(cache.peek('b'), isNull);
      expect(cache.length, 2);
      expect(cache.take('a')!.urls, <String>['https://a']);
      expect(cache.length, 1);

      cache.putUrls('d', <String>['https://d']);
      clock.advance(const Duration(minutes: 6));
      expect(cache.peek('c'), isNull);
      expect(cache.peek('d'), isNull);
      expect(cache.take('d'), isNull);
      cache.clear();
      expect(cache.isEmpty, isTrue);

      final UrlMemoryCache none = UrlMemoryCache(maxEntries: 0, clock: clock.read);
      none.putUrls('x', <String>['https://x']);
      expect(none.isEmpty, isTrue);
    });
  });
}
