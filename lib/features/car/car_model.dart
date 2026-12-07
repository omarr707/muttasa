import 'dart:convert';

import 'package:schedule_core/schedule_core.dart';

// ---------------------------------------------------------------------------
// «سيارتي»: سيارة واحدة، عدادها، وصيانتها بالكيلو أو بالشهور، وأوراقها
// بالتاريخ. كل شي محفوظ في meta (car.*) ويتزامن مع الباقي.
// بدون GPS ولا OBD: العداد تكتبه أنت، ونقدّره بين المرّات من معدّلك الشهري.
// ---------------------------------------------------------------------------

const carKey = 'car.config';
const carTasksKey = 'car.tasks';
const carLogKey = 'car.log';

class Car {
  const Car({this.name = 'سيارتي', this.km, this.kmAt, this.perMonth = 1500});
  final String name;

  /// آخر قراءة للعداد ومتى.
  final int? km;
  final Day? kmAt;

  /// كم تمشي بالشهر تقريبًا.
  final int perMonth;

  /// العداد المتوقع اليوم من آخر قراءة ومعدّلك.
  int? kmOn(Day d) {
    if (km == null) return null;
    final at = kmAt ?? d;
    final days = d.difference(at).clamp(0, 3650);
    return km! + (perMonth * days / 30).round();
  }

  /// «كم العداد؟» مرة بالشهر.
  bool askKm(Day today) =>
      km == null || kmAt == null || today.difference(kmAt!) >= 30;

  Car copyWith({String? name, int? km, Day? kmAt, int? perMonth}) => Car(
    name: name ?? this.name,
    km: km ?? this.km,
    kmAt: kmAt ?? this.kmAt,
    perMonth: perMonth ?? this.perMonth,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    if (km != null) 'km': km,
    if (kmAt != null) 'kmAt': kmAt!.key,
    'perMonth': perMonth,
  };

  static Car fromJson(Map<String, dynamic> j) => Car(
    name: j['name'] as String? ?? 'سيارتي',
    km: (j['km'] as num?)?.toInt(),
    kmAt: j['kmAt'] == null ? null : Day.parse(j['kmAt'] as String),
    perMonth: (j['perMonth'] as num?)?.toInt() ?? 1500,
  );
}

/// بند صيانة (كل كذا كيلو أو كذا شهر، أيهما أول) أو ورقة بتاريخ انتهاء.
class CarTask {
  const CarTask({
    required this.id,
    required this.title,
    required this.icon,
    this.everyKm,
    this.everyMonths,
    this.lastKm,
    this.lastDate,
    this.paper = false,
    this.expires,
    this.on = true,
  });
  final String id;
  final String title;
  final String icon;
  final int? everyKm;
  final int? everyMonths;
  final int? lastKm;
  final Day? lastDate;

  /// ورقة (استمارة، تأمين، فحص): لها تاريخ انتهاء بس.
  final bool paper;
  final Day? expires;
  final bool on;

  CarTask copyWith({
    int? everyKm,
    int? everyMonths,
    int? lastKm,
    Day? lastDate,
    Day? expires,
    bool? on,
    bool clearKm = false,
    bool clearMonths = false,
  }) => CarTask(
    id: id,
    title: title,
    icon: icon,
    everyKm: clearKm ? null : (everyKm ?? this.everyKm),
    everyMonths: clearMonths ? null : (everyMonths ?? this.everyMonths),
    lastKm: lastKm ?? this.lastKm,
    lastDate: lastDate ?? this.lastDate,
    paper: paper,
    expires: expires ?? this.expires,
    on: on ?? this.on,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'icon': icon,
    if (everyKm != null) 'everyKm': everyKm,
    if (everyMonths != null) 'everyMonths': everyMonths,
    if (lastKm != null) 'lastKm': lastKm,
    if (lastDate != null) 'lastDate': lastDate!.key,
    if (paper) 'paper': true,
    if (expires != null) 'expires': expires!.key,
    if (!on) 'on': false,
  };

  static CarTask fromJson(Map<String, dynamic> j) => CarTask(
    id: j['id'] as String,
    title: j['title'] as String,
    icon: j['icon'] as String? ?? 'car',
    everyKm: (j['everyKm'] as num?)?.toInt(),
    everyMonths: (j['everyMonths'] as num?)?.toInt(),
    lastKm: (j['lastKm'] as num?)?.toInt(),
    lastDate: j['lastDate'] == null ? null : Day.parse(j['lastDate'] as String),
    paper: j['paper'] == true,
    expires: j['expires'] == null ? null : Day.parse(j['expires'] as String),
    on: j['on'] != false,
  );
}

/// البنود الافتراضية: أرقام شائعة، وتقدر تعدّلها من دليل سيارتك.
const defaultCarTasks = [
  CarTask(
    id: 'oil',
    title: 'تغيير الزيت',
    icon: 'oil',
    everyKm: 5000,
    everyMonths: 6,
  ),
  CarTask(id: 'rotate', title: 'تدوير الكفرات', icon: 'tyre', everyKm: 10000),
  CarTask(
    id: 'tyres',
    title: 'تبديل الكفرات',
    icon: 'tyre',
    everyKm: 50000,
    everyMonths: 48,
  ),
  CarTask(id: 'battery', title: 'البطارية', icon: 'battery', everyMonths: 24),
  CarTask(id: 'brakes', title: 'الفرامل', icon: 'brakes', everyKm: 30000),
  CarTask(id: 'ac', title: 'صيانة المكيف', icon: 'ac', everyMonths: 12),
  CarTask(id: 'reg', title: 'الاستمارة', icon: 'paper', paper: true),
  CarTask(id: 'ins', title: 'التأمين', icon: 'paper', paper: true),
  CarTask(id: 'mvpi', title: 'الفحص الدوري', icon: 'paper', paper: true),
];

/// متى يستحق البند: بالكيلو، بالتاريخ، أو الاثنين (أيهما أول).
class CarDue {
  const CarDue(this.task, {this.kmLeft, this.daysLeft});
  final CarTask task;
  final int? kmLeft;
  final int? daysLeft;

  /// حان أو قرّب: باقي أقل من 500 كم أو أسبوعين.
  bool get soon =>
      (kmLeft != null && kmLeft! <= 500) ||
      (daysLeft != null && daysLeft! <= 14);
  bool get overdue =>
      (kmLeft != null && kmLeft! <= 0) || (daysLeft != null && daysLeft! <= 0);

  String get text {
    final parts = <String>[];
    if (kmLeft != null) {
      parts.add(
        kmLeft! <= 0
            ? 'تعدّى بـ ${fmtThousands(-kmLeft!)} كم'
            : 'باقي ${fmtThousands(kmLeft!)} كم',
      );
    }
    if (daysLeft != null) {
      parts.add(switch (daysLeft!) {
        < 0 => 'انتهى من ${-daysLeft!} يوم',
        0 => 'اليوم',
        1 => 'بكرة',
        < 60 => 'باقي $daysLeft يوم',
        _ => 'باقي ${(daysLeft! / 30).round()} شهر',
      });
    }
    return nums(parts.isEmpty ? 'سجّل آخر مرة' : parts.join(' · '));
  }
}

CarDue? dueOf(CarTask t, Car car, Day today) {
  if (!t.on) return null;
  if (t.paper) {
    if (t.expires == null) return null;
    return CarDue(t, daysLeft: t.expires!.difference(today));
  }
  int? kmLeft;
  int? daysLeft;
  final now = car.kmOn(today);
  if (t.everyKm != null && t.lastKm != null && now != null) {
    kmLeft = t.lastKm! + t.everyKm! - now;
  }
  if (t.everyMonths != null && t.lastDate != null) {
    daysLeft = t.lastDate!.add(t.everyMonths! * 30).difference(today);
  }
  if (kmLeft == null && daysLeft == null) return null;
  return CarDue(t, kmLeft: kmLeft, daysLeft: daysLeft);
}

/// سجل السيارة: صيانة، بنزين، بنشر، عطل… مع العداد والتكلفة والمكان.
class CarEntry {
  const CarEntry({
    required this.id,
    required this.date,
    required this.at,
    required this.title,
    this.taskId,
    this.km,
    this.cost,
    this.place,
  });
  final String id;
  final Day date;
  final int at;
  final String title;
  final String? taskId;
  final int? km;
  final int? cost;
  final String? place;

  Map<String, Object?> toJson() => {
    'id': id,
    'd': date.key,
    't': at,
    'title': title,
    if (taskId != null) 'task': taskId,
    if (km != null) 'km': km,
    if (cost != null) 'cost': cost,
    if (place != null && place!.isNotEmpty) 'place': place,
  };

  static CarEntry fromJson(Map<String, dynamic> j) => CarEntry(
    id: j['id'] as String,
    date: Day.parse(j['d'] as String),
    at: (j['t'] as num?)?.toInt() ?? 0,
    title: j['title'] as String,
    taskId: j['task'] as String?,
    km: (j['km'] as num?)?.toInt(),
    cost: (j['cost'] as num?)?.toInt(),
    place: j['place'] as String?,
  );
}

Car? carOf(Map<String, String> meta) {
  final raw = meta[carKey];
  if (raw == null) return null;
  try {
    return Car.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
}

List<CarTask> carTasksOf(Map<String, String> meta) {
  final raw = meta[carTasksKey];
  if (raw == null) return defaultCarTasks;
  try {
    return [
      for (final j in jsonDecode(raw) as List)
        CarTask.fromJson(j as Map<String, dynamic>),
    ];
  } catch (_) {
    return defaultCarTasks;
  }
}

List<CarEntry> carLogOf(Map<String, String> meta) {
  final raw = meta[carLogKey];
  if (raw == null) return const [];
  try {
    final l = [
      for (final j in jsonDecode(raw) as List)
        CarEntry.fromJson(j as Map<String, dynamic>),
    ];
    l.sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : b.at.compareTo(a.at);
    });
    return l;
  } catch (_) {
    return const [];
  }
}

/// أقرب البنود المستحقة، الأقرب أول.
List<CarDue> carDues(Map<String, String> meta, Day today) {
  final car = carOf(meta);
  if (car == null) return const [];
  final l = [for (final t in carTasksOf(meta)) ?dueOf(t, car, today)];
  int score(CarDue d) => [
    if (d.kmLeft != null) d.kmLeft! ~/ 50,
    ?d.daysLeft,
  ].reduce((a, b) => a < b ? a : b);
  l.sort((a, b) => score(a).compareTo(score(b)));
  return l;
}

/// تنبيهات الأوراق: قبل أسبوعين وقبل يوم، الساعة 9 الصبح.
List<PlannedNotification> carNotifications(
  Map<String, String> meta,
  Day today,
) {
  if (carOf(meta) == null) return const [];
  final out = <PlannedNotification>[];
  for (final t in carTasksOf(meta)) {
    if (!t.on || !t.paper || t.expires == null) continue;
    for (final before in const [14, 1]) {
      final d = t.expires!.add(-before);
      if (d.isBefore(today) || d.difference(today) > 30) continue;
      final key = 'car:${t.id}#$before';
      out.add(
        PlannedNotification(
          id: notificationId(d, key),
          date: d,
          minute: 9 * 60,
          kind: NotifyKind.appointments,
          itemKey: key,
          title: '${t.title} تنتهي ${before == 1 ? 'بكرة' : 'بعد أسبوعين'}',
          body: 'جدّدها وسجّل التاريخ الجديد في «سيارتي».',
          important: true,
        ),
      );
    }
  }
  return out;
}
