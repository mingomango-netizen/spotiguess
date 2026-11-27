import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../models.dart';

/// The square at the top of the game screen: a question mark, the blurred
/// hint, or the real cover once the song is answered.
class CoverView extends StatelessWidget {
  final Track track;
  final bool revealed;
  final bool hint;
  final double size;

  const CoverView({
    super.key,
    required this.track,
    required this.revealed,
    required this.hint,
    this.size = 220,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget child;
    if (revealed || hint) {
      if (track.coverUrl == null) {
        child = _message(context, Icons.hide_image_outlined,
            track.isLocal ? 'No picture for your own files' : 'No picture for this song');
      } else {
        final img = coverImage(track.coverUrl!, size,
            width: size, height: size,
            errorBuilder: (_, _, _) =>
                _message(context, Icons.hide_image_outlined, 'No picture for this song'));
        child = revealed
            ? img
            : ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 22, sigmaY: 22, tileMode: TileMode.decal),
                child: img,
              );
      }
    } else {
      child = Container(
        color: cs.surfaceContainerHighest,
        child: Center(
          child: Text('?',
              style: TextStyle(fontSize: size * 0.45, fontWeight: FontWeight.w300, color: cs.primary)),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(width: size, height: size, child: child),
    );
  }

  Widget _message(BuildContext context, IconData icon, String text) => Container(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 40),
          const SizedBox(height: 8),
          Text(text, textAlign: TextAlign.center),
        ]),
      );
}

/// Covers can be web addresses or files on this device (music files).
Widget coverImage(String url, double size,
    {required ImageErrorWidgetBuilder errorBuilder, double? width, double? height, BoxFit? fit}) {
  if (url.startsWith('file://')) {
    return Image.file(File(url.substring(7)),
        width: size, height: size, fit: BoxFit.cover, errorBuilder: errorBuilder);
  }
  return Image.network(url, width: size, height: size, fit: BoxFit.cover, errorBuilder: errorBuilder);
}

/// Small cover for lists (end game overview).
class CoverThumb extends StatelessWidget {
  final Track track;
  const CoverThumb(this.track, {super.key});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: track.coverUrl == null
            ? Container(
                width: 52,
                height: 52,
                color: Colors.white10,
                child: Icon(track.isLocal ? Icons.folder_open : Icons.music_note))
            : coverImage(track.coverUrl!, 52,
                errorBuilder: (_, _, _) =>
                    Container(width: 52, height: 52, color: Colors.white10)),
      );
}
