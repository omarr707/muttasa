import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/core/art/logo.dart';
import 'package:muttasa/core/art/scene.dart';
import 'package:muttasa/core/theme.dart';

void main() {
  final raw = File('assets/art/scenes.json').readAsStringSync();
  final lib = SceneLib.parse(raw);

  test('كل المشاهد تنقرأ', () {
    expect(lib.names.length, greaterThan(30));
    for (final n in ['mass', 'cat', 'sc-sleep', 'x-nogoals', 'wm', 'mk']) {
      expect(lib.has(n), isTrue, reason: n);
    }
  });

  for (final dark in [false, true]) {
    testWidgets('ترسم بدون أخطاء ${dark ? 'داكن' : 'فاتح'}', (t) async {
      await t.binding.setSurfaceSize(const Size(900, 1400));
      await t.runAsync(SceneLib.load);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(dark ? Brightness.dark : Brightness.light),
          home: Scaffold(
            body: RepaintBoundary(
              key: const Key('grid'),
              child: Wrap(
                children: [
                  for (final n in lib.names.where(
                    (n) => n != 'mk' && n != 'wm',
                  ))
                    SizedBox(
                      width: 180,
                      height: 120,
                      child: SceneArt(n, background: true),
                    ),
                  const LogoMark(size: 120, motion: LogoMotion.loader),
                  const Wordmark(height: 60),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 700));
      if (Platform.environment['SCENE_SHOTS'] == '1') {
        await expectLater(
          find.byKey(const Key('grid')),
          matchesGoldenFile('shots/scenes_${dark ? 'dark' : 'light'}.png'),
        );
      }
      expect(t.takeException(), isNull);
    });
  }
}
