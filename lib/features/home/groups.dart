import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/cloud/cloud.dart';
import '../../state/providers.dart';
import '../challenges/challenges.dart';

// ---------------------------------------------------------------------------
// «مشاركة»: مجموعة (بيت، عائلة، أصحاب…) تدخلها بكود من 6 أرقام، وكل
// مجموعة تختار وش تتشارك فيه (طلبات، مقاضي، مناسبات، تحديات).
// اللي ينشارك بس: مناسبات مشتركة وردودها، طلبات، قائمة مقاضي، وتحديات
// مشتركة (عدد الأيام بس). يومك نفسه يبقى في مزامنتك المشفّرة.
// تحتاج حساب. التحديث لما تفتح الصفحة أو تسحب، والتنبيه الفوري لاحقًا.
// ---------------------------------------------------------------------------

enum GroupKind {
  home('بيتنا'),
  friends('أصحابي');

  const GroupKind(this.label);
  final String label;
}

/// وش تتشارك فيه المجموعة. اللي ما تختاره ما يطلع فيها أبدًا.
enum GroupFeature {
  request('طلبات البيت', 'جيب الحليب، مرّ الصيدلية… واللي يسويه يعلّم «تمّ»'),
  shop('المقاضي', 'قائمة وحدة للكل، اللي يشتري يشطب'),
  event('المناسبات', 'زيارات وطلعات، كل واحد يرد «بحضر» أو «أعتذر»'),
  challenge('التحديات', 'مشي، ماء، ورد… تتشجّعون أو تتنافسون'),
  poll('التصويت', 'سؤال وخيارات، وكل واحد يصوّت'),
  rota('جدول الأدوار', 'مين يوصّل، مين يطبخ… وكل واحد يطلع دوره في يومه');

  const GroupFeature(this.label, this.blurb);
  final String label;
  final String blurb;

  SharedKind get kind => SharedKind.values.byName(name);
}

/// مجموعات جاهزة: الاسم والأقسام محددة، وتقدر تغيّرها.
enum GroupTemplate {
  home('البيت', 'بيتنا', GroupKind.home, {
    GroupFeature.request,
    GroupFeature.shop,
    GroupFeature.event,
    GroupFeature.rota,
  }),
  couple('إحنا الاثنين', 'إحنا', GroupKind.home, {
    GroupFeature.request,
    GroupFeature.shop,
    GroupFeature.event,
    GroupFeature.challenge,
    GroupFeature.poll,
  }),
  family('العائلة', 'العائلة', GroupKind.friends, {
    GroupFeature.event,
    GroupFeature.poll,
    GroupFeature.challenge,
  }),
  friends('الأصحاب', 'الربع', GroupKind.friends, {
    GroupFeature.event,
    GroupFeature.poll,
    GroupFeature.challenge,
  }),
  team('فريق تحدي', 'تحدي الربع', GroupKind.friends, {GroupFeature.challenge}),
  custom('مجموعة على كيفك', '', GroupKind.friends, {});

  const GroupTemplate(this.label, this.defaultName, this.kind, this.features);
  final String label;
  final String defaultName;
  final GroupKind kind;
  final Set<GroupFeature> features;

  String get blurb => this == custom
      ? 'تسمّيها وتختار أقسامها'
      : [
          for (final f in GroupFeature.values)
            if (features.contains(f)) f.label,
        ].join('، ');

  static GroupTemplate? byName(String? n) => values.asNameMap()[n];
}

class Member {
  const Member({required this.userId, required this.name, this.owner = false});
  final String userId;
  final String name;
  final bool owner;
}

class Group {
  const Group({
    required this.id,
    required this.kind,
    required this.name,
    this.members = const [],
    this.features,
    this.template,
  });
  final String id;
  final GroupKind kind;
  final String name;
  final List<Member> members;

  /// null: مجموعة قديمة قبل اختيار الأقسام (كل شي للبيت).
  final Set<GroupFeature>? features;
  final GroupTemplate? template;

  Set<GroupFeature> get on =>
      features ??
      (kind == GroupKind.home
          ? GroupFeature.values.toSet()
          : {GroupFeature.event, GroupFeature.challenge});

  bool has(GroupFeature f) => on.contains(f);

  String nameOf(String? userId) =>
      members.where((m) => m.userId == userId).firstOrNull?.name ?? 'عضو';
}

/// أنواع اللي ينشارك.
///
/// poll: تصويت {q, o: [خيارات], until?}، والرد status 'vote' value {o: رقم}.
/// rota: جدول أدوار {title, days: [أيام الأسبوع], start, dur, who: [ids], from}.
/// comment: تعليق قصير {on: id البطاقة، text}.
enum SharedKind { event, request, shop, challenge, cheer, poll, rota, comment }

class SharedItem {
  const SharedItem({
    required this.id,
    required this.groupId,
    required this.kind,
    required this.payload,
    required this.by,
    required this.at,
    this.doneBy,
    this.doneAt,
  });
  final String id;
  final String groupId;
  final SharedKind kind;
  final Map<String, Object?> payload;
  final String by;
  final DateTime at;
  final String? doneBy;
  final DateTime? doneAt;

  bool get done => doneBy != null;
  String get text => payload['text'] as String? ?? '';

  /// المناسبة: يومها ووقتها.
  Day? get date =>
      payload['date'] == null ? null : Day.parse(payload['date']! as String);
  int get start => (payload['start'] as num?)?.toInt() ?? 0;
  int get duration => (payload['dur'] as num?)?.toInt() ?? 60;

  static SharedItem fromRow(Map<String, dynamic> r) => SharedItem(
    id: r['id'] as String,
    groupId: r['group_id'] as String,
    kind: SharedKind.values.byName(r['kind'] as String),
    payload: ((r['payload'] as Map?) ?? const {}).cast<String, Object?>(),
    by: r['created_by'] as String,
    at: DateTime.parse(r['created_at'] as String),
    doneBy: r['done_by'] as String?,
    doneAt: r['done_at'] == null
        ? null
        : DateTime.parse(r['done_at'] as String),
  );
}

/// ردّ عضو على عنصر: «بحضر/أعتذر» أو «انضميت» للتحدي (مع عدّه).
class SharedResponse {
  const SharedResponse({
    required this.itemId,
    required this.userId,
    required this.status,
    this.value,
  });
  final String itemId;
  final String userId;

  /// going · sorry · joined · left
  final String status;
  final Map<String, Object?>? value;

  static SharedResponse fromRow(Map<String, dynamic> r) => SharedResponse(
    itemId: r['item_id'] as String,
    userId: r['user_id'] as String,
    status: r['status'] as String,
    value: (r['value'] as Map?)?.cast<String, Object?>(),
  );
}

class GroupsSnapshot {
  const GroupsSnapshot({
    this.groups = const [],
    this.items = const [],
    this.responses = const [],
  });
  final List<Group> groups;
  final List<SharedItem> items;
  final List<SharedResponse> responses;

  List<SharedItem> of(String groupId, SharedKind k) => [
    for (final i in items)
      if (i.groupId == groupId && i.kind == k) i,
  ];

  List<SharedResponse> answers(String itemId) => [
    for (final r in responses)
      if (r.itemId == itemId) r,
  ];

  SharedResponse? answer(String itemId, String? userId) => responses
      .where((r) => r.itemId == itemId && r.userId == userId)
      .firstOrNull;
}

/// الوصول للسيرفر (ينبدل في الاختبارات).
abstract class GroupsRemote {
  String? get myId;
  Future<GroupsSnapshot> fetch();
  Future<String> createGroup(GroupKind kind, String name, String me);
  Future<String> invite(String groupId);
  Future<String> join(String code, String me);
  Future<void> leave(String groupId);
  Future<void> rename(String groupId, String name);
  Future<void> setFeatures(
    String groupId,
    Set<GroupFeature> f,
    GroupTemplate? template,
  );
  Future<void> addItem(String groupId, SharedKind kind, Map<String, Object?> p);
  Future<void> setDone(String itemId, bool done);
  Future<void> deleteItem(String itemId);
  Future<void> respond(
    String itemId,
    String status, [
    Map<String, Object?>? value,
  ]);
}

class SupabaseGroups implements GroupsRemote {
  SupabaseClient get _c => Supabase.instance.client;

  @override
  String? get myId => _c.auth.currentUser?.id;

  @override
  Future<GroupsSnapshot> fetch() async {
    final groups = (await _c.from('groups').select()) as List;
    final members = (await _c.from('group_members').select()) as List;
    final since = DateTime.now()
        .toUtc()
        .subtract(const Duration(days: 60))
        .toIso8601String();
    final items =
        (await _c
                .from('shared_items')
                .select()
                .eq('deleted', false)
                .gte('updated_at', since)
                .order('created_at', ascending: false)
                .limit(400))
            as List;
    final ids = [for (final i in items) (i as Map)['id'] as String];
    final responses = ids.isEmpty
        ? const []
        : (await _c.from('shared_responses').select().inFilter('item_id', ids))
              as List;
    return GroupsSnapshot(
      groups: [
        for (final g in groups.cast<Map<String, dynamic>>())
          Group(
            id: g['id'] as String,
            kind: g['kind'] == 'friends' ? GroupKind.friends : GroupKind.home,
            name: g['name'] as String,
            features: g['features'] is List
                ? {
                    for (final f in (g['features'] as List))
                      ?GroupFeature.values.asNameMap()[f],
                  }
                : null,
            template: GroupTemplate.byName(g['icon'] as String?),
            members: [
              for (final m in members.cast<Map<String, dynamic>>())
                if (m['group_id'] == g['id'])
                  Member(
                    userId: m['user_id'] as String,
                    name: m['name'] as String,
                    owner: m['role'] == 'owner',
                  ),
            ],
          ),
      ],
      items: [
        for (final i in items.cast<Map<String, dynamic>>())
          SharedItem.fromRow(i),
      ],
      responses: [
        for (final r in responses.cast<Map<String, dynamic>>())
          SharedResponse.fromRow(r),
      ],
    );
  }

  @override
  Future<String> createGroup(GroupKind kind, String name, String me) async =>
      await _c.rpc(
            'create_group',
            params: {'p_kind': kind.name, 'p_name': name, 'p_me': me},
          )
          as String;

  @override
  Future<String> invite(String groupId) async =>
      await _c.rpc('create_invite', params: {'p_group': groupId}) as String;

  @override
  Future<String> join(String code, String me) async =>
      await _c.rpc('join_group', params: {'p_code': code, 'p_me': me})
          as String;

  @override
  Future<void> leave(String groupId) =>
      _c.rpc('leave_group', params: {'p_group': groupId});

  @override
  Future<void> rename(String groupId, String name) =>
      _c.from('groups').update({'name': name}).eq('id', groupId);

  @override
  Future<void> setFeatures(
    String groupId,
    Set<GroupFeature> f,
    GroupTemplate? template,
  ) => _c
      .from('groups')
      .update({
        'features': [for (final x in f) x.name],
        'icon': template?.name,
      })
      .eq('id', groupId);

  @override
  Future<void> addItem(
    String groupId,
    SharedKind kind,
    Map<String, Object?> p,
  ) => _c.from('shared_items').insert({
    'group_id': groupId,
    'kind': kind.name,
    'payload': p,
    'created_by': myId,
  });

  @override
  Future<void> setDone(String itemId, bool done) => _c
      .from('shared_items')
      .update({
        'done_by': done ? myId : null,
        'done_at': done ? DateTime.now().toUtc().toIso8601String() : null,
      })
      .eq('id', itemId);

  @override
  Future<void> deleteItem(String itemId) =>
      _c.from('shared_items').update({'deleted': true}).eq('id', itemId);

  @override
  Future<void> respond(
    String itemId,
    String status, [
    Map<String, Object?>? value,
  ]) => _c.from('shared_responses').upsert({
    'item_id': itemId,
    'user_id': myId,
    'status': status,
    'value': value,
  });
}

/// متاح بس لما تكون داخل بحسابك.
final groupsRemoteProvider = Provider<GroupsRemote?>((ref) {
  final signedIn = ref.watch(cloudProvider.select((s) => s.signedIn));
  if (!CloudController.available || !signedIn) return null;
  return SupabaseGroups();
});

class GroupsState {
  const GroupsState({
    this.snap = const GroupsSnapshot(),
    this.loading = false,
    this.loaded = false,
    this.error,
  });
  final GroupsSnapshot snap;
  final bool loading;
  final bool loaded;
  final String? error;
}

/// مفتاح ربط المناسبة المشتركة بحدث في يومك.
String groupEventKey(String itemId) => 'grp.ev.$itemId';

/// اسمك في المجموعات (يتعدّل).
const groupNameKey = 'grp.me';

/// آخر مرة فتحت المجموعة (عشان عدد الجديد مثل الواتساب).
String groupSeenKey(String groupId) => 'grp.seen.$groupId';

/// دورك في جدول الأدوار: مفتاح الحدث اللي ينحط في يومك.
String groupRotaKey(String itemId, Day d) => 'grp.rota.$itemId.${d.key}';

/// جدول الأدوار: مين دوره في يوم [d]؟ (null = ما فيه دور هاليوم)
String? rotaTurn(SharedItem i, Day d) {
  final who = [for (final x in (i.payload['who'] as List?) ?? const []) '$x'];
  final days = {
    for (final x in (i.payload['days'] as List?) ?? const [])
      (x as num).toInt(),
  };
  final from = i.payload['from'] == null
      ? null
      : Day.parse(i.payload['from']! as String);
  if (who.isEmpty || days.isEmpty || from == null) return null;
  if (d.isBefore(from) || !days.contains(d.weekday)) return null;
  var n = 0;
  for (var x = from; x.isBefore(d); x = x.add(1)) {
    if (days.contains(x.weekday)) n++;
  }
  return who[n % who.length];
}

final groupsProvider = NotifierProvider<GroupsController, GroupsState>(
  GroupsController.new,
);

class GroupsController extends Notifier<GroupsState> {
  @override
  GroupsState build() {
    ref.watch(groupsRemoteProvider);
    return const GroupsState();
  }

  GroupsRemote? get _r => ref.read(groupsRemoteProvider);

  Future<void> refresh() async {
    final r = _r;
    if (r == null) return;
    state = GroupsState(snap: state.snap, loading: true, loaded: state.loaded);
    try {
      final snap = await r.fetch();
      state = GroupsState(snap: snap, loaded: true);
      await ref
          .read(appDataProvider.notifier)
          .setMeta('grp.has', snap.groups.isEmpty ? '0' : '1');
      await _pushChallenges(snap);
      await _syncRota(snap);
    } catch (e) {
      state = GroupsState(
        snap: state.snap,
        loaded: state.loaded,
        error: 'ما قدرنا نوصل. تأكد من النت وجرّب مرة ثانية.',
      );
    }
  }

  Future<T?> _run<T>(Future<T> Function(GroupsRemote r) f) async {
    final r = _r;
    if (r == null) return null;
    try {
      final v = await f(r);
      await refresh();
      return v;
    } catch (e) {
      state = GroupsState(
        snap: state.snap,
        loaded: state.loaded,
        error: _err(e),
      );
      return null;
    }
  }

  String _err(Object e) {
    final s = e.toString();
    if (s.contains('bad code') || s.contains('P0002')) {
      return 'الكود غلط أو انتهى. اطلب كود جديد.';
    }
    if (s.contains('group full')) return 'المجموعة مكتملة (12 شخص).';
    if (s.contains('too many')) return 'وصلت الحد (5 مجموعات).';
    return 'ما قدرنا نوصل. تأكد من النت وجرّب مرة ثانية.';
  }

  Future<String?> create(GroupKind k, String name, String me) =>
      _run((r) => r.createGroup(k, name, me));
  Future<String?> invite(String groupId) => _run((r) => r.invite(groupId));
  Future<String?> join(String code, String me) => _run((r) => r.join(code, me));
  Future<void> leave(String groupId) => _run((r) => r.leave(groupId));
  Future<void> add(String groupId, SharedKind k, Map<String, Object?> p) =>
      _run((r) => r.addItem(groupId, k, p));

  /// كذا غرض مرة وحدة (المقاضي والطلبات)، وتحديث واحد بعدها.
  Future<void> addTexts(String groupId, SharedKind k, List<String> texts) =>
      _run((r) async {
        for (final t in texts) {
          await r.addItem(groupId, k, {'text': t});
        }
      });

  /// الأقسام: لو السيرفر ما فيه العمود للحين، نكمل بالافتراضي بدون خطأ.
  Future<void> setFeatures(
    String groupId,
    Set<GroupFeature> f,
    GroupTemplate? t,
  ) async {
    final r = _r;
    if (r == null) return;
    try {
      await r.setFeatures(groupId, f, t);
    } catch (_) {}
    await refresh();
  }

  Future<void> rename(String groupId, String name) =>
      _run((r) => r.rename(groupId, name));

  /// تحدي سوا: ينرسل للمجموعة، واللي أنشأه ينضم على طول.
  Future<void> startChallenge(String groupId, Challenge c) async {
    final me = _r?.myId;
    await add(groupId, SharedKind.challenge, {
      'src': c.src,
      'title': c.title,
      'icon': c.icon,
      if (c.target != null) 'n': c.target,
      if (c.unit != null) 'u': c.unit!.name,
      'd': c.days,
      'g': c.goal,
      'start': c.start.key,
      'mode': c.mode.name,
    });
    final mine = state.snap
        .of(groupId, SharedKind.challenge)
        .where((i) => i.by == me && i.payload['src'] == c.src)
        .firstOrNull;
    if (mine != null) await joinChallenge(mine);
  }

  Future<void> setDone(SharedItem i, bool done) =>
      _run((r) => r.setDone(i.id, done));
  Future<void> delete(SharedItem i) => _run((r) => r.deleteItem(i.id));
  Future<void> respond(
    SharedItem i,
    String status, [
    Map<String, Object?>? value,
  ]) => _run((r) => r.respond(i.id, status, value));

  /// «بحضر»: يدخل يومك حدث بنفس الوقت. «أعتذر»: ينشال.
  Future<void> rsvp(SharedItem i, bool going) async {
    final ctrl = ref.read(appDataProvider.notifier);
    final data = ref.read(appDataProvider);
    final link = data.meta[groupEventKey(i.id)];
    if (going && link == null && i.date != null) {
      final id = 'g${i.id.substring(0, 8)}';
      await ctrl.addOneOff(
        OneOff(
          id: id,
          kind: OneOffKind.event,
          title: i.text,
          date: i.date!,
          start: i.start,
          duration: i.duration,
          icon: i.payload['icon'] as String? ?? 'event',
          note: i.payload['place'] as String?,
        ),
      );
      await ctrl.setMeta(groupEventKey(i.id), id);
    } else if (!going && link != null) {
      await ctrl.deleteOneOff(link);
      await ctrl.deleteMeta(groupEventKey(i.id));
    }
    await respond(i, going ? 'going' : 'sorry');
  }

  /// صوتك في التصويت (لمسة ثانية على نفس الخيار تشيله).
  Future<void> vote(SharedItem i, int option) {
    final mine = state.snap.answer(i.id, _r?.myId);
    final same = mine?.status == 'vote' && mine?.value?['o'] == option;
    return respond(i, same ? 'left' : 'vote', same ? null : {'o': option});
  }

  /// تعليق قصير على بطاقة.
  Future<void> comment(SharedItem on, String text) =>
      add(on.groupId, SharedKind.comment, {'on': on.id, 'text': text});

  /// جدول الأدوار: دورك خلال الأسبوع الجاي يدخل يومك حدث، واللي مو دورك ينشال.
  Future<void> _syncRota(GroupsSnapshot snap) async {
    final me = _r?.myId;
    if (me == null) return;
    final ctrl = ref.read(appDataProvider.notifier);
    final today = ref.read(todayProvider);
    final rotas = [
      for (final i in snap.items)
        if (i.kind == SharedKind.rota) i,
    ];
    final live = {for (final i in rotas) i.id};
    final meta = ref.read(appDataProvider).meta;
    // جدول انحذف أو طلعت من المجموعة: نشيل أحداثه الجاية.
    for (final e in meta.entries.toList()) {
      if (!e.key.startsWith('grp.rota.')) continue;
      final parts = e.key.split('.');
      if (parts.length < 4) continue;
      final day = Day.parse(parts.last);
      if (day.isBefore(today)) continue;
      if (!live.contains(parts[2])) {
        await ctrl.deleteOneOff(e.value);
        await ctrl.deleteMeta(e.key);
      }
    }
    for (final i in rotas) {
      for (var k = 0; k < 7; k++) {
        final d = today.add(k);
        final key = groupRotaKey(i.id, d);
        final have = ref.read(appDataProvider).meta[key];
        final mine = rotaTurn(i, d) == me;
        if (mine && have == null) {
          final id = 'r${i.id.substring(0, 6)}${d.key.replaceAll('-', '')}';
          await ctrl.addOneOff(
            OneOff(
              id: id,
              kind: OneOffKind.event,
              title: '${i.payload['title'] ?? 'دورك'} (دورك)',
              date: d,
              start: (i.payload['start'] as num?)?.toInt() ?? 7 * 60,
              duration: (i.payload['dur'] as num?)?.toInt() ?? 30,
              icon: 'event',
            ),
          );
          await ctrl.setMeta(key, id);
        } else if (!mine && have != null) {
          await ctrl.deleteOneOff(have);
          await ctrl.deleteMeta(key);
        }
      }
    }
  }

  /// تنضم لتحدي مشترك: ينحسب من سجلاتك مثل أي تحدي.
  Future<void> joinChallenge(SharedItem i) async {
    final data = ref.read(appDataProvider);
    final today = ref.read(todayProvider);
    final list = challengesOf(data.meta);
    if (list.any((c) => c.group == i.id)) return;
    final c = sharedChallengeOf(i, today);
    if (c == null) return;
    await ref
        .read(appDataProvider.notifier)
        .setMeta(challengesKey, encodeChallenges([...list, c]));
    await respond(i, 'joined', const {'met': 0});
  }

  /// كل تحدي مشترك انضميت له: نرسل عدّك بس (كم يوم، ورا بعض، اليوم تمّ؟).
  Future<void> _pushChallenges(GroupsSnapshot snap) async {
    final r = _r;
    if (r == null) return;
    final data = ref.read(appDataProvider);
    final today = ref.read(todayProvider);
    final mine = challengesOf(data.meta).where((c) => c.group != null);
    if (mine.isEmpty) return;
    final engine = ref.read(engineProvider);
    for (final c in mine) {
      if (!snap.items.any((i) => i.id == c.group)) continue;
      final p = progressOf(
        c,
        data,
        today,
        fasting: (d) => engine.fastingOn(d) != null,
      );
      final v = {
        'met': p.met,
        'streak': p.streak,
        'today': p.todayMet,
        'd': encodeMarks(p.marks),
      };
      final old = snap.answer(c.group!, r.myId)?.value;
      if (old != null &&
          old['met'] == v['met'] &&
          old['today'] == v['today'] &&
          old['streak'] == v['streak'] &&
          old['d'] == v['d']) {
        continue;
      }
      try {
        await r.respond(c.group!, 'joined', v);
      } catch (_) {}
    }
  }
}

/// التحدي المشترك كما ينحفظ عندك (نفس الشروط، ومرتبط بالمجموعة).
Challenge? sharedChallengeOf(SharedItem i, Day today) {
  final p = i.payload;
  final src = p['src'] as String?;
  if (src == null) return null;
  final start = p['start'] == null ? today : Day.parse(p['start']! as String);
  return Challenge(
    id: 'g${i.id.substring(0, 8)}',
    src: src,
    title: p['title'] as String? ?? '',
    icon: p['icon'] as String? ?? 'star',
    metric: p['n'] == null ? ChallengeMetric.days : ChallengeMetric.amount,
    target: p['n'] as num?,
    unit: ChallengeUnit.values.asNameMap()[p['u']],
    days: (p['d'] as num?)?.toInt() ?? 7,
    goal: (p['g'] as num?)?.toInt() ?? 7,
    start: start,
    mode: p['mode'] == 'compete' ? ChallengeMode.compete : ChallengeMode.coop,
    group: i.id,
  );
}

/// أيام التحدي بحرف لكل يوم (تمّ/نص/فات/اليوم/جاي)، عشان النقاط تطلع
/// للكل بدون ما ترسل سجلاتك.
String encodeMarks(List<DayMark> m) => [
  for (final d in m)
    switch (d) {
      DayMark.met => 'm',
      DayMark.partial => 'p',
      DayMark.missed => 'x',
      DayMark.today => 't',
      DayMark.future => 'f',
    },
].join();

List<DayMark>? decodeMarks(Object? s) => s is! String
    ? null
    : [
        for (final ch in s.split(''))
          switch (ch) {
            'm' => DayMark.met,
            'p' => DayMark.partial,
            'x' => DayMark.missed,
            't' => DayMark.today,
            _ => DayMark.future,
          },
      ];
