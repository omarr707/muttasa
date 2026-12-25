import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:schedule_core/schedule_core.dart';

import '../../core/theme.dart';
import '../../data/repository.dart';

// ---------------------------------------------------------------------------
// وسم القراءة: منخفض / طبيعي / حدّي / مرتفع، حسب منظمة الصحة العالمية
// (السكر، الضغط مع الجمعية الدولية للضغط، مؤشر الكتلة)، أو مرجع طبي شائع
// (النبض، الحرارة، الأكسجين)، أو «حدود طبيبي». وسم ولون فقط، بدون نصيحة.
// ---------------------------------------------------------------------------

enum ReadingLevel {
  low('منخفض'),
  normal('طبيعي'),
  borderline('حدّي'),
  high('مرتفع'),
  veryHigh('مرتفع جدًا');

  const ReadingLevel(this.label);
  final String label;

  Color color(BuildContext context) => switch (this) {
    low => const Color(0xFF2F7DB8),
    normal => const Color(0xFF2E7D57),
    borderline => const Color(0xFFB07A00),
    high || veryHigh => context.c.coral,
  };
}

/// «حدود طبيبي»: لو موجودة تصير هي المرجع للسكر والضغط.
class DoctorLimits {
  const DoctorLimits({
    this.fastLow = 70,
    this.fastHigh = 130,
    this.afterHigh = 180,
    this.sys = 130,
    this.dia = 80,
  });
  final int fastLow, fastHigh, afterHigh, sys, dia;

  static const metaKey = 'health.limits';

  static DoctorLimits? fromMeta(Map<String, String> meta) {
    final raw = meta[metaKey];
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return DoctorLimits(
        fastLow: j['fastLow'] as int? ?? 70,
        fastHigh: j['fastHigh'] as int? ?? 130,
        afterHigh: j['afterHigh'] as int? ?? 180,
        sys: j['sys'] as int? ?? 130,
        dia: j['dia'] as int? ?? 80,
      );
    } catch (_) {
      return null;
    }
  }

  String toJson() => jsonEncode({
    'fastLow': fastLow,
    'fastHigh': fastHigh,
    'afterHigh': afterHigh,
    'sys': sys,
    'dia': dia,
  });
}

/// الطول بالسم لمؤشر الكتلة (يُسأل مرة وحدة).
const heightMetaKey = 'profile.heightCm';

/// كل اللي يحتاجه الوسم من الإعدادات.
class RangeContext {
  const RangeContext({this.limits, this.heightCm, this.bmiAllowed = true});
  final DoctorLimits? limits;
  final int? heightCm;

  /// مخفي للحامل ولمن عمره أقل من 18.
  final bool bmiAllowed;

  factory RangeContext.of(
    Map<String, String> meta, {
    UserProfile? profile,
    bool pregnant = false,
  }) => RangeContext(
    limits: DoctorLimits.fromMeta(meta),
    heightCm: int.tryParse(meta[heightMetaKey] ?? ''),
    bmiAllowed: !pregnant && profile?.ageGroup != 'أقل من 18',
  );

  String source(HealthCheckKind k) => switch (k) {
    HealthCheckKind.glucose ||
    HealthCheckKind.pressure when limits != null => 'حدود طبيبك',
    HealthCheckKind.glucose ||
    HealthCheckKind.pressure ||
    HealthCheckKind.weight => 'منظمة الصحة العالمية',
    _ => 'مرجع طبي شائع',
  };
}

/// مؤشر الكتلة من الوزن (كغ) والطول.
double? bmiOf(double kg, int? heightCm) {
  if (heightCm == null || heightCm < 100) return null;
  final m = heightCm / 100;
  return kg / (m * m);
}

/// الوسم. [v] القراءة الحقيقية (بعد القسمة على scale).
ReadingLevel? levelOf(
  HealthCheckKind k,
  num v, {
  num? v2,
  GlucoseContext? glucose,
  RangeContext ctx = const RangeContext(),
}) {
  final lim = ctx.limits;
  switch (k) {
    case HealthCheckKind.glucose:
      final g = glucose ?? GlucoseContext.random;
      if (lim != null) {
        if (v < lim.fastLow) return ReadingLevel.low;
        final hi = g == GlucoseContext.fasting ? lim.fastHigh : lim.afterHigh;
        return v > hi ? ReadingLevel.high : ReadingLevel.normal;
      }
      if (v < 70) return ReadingLevel.low;
      if (g == GlucoseContext.fasting) {
        if (v < 110) return ReadingLevel.normal;
        if (v < 126) return ReadingLevel.borderline;
        return ReadingLevel.high;
      }
      if (v < 140) return ReadingLevel.normal;
      if (v < 200) return ReadingLevel.borderline;
      return ReadingLevel.high;
    case HealthCheckKind.pressure:
      final d = v2 ?? 0;
      if (lim != null) {
        if (v < 90 || (d > 0 && d < 60)) return ReadingLevel.low;
        return v >= lim.sys || d >= lim.dia
            ? ReadingLevel.high
            : ReadingLevel.normal;
      }
      if (v >= 180 || d >= 110) return ReadingLevel.veryHigh;
      if (v >= 140 || d >= 90) return ReadingLevel.high;
      if (v >= 130 || d >= 85) return ReadingLevel.borderline;
      if (v < 90 || (d > 0 && d < 60)) return ReadingLevel.low;
      return ReadingLevel.normal;
    case HealthCheckKind.weight:
      if (!ctx.bmiAllowed) return null;
      final b = bmiOf(v.toDouble(), ctx.heightCm);
      if (b == null) return null;
      if (b < 18.5) return ReadingLevel.low;
      if (b < 25) return ReadingLevel.normal;
      if (b < 30) return ReadingLevel.borderline;
      return ReadingLevel.high;
    case HealthCheckKind.pulse:
      if (v < 60) return ReadingLevel.low;
      if (v <= 100) return ReadingLevel.normal;
      return ReadingLevel.high;
    case HealthCheckKind.temperature:
      if (v < 35) return ReadingLevel.low;
      if (v < 37.5) return ReadingLevel.normal;
      if (v < 38) return ReadingLevel.borderline;
      return ReadingLevel.high;
    case HealthCheckKind.oxygen:
      if (v >= 95) return ReadingLevel.normal;
      if (v >= 92) return ReadingLevel.borderline;
      return ReadingLevel.low;
    case HealthCheckKind.medicine || HealthCheckKind.other:
      return null;
  }
}

/// تسمية الوزن مع مؤشر الكتلة: «زيادة» بدل «حدّي».
String levelLabel(HealthCheckKind k, ReadingLevel l) =>
    k == HealthCheckKind.weight
    ? switch (l) {
        ReadingLevel.low => 'نحافة',
        ReadingLevel.normal => 'طبيعي',
        ReadingLevel.borderline => 'زيادة',
        _ => 'سمنة',
      }
    : l.label;

/// شارة الوسم الصغيرة جنب الرقم.
class LevelChip extends StatelessWidget {
  const LevelChip(this.kind, this.level, {super.key, this.text});
  final HealthCheckKind kind;
  final ReadingLevel level;
  final String? text;
  @override
  Widget build(BuildContext context) {
    final col = level.color(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(
        color: col.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        text ?? levelLabel(kind, level),
        style: T.micro.copyWith(color: col, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// إعدادات الوسم من بياناتك: حدود طبيبك، طولك، والحمل والعمر.
RangeContext rangeContextOf(AppData d) {
  final pregnant = d.rules.any(
    (r) =>
        r.validTo == null &&
        r.config is MotherConfig &&
        (r.config as MotherConfig).stage == MotherStage.pregnant,
  );
  return RangeContext.of(d.meta, profile: d.profile, pregnant: pregnant);
}
