import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/providers.dart';

// ---------------------------------------------------------------------------
// ترتيب الخانات حسب استعمالك: كل شبكة لها اسم (scope)، ونعدّ كم مرة اخترت
// كل خانة فيها. الأكثر استعمالًا يطلع أول.
// - قبل ما تستعمل الشبكة 3 مرات نخلي الترتيب الأصلي (ما نخربط على الجديد).
// - التعادل يرجع للترتيب الأصلي، عشان الخانات ما تتنطط بدون سبب.
// - العدّ «يبرد» مع الوقت: كل اختيار جديد يقلل القديم شوي، فاللي بطّلته ينزل.
// ---------------------------------------------------------------------------

String _key(String scope) => 'use.$scope';

/// عدّاد كل خانة في الشبكة.
Map<String, double> usageOf(Map<String, String> meta, String scope) {
  final raw = meta[_key(scope)];
  if (raw == null) return const {};
  try {
    return {
      for (final e in (jsonDecode(raw) as Map).entries)
        '${e.key}': (e.value as num).toDouble(),
    };
  } catch (_) {
    return const {};
  }
}

/// يرتّب القائمة: الأكثر استعمالًا أول، والباقي بترتيبه الأصلي.
List<T> byUsage<T>(
  Map<String, String> meta,
  String scope,
  List<T> items,
  String Function(T) id,
) {
  final u = usageOf(meta, scope);
  final total = u.values.fold<double>(0, (a, b) => a + b);
  if (total < 3) return items;
  final order = [for (var i = 0; i < items.length; i++) i];
  order.sort((a, b) {
    final d = (u[id(items[b])] ?? 0).compareTo(u[id(items[a])] ?? 0);
    return d != 0 ? d : a.compareTo(b);
  });
  return [for (final i in order) items[i]];
}

/// أكثر [n] خانات استعمالًا (لو فيه استعمال كافي)، وإلا [fallback].
Set<String> topUsed(
  Map<String, String> meta,
  String scope,
  Iterable<String> ids,
  int n,
  Set<String> fallback,
) {
  final u = usageOf(meta, scope);
  final total = u.values.fold<double>(0, (a, b) => a + b);
  if (total < 3) return fallback;
  final list = ids.toList();
  final sorted = byUsage(meta, scope, list, (s) => s);
  // نخلي الأساسية اللي ما لها بديل مستعمل أكثر منها.
  final top = sorted.where((s) => (u[s] ?? 0) > 0).take(n).toList();
  for (final f in list.where(fallback.contains)) {
    if (top.length >= n) break;
    if (!top.contains(f)) top.add(f);
  }
  return top.toSet();
}

/// سجّل إنك اخترت [id] في الشبكة [scope].
Future<void> noteUse(WidgetRef ref, String scope, String id) async {
  final data = ref.read(appDataProvider);
  final u = Map<String, double>.of(usageOf(data.meta, scope));
  // تبريد خفيف عشان العادات القديمة تنزل لو بطّلتها.
  for (final k in u.keys.toList()) {
    final v = u[k]! * 0.97;
    if (v < 0.2) {
      u.remove(k);
    } else {
      u[k] = double.parse(v.toStringAsFixed(2));
    }
  }
  u[id] = (u[id] ?? 0) + 1;
  await ref.read(appDataProvider.notifier).setMeta(_key(scope), jsonEncode(u));
}
