import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muttasa/features/settings/feedback_sheet.dart';

void main() {
  test('رقم النسخة في الإعدادات يطابق pubspec', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    final version = line.split(':')[1].trim().split('+').first;
    expect(appVersion, version);
  });
}
