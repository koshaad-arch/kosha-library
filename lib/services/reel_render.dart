import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Shared by the Reels: plans frames and turns them into an MP4 on the phone.
class ReelRender {
  static const _video = MethodChannel('kosha/video');
  static const fps = 24;

  /// Scenes as (start, animation ends, end) in seconds. Moving parts get a
  /// frame each; still parts are drawn once and repeated.
  static List<(double, int)> frames(List<(double, double, double)> scenes) {
    final out = <(double, int)>[];
    for (final (a, m, b) in scenes) {
      for (var f = (a * fps).round(); f < (m * fps).round(); f++) {
        out.add((f / fps, 1));
      }
      final still = ((b - m) * fps).round();
      if (still > 0) out.add((m, still));
    }
    return out;
  }

  /// Draws each frame by calling [show] with its time, grabs [key]'s picture
  /// (720×1280 for a 360×640 widget) and encodes it. Returns the MP4 path.
  static Future<String?> render({
    required GlobalKey key,
    required List<(double, int)> frames,
    required void Function(double t) show,
    required void Function(double done) progress,
    required bool Function() alive,
  }) async {
    await _video.invokeMethod('start', {'w': 720, 'h': 1280, 'fps': fps});
    for (var k = 0; k < frames.length; k++) {
      if (!alive()) return null;
      show(frames[k].$1);
      progress(k / frames.length);
      await WidgetsBinding.instance.endOfFrame;
      final box = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await box.toImage(pixelRatio: 720 / box.size.width);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      await _video.invokeMethod('frame', {'rgba': bytes!.buffer.asUint8List(), 'repeat': frames[k].$2});
    }
    return _video.invokeMethod<String>('finish');
  }
}
