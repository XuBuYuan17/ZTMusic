import 'package:flutter/material.dart';

import '../models/models.dart';

/// UI 先行阶段的演示数据。不联网、不读数据库，后续按 M1–M6 逐块替换为真实数据源。

const ztProfileName = '哲听用户';
const ztProfileLevel = 'Lv.9';
const ztProfileTagline = '把喜欢的声音都收藏在这里';

const ztProfileStats = [
  ZtProfileStat('1.5万', '累计听歌'),
  ZtProfileStat('220', '喜欢歌曲'),
  ZtProfileStat('10', '我的歌单'),
];

const ztTracks = [
  ZtTrack(
    id: 't1',
    title: '夜航',
    artist: '林间信',
    album: '夜航',
    duration: '4:00',
    coverColors: [Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
    coverLabel: '夜',
    liked: true,
  ),
  ZtTrack(
    id: 't2',
    title: '风的形状',
    artist: '岑野',
    album: '风的形状',
    duration: '3:42',
    coverColors: [Color(0xFF3AA6A0), Color(0xFF143D4A)],
    coverLabel: '风',
  ),
  ZtTrack(
    id: 't3',
    title: '霓虹海',
    artist: 'Kira',
    album: '霓虹海',
    duration: '4:18',
    coverColors: [Color(0xFFE05B8E), Color(0xFF3D1E5C)],
    coverLabel: '霓',
  ),
  ZtTrack(
    id: 't4',
    title: '旧日信号',
    artist: '阿沼',
    album: '旧日信号',
    duration: '3:27',
    coverColors: [Color(0xFFD98A3D), Color(0xFF3F2A14)],
    coverLabel: '旧',
  ),
  ZtTrack(
    id: 't5',
    title: '雾中来信',
    artist: '白屿',
    album: '雾中来信',
    duration: '4:52',
    coverColors: [Color(0xFF6E8FBF), Color(0xFF1F2C44)],
    coverLabel: '雾',
  ),
  ZtTrack(
    id: 't6',
    title: '雨停以后',
    artist: '慢行道',
    album: '雨停以后',
    duration: '3:56',
    coverColors: [Color(0xFF5C7D76), Color(0xFF1B2B2A)],
    coverLabel: '雨',
  ),
  ZtTrack(
    id: 't7',
    title: '午夜的站台',
    artist: '晚风电台',
    album: '站台',
    duration: '5:04',
    coverColors: [Color(0xFF8A5CC7), Color(0xFF241436)],
    coverLabel: '午',
  ),
  ZtTrack(
    id: 't8',
    title: '星星落进咖啡里',
    artist: '小满',
    album: '星星',
    duration: '3:33',
    coverColors: [Color(0xFFC58A4A), Color(0xFF3B2611)],
    coverLabel: '星',
  ),
];

final ztRecentTracks = [ztTracks[0], ztTracks[1], ztTracks[2], ztTracks[3], ztTracks[4]];

const ztLikedPlaylist = ZtPlaylist(
  id: 'liked',
  name: '我喜欢的音乐',
  subtitle: '220 首 · 我的收藏',
  trackCount: 220,
  coverColors: [Color(0xFFE60012), Color(0xFF7A0A1E)],
  coverLabel: '喜',
  tracks: ztTracks,
);

final ztDailyPlaylist = ZtPlaylist(
  id: 'daily',
  name: '每日推荐',
  subtitle: '每天更新 · 06:00',
  trackCount: 30,
  coverColors: [Color(0xFF3E6BD9), Color(0xFF101B3D)],
  coverLabel: '日',
  tracks: [ztTracks[1], ztTracks[0], ztTracks[6]],
);

final ztHeartPlaylist = ZtPlaylist(
  id: 'heart',
  name: '心动模式',
  subtitle: '从喜欢的歌出发',
  trackCount: 50,
  coverColors: [Color(0xFFE0607E), Color(0xFF541E3A)],
  coverLabel: '心',
  tracks: [ztTracks[2], ztTracks[4], ztTracks[0]],
);

final ztRoamPlaylist = ZtPlaylist(
  id: 'roam',
  name: '漫游模式',
  subtitle: '漫游发现新歌',
  trackCount: 60,
  coverColors: [Color(0xFF2FA27A), Color(0xFF12372C)],
  coverLabel: '漫',
  tracks: [ztTracks[5], ztTracks[3], ztTracks[7]],
);

final ztRadarPlaylist = ZtPlaylist(
  id: 'radar',
  name: '私人雷达',
  subtitle: '按口味推荐 · 持续更新',
  trackCount: 40,
  coverColors: [Color(0xFFD97A3E), Color(0xFF4A2611)],
  coverLabel: '雷',
  tracks: [ztTracks[7], ztTracks[1], ztTracks[6]],
);

final ztPlaylists = [
  ztLikedPlaylist,
  ztDailyPlaylist,
  ztHeartPlaylist,
  ztRoamPlaylist,
  ztRadarPlaylist,
];

/// 资料库「私人歌单」扇形展示用的封面（取自前几个歌单）。
final ztFanCovers = [
  ztLikedPlaylist,
  ztHeartPlaylist,
  ztRadarPlaylist,
  ztDailyPlaylist,
  ztRoamPlaylist,
];

const ztHotSearches = [
  ('夜航', '林间信'),
  ('风的形状', '岑野'),
  ('霓虹海', 'Kira'),
  ('旧日信号', '阿沼'),
  ('雾中来信', '白屿'),
];

const ztSearchCategories = [
  ZtSearchCategory(Icons.sports_esports_outlined, 'ACG', '游戏与动漫',
      [Color(0xFF6C8BE8), Color(0xFF3B4E9E)]),
  ZtSearchCategory(Icons.piano, '纯音乐', '专注与放松',
      [Color(0xFF56A8A0), Color(0xFF2E6660)]),
  ZtSearchCategory(Icons.mic_external_on_outlined, 'Live', '现场演出',
      [Color(0xFFE06B7A), Color(0xFF8A2F45)]),
  ZtSearchCategory(Icons.brush_outlined, '同人音乐', '创作者作品',
      [Color(0xFFB07CE0), Color(0xFF5A3A8A)]),
  ZtSearchCategory(Icons.music_note_outlined, '翻唱', '不同的声音',
      [Color(0xFFE09A4F), Color(0xFF8A5420)]),
  ZtSearchCategory(Icons.videogame_asset_outlined, '游戏 OST', '游戏原声',
      [Color(0xFF4E8E64), Color(0xFF254A33)]),
];

const ztNotifications = [
  ZtNotification('私信', '岑野', '新歌《风的形状》上线了，来听听看'),
  ZtNotification('通知', '每日推荐', '今天为你准备了 30 首新歌'),
  ZtNotification('通知', '漫游模式', '有一条新的漫游路线等你发现'),
];

/// 网易云云盘演示曲目（对照 CloudDisk.svelte）。
final ztCloudTracks = [ztTracks[7], ztTracks[4], ztTracks[2], ztTracks[5], ztTracks[1]];
const ztCloudCount = 710;

const ztLyricsDemo = [
  '风从海面吹过来',
  '带着夏天的温度',
  '路口的灯还亮着',
  '照见慢下来的人',
  '把耳机音量调大一点',
  '让城市退到身后去',
  '歌词滚过一行又一行',
  '像潮水漫过脚背',
  '如果明天醒来',
  '记得带上今晚的月亮',
  '晚安，未眠的人',
  '晚安，这首还没唱完的歌',
];
