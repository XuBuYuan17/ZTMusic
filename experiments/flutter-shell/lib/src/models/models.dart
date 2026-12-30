import 'package:flutter/material.dart';

class ZtTrack {
  const ZtTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.coverColors,
    required this.coverLabel,
    this.liked = false,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final String duration;
  final List<Color> coverColors;
  final String coverLabel;
  final bool liked;
}

class ZtPlaylist {
  const ZtPlaylist({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.trackCount,
    required this.coverColors,
    required this.coverLabel,
    required this.tracks,
  });

  final String id;
  final String name;
  final String subtitle;
  final int trackCount;
  final List<Color> coverColors;
  final String coverLabel;
  final List<ZtTrack> tracks;
}

class ZtProfileStat {
  const ZtProfileStat(this.value, this.label);
  final String value;
  final String label;
}

class ZtSearchCategory {
  const ZtSearchCategory(
      this.icon, this.title, this.subtitle, this.colors);
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Color> colors;
}

class ZtNotification {
  const ZtNotification(this.kind, this.title, this.body);
  final String kind;
  final String title;
  final String body;
}
