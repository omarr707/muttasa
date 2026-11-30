import 'dart:io' show Platform;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// المؤثرات: أصوات قصيرة هادية واهتزاز خفيف في اللحظات المهمة بس.
/// الصوت يمشي على قناة أصوات النظام، فيسكت لحاله إذا الجوال على الصامت.
enum FxSound {
  done('done.wav'),
  ring('ring.wav'),
  drop('drop.wav'),
  medal('medal.wav');

  const FxSound(this.file);
  final String file;
}

class Fx {
  Fx._();

  /// يتعطل في الاختبارات.
  static bool enabled =
      !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST');
  static final _players = <FxSound, AudioPlayer>{};

  static final _ctx = AudioContext(
    android: const AudioContextAndroid(
      usageType: AndroidUsageType.assistanceSonification,
      contentType: AndroidContentType.sonification,
      audioFocus: AndroidAudioFocus.none,
    ),
    iOS: AudioContextIOS(
      // ambient: يحترم مفتاح الصامت وما يوقف موسيقى المستخدم.
      category: AVAudioSessionCategory.ambient,
    ),
  );

  static Future<void> play(FxSound s) async {
    if (!enabled) return;
    try {
      var p = _players[s];
      if (p == null) {
        p = _players[s] = AudioPlayer();
        await p.setReleaseMode(ReleaseMode.stop);
        await p.setAudioContext(_ctx);
      }
      await p.setVolume(.6);
      await p.stop();
      await p.play(AssetSource('sounds/${s.file}'));
    } catch (_) {
      // الصوت كمالي: أي خطأ يتجاهل بهدوء.
    }
  }

  static void tap() {
    if (enabled) HapticFeedback.lightImpact();
  }

  static void success() {
    if (enabled) HapticFeedback.mediumImpact();
  }
}
