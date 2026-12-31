import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/player/lrc_parser.dart';
import 'package:zt_flutter_exp/src/widgets/lyric_view.dart' show ZtLyricLine;

List<double> _times(List<ZtLyricLine> lines) =>
    lines.map((ZtLyricLine line) => line.time).toList();

List<String> _texts(List<ZtLyricLine> lines) =>
    lines.map((ZtLyricLine line) => line.text).toList();

void main() {
  group('parseLrc 时间标签', () {
    test('解析 mm:ss.xx 并去掉正文首尾空白', () {
      final List<ZtLyricLine> lines = parseLrc('[00:30.00] 故事的小黄花 \n[01:05.50]从出生那年就飘着');

      expect(lines.length, 2);
      expect(_times(lines), <double>[30, 65.5]);
      expect(_texts(lines), <String>['故事的小黄花', '从出生那年就飘着']);
    });

    test('支持 mm:ss、mm:ss:xxx、mm:ss:x 与一位数分钟', () {
      final List<ZtLyricLine> lines = parseLrc('[00:12]甲\n[00:01:250]乙\n[1:02.5]丙\n[12:03.040]丁');

      // 输出按时间升序：乙 1.25s、甲 12s、丙 62.5s、丁 723.04s。
      expect(_texts(lines), <String>['乙', '甲', '丙', '丁']);
      expect(_times(lines), <double>[1.25, 12, 62.5, 723.04]);
    });

    test('一行多个时间标签各自生成一行', () {
      final List<ZtLyricLine> lines = parseLrc('[00:05.00][00:07.50][00:09]同一句');

      expect(_times(lines), <double>[5, 7.5, 9]);
      expect(_texts(lines), <String>['同一句', '同一句', '同一句']);

      // 标签之间留空格也要认。
      final List<ZtLyricLine> spaced = parseLrc('[00:05.00] [00:06.00]同一句');
      expect(_times(spaced), <double>[5, 6]);
      expect(_texts(spaced), <String>['同一句', '同一句']);
    });

    test('跳过元数据行与无时间标签的行', () {
      const String raw = '''
[ti:晴天]
[ar:周杰伦]
[al:叶惠美]
[by:某某]
[re:none]
[ve:v1.0.0]
[length:04:29]
这一行没有标签
[00:20.00]叙事句子在天上
''';
      final List<ZtLyricLine> lines = parseLrc(raw);

      expect(_texts(lines), <String>['叙事句子在天上']);
    });

    test('空正文的时间标签（间奏占位）被丢弃', () {
      final List<ZtLyricLine> lines = parseLrc('[00:20.00]   \n[00:21.00]\n[00:22.00]有词');

      expect(_texts(lines), <String>['有词']);
    });

    test('按时间升序，且重复时间点保持原文顺序', () {
      final List<ZtLyricLine> lines = parseLrc('[00:20.00]甲\n[00:10.00]乙\n[00:20.00]丙\n[00:05.00]丁');

      expect(_texts(lines), <String>['丁', '乙', '甲', '丙']);
      expect(_times(lines), <double>[5, 10, 20, 20]);
    });

    test('兼容 CRLF 换行', () {
      final List<ZtLyricLine> lines = parseLrc('[00:00.00]第一行\r\n[00:03.00]第二行\r\n');

      expect(_texts(lines), <String>['第一行', '第二行']);
      expect(_times(lines), <double>[0, 3]);
    });
  });

  group('parseLrc offset 元数据', () {
    test('正值让歌词提前显示（时间轴前移）', () {
      final List<ZtLyricLine> lines = parseLrc('[offset:+500]\n[00:30.00]词');

      expect(_times(lines), <double>[29.5]);
    });

    test('负值让歌词延后显示', () {
      final List<ZtLyricLine> lines = parseLrc('[offset: -1000]\n[00:30.00]词');

      expect(_times(lines), <double>[31]);
    });

    test('平移后不早于 0', () {
      final List<ZtLyricLine> lines = parseLrc('[offset:+5000]\n[00:01.00]词\n[00:10.00]第二句');

      expect(_times(lines), <double>[0, 5]);
    });

    test('只取第一次出现的 offset', () {
      final List<ZtLyricLine> lines = parseLrc('[offset:1000]\n[00:10.00]甲\n[offset:5000]\n[00:20.00]乙');

      expect(_times(lines), <double>[9, 19]);
    });
  });

  group('parseLrc 译文配对', () {
    test('同时间戳命中译文', () {
      final List<ZtLyricLine> lines = parseLrc(
        '[00:30.00]故事的小黄花\n[00:34.00]从出生那年就飘着',
        translationRaw: '[00:30.00]The little yellow flower\n',
      );

      expect(lines[0].translation, 'The little yellow flower');
      expect(lines[1].translation, isNull);
    });

    test('译文时间戳的毫秒漂移按就近配对', () {
      final List<ZtLyricLine> lines = parseLrc(
        '[00:30.004]甲',
        translationRaw: '[00:30.003]A',
      );

      expect(lines.single.translation, 'A');
    });

    test('超出容差的译文不配对', () {
      final List<ZtLyricLine> lines = parseLrc(
        '[00:30.00]甲',
        translationRaw: '[01:30.00]远处的译文',
      );

      expect(lines.single.translation, isNull);
    });

    test('同一时间点的多条译文按顺序消费', () {
      final List<ZtLyricLine> lines = parseLrc(
        '[00:30.00]甲\n[00:30.00]乙',
        translationRaw: '[00:30.00]A\n[00:30.00]B',
      );

      expect(lines[0].translation, 'A');
      expect(lines[1].translation, 'B');
    });

    test('译文去掉首尾空白，空译文行丢弃', () {
      final List<ZtLyricLine> lines = parseLrc(
        '[00:30.00]甲',
        translationRaw: '[00:31.00]\n[00:30.00]   spaced   ',
      );

      expect(lines.single.translation, 'spaced');
    });

    test('译文共用主歌词的 offset，不二次平移', () {
      final List<ZtLyricLine> lines = parseLrc(
        '[offset:+1000]\n[00:30.00]甲',
        translationRaw: '[00:30.00]A',
      );

      expect(_times(lines), <double>[29]);
      expect(lines.single.translation, 'A');
    });

    test('translationRaw 为空或纯空白时全部无译文', () {
      final List<ZtLyricLine> lines = parseLrc('[00:30.00]甲', translationRaw: '   ');

      expect(lines.single.translation, isNull);
    });
  });

  group('parseLrc 空输入', () {
    test('空字符串与纯空白返回空列表', () {
      expect(parseLrc(''), isEmpty);
      expect(parseLrc('  \n\n '), isEmpty);
      expect(parseLrc('', translationRaw: '[00:01.00]A'), isEmpty);
    });

    test('纯音乐（只有元数据与空标签）返回空列表', () {
      expect(parseLrc('[ti:纯音乐]\n[00:00.00]\n[00:30.00]'), isEmpty);
    });

    test('无时间轴的自由文本返回空列表', () {
      expect(parseLrc('第一段\n第二段'), isEmpty);
    });
  });

  group('looksLikeLrc', () {
    test('含时间标签为 true', () {
      expect(looksLikeLrc('[00:01.00]词'), isTrue);
      expect(looksLikeLrc('前缀 [0:01]词'), isTrue);
    });

    test('无时间标签为 false', () {
      expect(looksLikeLrc('纯文本歌词'), isFalse);
      expect(looksLikeLrc('[ti:标题]'), isFalse);
      expect(looksLikeLrc(''), isFalse);
    });
  });
}
