import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/features/assets/media_player.dart';

/// Sounds and videos the Assets page and the Files tab can play.
void main() {
  test('media kinds by extension', () {
    expect(mediaKindOf(r'C:\p\assets\sfx\tap.WAV'), MediaKind.audio);
    expect(mediaKindOf('assets/sounds/song.mp3'), MediaKind.audio);
    expect(mediaKindOf('assets/videos/intro.mp4'), MediaKind.video);
    expect(mediaKindOf('assets/videos/intro.webm'), MediaKind.video);
    expect(mediaKindOf('assets/images/logo.png'), isNull);
    expect(mediaKindOf('lib/main.dart'), isNull);
    expect(mediaKindOf('a/clip.MKV'), MediaKind.video);
    expect(mediaKindOf('a/old.wma'), MediaKind.audio);
    expect(mediaKindOf('a/old.avi'), MediaKind.video);
    expect(mediaKindOf('lib/types.ts'), isNull);
    expect(mediaPlaysInEditor('a/song.flac'), isTrue);
    expect(mediaPlaysInEditor('a/old.wma'), isFalse);
    expect(mediaPlaysInEditor('a/old.avi'), isFalse);
  });

  test('player options in the URL hash', () {
    final hash = mediaPlayerHash(
      file: r'C:\p\assets\sfx\meu som.mp3',
      background: const Color(0xFF111215),
    );
    final q = jsonDecode(Uri.decodeComponent(hash)) as Map;
    expect(q['src'], 'https://flutteryx-media.local/meu%20som.mp3');
    expect(q['video'], isFalse);
    expect(q['bg'], '#111215');
    expect(mediaPlayerHtml, contains("postMessage({t: 'error'})"));
    expect(mediaPlayerHtml, isNot(contains('controls')));
  });

  test('times on the timeline', () {
    expect(formatMediaTime(0), '0:00');
    expect(formatMediaTime(65.7), '1:05');
    expect(formatMediaTime(3725), '1:02:05');
    expect(formatMediaTime(double.nan), '0:00');
  });
}
