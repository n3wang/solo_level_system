import 'package:flutter_test/flutter_test.dart';
import 'package:solo_level_system/models/lofi_track.dart';
import 'package:solo_level_system/utils/lofi_service.dart';

LofiTrack _track(int id, String filename) => LofiTrack(
  id: id,
  filename: filename,
  originalName: filename,
  title: filename,
  author: '',
  site: '',
  duration: '1:00',
  fileSize: 0,
  albumImage: 'album/al02-lofistudybook.png',
);

void main() {
  test('every track gets a different cover while the pool lasts', () {
    final pool = [for (var i = 0; i < 10; i++) 'album/c$i.png'];
    final tracks = [
      for (var i = 1; i <= 10; i++)
        _track(i, 'lofi_${i.toString().padLeft(3, '0')}.mp3'),
    ];

    final out = LofiService.assignDistinctCovers(tracks, pool);

    expect(out.map((t) => t.albumImage).toSet(), hasLength(10));
  });

  test('covers repeat evenly once the pool runs out', () {
    final pool = ['album/a.png', 'album/b.png', 'album/c.png'];
    final tracks = [for (var i = 1; i <= 7; i++) _track(i, 'lofi_$i.mp3')];

    final out = LofiService.assignDistinctCovers(tracks, pool);
    final counts = <String, int>{};
    for (final t in out) {
      counts[t.albumImage!] = (counts[t.albumImage!] ?? 0) + 1;
    }

    expect(counts.values.reduce((a, b) => a > b ? a : b), 3);
    expect(counts.values.reduce((a, b) => a < b ? a : b), 2);
  });

  test('room-pack tracks keep their own gif; duplicates fall back to pool', () {
    final pool = [
      'album/ghost_lofi_1.gif',
      'album/like_a_dog_2.gif',
      'album/x.png',
      'album/y.png',
    ];
    final tracks = [
      _track(1, 'lofi_001.mp3'),
      _track(2, 'like_a_dog_2.MP3'),
      _track(3, 'ghost_lofi_1.MP3'),
      // ghost_lofi_5 maps to slot 1 too — already taken.
      _track(4, 'ghost_lofi_5.MP3'),
    ];

    final out = {
      for (final t in LofiService.assignDistinctCovers(tracks, pool))
        t.id: t.albumImage,
    };

    expect(out[2], 'album/like_a_dog_2.gif');
    expect(out[3], 'album/ghost_lofi_1.gif');
    expect(out.values.toSet(), hasLength(4));
  });
}
