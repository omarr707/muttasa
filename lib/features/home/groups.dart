import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schedule_core/schedule_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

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
  home('بيتنا', 'بيتنا', GroupKind.home, {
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
  friends('أصحابي', 'الربع', GroupKind.friends, {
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

  /// يطلعون أول، والباقي تحت «المزيد» (umar 2026-12-25).
  bool get main => this == home || this == friends;
}

class Member {
  const Member({
    required this.userId,
    required this.name,
    this.owner = false,
    this.muted = false,
    this.shopSummary = false,
  });
  final String userId;
  final String name;
  final bool owner;

  /// كتم إشعارات المجموعة (لي أنا).
  final bool muted;

  /// إشعار واحد بعد ما يخلص أحد التسوّق (مقفول افتراضيًا).
  final bool shopSummary;
}

class Group {
  const Group({
    required this.id,
    required this.kind,
    required this.name,
    this.members = const [],
    this.features,
    this.template,
    this.photo,
  });
  final String id;
  final GroupKind kind;

  /// صورة المجموعة (مسارها في مخزن المجموعة)، أو null = أيقونة القالب.
  final String? photo;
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

  Member? member(String? userId) =>
      members.where((m) => m.userId == userId).firstOrNull;

  /// المنشئ (أو أقدم مالك).
  String? get ownerId => members.where((m) => m.owner).firstOrNull?.userId;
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

  /// الطلعة بعدة مواعيد يصوّتون عليها: [{date, start, dur}].
  List<EventOpt> get opts => [
    for (final o in (payload['opts'] as List?) ?? const [])
      if (o is Map) EventOpt.fromJson(o.cast<String, Object?>()),
  ];
  bool get isProposal => opts.length > 1;

  /// المنظّم أكّد موعد (رقم الخيار).
  int? get confirmedOpt => (payload['conf'] as num?)?.toInt();
  bool get confirmed => !isProposal || confirmedOpt != null;

  /// رقم نسخة الموعد: يزيد كل ما تغيّر الوقت بعد التأكيد.
  int get rev => (payload['rev'] as num?)?.toInt() ?? 1;

  /// التصويت يقفل.
  DateTime? get until => DateTime.tryParse('${payload['until'] ?? ''}');
  bool get votingClosed => until != null && DateTime.now().isAfter(until!);

  /// صورة الغلاف (مسار في المخزن) ورابط التشويقي.
  String? get cover => payload['cover'] as String?;
  String? get trailer => payload['trailer'] as String?;

  /// الطلب موجّه لشخص.
  String? get to => payload['to'] as String?;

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

/// موعد مقترح للطلعة.
class EventOpt {
  const EventOpt({required this.date, required this.start, required this.dur});
  final Day date;
  final int start;
  final int dur;

  Map<String, Object?> toJson() => {
    'date': date.key,
    'start': start,
    'dur': dur,
  };

  factory EventOpt.fromJson(Map<String, Object?> j) => EventOpt(
    date: Day.parse(j['date']! as String),
    start: (j['start'] as num?)?.toInt() ?? 20 * 60,
    dur: (j['dur'] as num?)?.toInt() ?? 120,
  );
}

/// تفاعل بإيموجي (واحد لكل شخص على البطاقة).
class SharedReaction {
  const SharedReaction({
    required this.itemId,
    required this.userId,
    required this.emoji,
  });
  final String itemId;
  final String userId;
  final String emoji;
}

/// ردّ عضو على عنصر: «بحضر/أعتذر» أو «انضميت» للتحدي (مع عدّه).
class SharedResponse {
  const SharedResponse({
    required this.itemId,
    required this.userId,
    required this.status,
    this.value,
    this.at,
  });
  final String itemId;
  final String userId;

  /// آخر مرة ردّ (للتصويت: متى صوّت).
  final DateTime? at;

  /// going · sorry · joined · left
  final String status;
  final Map<String, Object?>? value;

  static SharedResponse fromRow(Map<String, dynamic> r) => SharedResponse(
    itemId: r['item_id'] as String,
    at: DateTime.tryParse('${r['updated_at'] ?? ''}'),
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
    this.reactions = const [],
    this.blocked = const {},
  });
  final List<Group> groups;
  final List<SharedItem> items;
  final List<SharedResponse> responses;
  final List<SharedReaction> reactions;

  /// اللي حجبتهم: بطاقاتهم ما تطلع لك.
  final Set<String> blocked;

  List<SharedReaction> reactionsOf(String itemId) => [
    for (final r in reactions)
      if (r.itemId == itemId) r,
  ];

  Group? group(String id) => groups.where((g) => g.id == id).firstOrNull;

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

  /// صورة المجموعة (مسار في المخزن، أو null تشيلها).
  Future<void> setPhoto(String groupId, String? path) async {}
  Future<void> setFeatures(
    String groupId,
    Set<GroupFeature> f,
    GroupTemplate? template,
  );

  /// يرجّع رقم البطاقة الجديدة (للإشعار وفتحها).
  Future<String?> addItem(
    String groupId,
    SharedKind kind,
    Map<String, Object?> p,
  );

  /// كذا عنصر في طلب واحد (المقاضي): أسرع بكثير من واحد واحد.
  Future<List<String>> addItems(
    String groupId,
    SharedKind kind,
    List<Map<String, Object?>> ps,
  ) async => [for (final p in ps) ?await addItem(groupId, kind, p)];

  /// بطاقات برقم يولّده الجهاز: لو انرسلت قبل والرد ضاع، الإعادة ما
  /// تكررها. يرجّع الأرقام اللي انضافت فعلًا هالمرة (عشان الإشعار).
  Future<List<String>> putItems(
    String groupId,
    SharedKind kind,
    List<(String, Map<String, Object?>)> ps,
  ) async => [for (final (_, p) in ps) ?await addItem(groupId, kind, p)];
  Future<void> setDone(String itemId, bool done);
  Future<void> deleteItem(String itemId);
  Future<void> respond(
    String itemId,
    String status, [
    Map<String, Object?>? value,
  ]);

  /// المنظّم يأكّد أو يغيّر موعد الطلعة.
  Future<void> updateItem(String itemId, Map<String, Object?> payload) async {}

  /// إيموجي على البطاقة (null = تشيله).
  Future<void> react(String itemId, String? emoji) async {}
  Future<void> report(String itemId, String reason) async {}
  Future<void> block(String userId) async {}
  Future<void> unblock(String userId) async {}

  /// دعوة مرتبطة ببطاقة (رابط واتساب يفتحها).
  Future<String> inviteFor(String groupId, String? itemId) => invite(groupId);
  Future<(String, String?)> joinInvite(String code, String me) async =>
      (await join(code, me), null);
  Future<void> revokeInvites(String groupId) async {}

  /// كتم المجموعة وملخّص المقاضي (لي أنا).
  Future<void> setPrefs(
    String groupId, {
    required bool muted,
    required bool shopSummary,
  }) async {}
  Future<void> registerPush(
    String token,
    String platform, {
    bool hideDetails = false,
  }) async {}

  /// يرسل إشعار للي يهمهم (السيرفر يقرر مين، ويحترم الكتم والحجب).
  Future<void> notify(String itemId, String event) async {}

  /// صور البطاقات: مخزن خاص بالمجموعة.
  Future<String?> uploadMedia(String groupId, List<int> bytes) async => null;
  Future<List<int>?> loadMedia(String path) async => null;

  /// تحديث فوري: يرجّع دالة توقف الاستماع.
  void Function() listen(void Function() onChange) => () {};
}

class SupabaseGroups extends GroupsRemote {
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
    // الإيموجي والحجب: لو الجدول مو موجود للحين نكمل بدونها.
    var reactions = const [];
    var blocks = const [];
    try {
      if (ids.isNotEmpty) {
        reactions =
            (await _c
                    .from('shared_reactions')
                    .select()
                    .inFilter('item_id', ids))
                as List;
      }
      blocks = (await _c.from('user_blocks').select('blocked')) as List;
    } catch (_) {}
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
            photo: g['photo'] as String?,
            members: [
              for (final m in members.cast<Map<String, dynamic>>())
                if (m['group_id'] == g['id'])
                  Member(
                    userId: m['user_id'] as String,
                    name: m['name'] as String,
                    owner: m['role'] == 'owner',
                    muted: m['muted'] == true,
                    shopSummary: m['shop_summary'] == true,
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
      reactions: [
        for (final r in reactions.cast<Map<String, dynamic>>())
          SharedReaction(
            itemId: r['item_id'] as String,
            userId: r['user_id'] as String,
            emoji: r['emoji'] as String,
          ),
      ],
      blocked: {
        for (final b in blocks.cast<Map<String, dynamic>>())
          b['blocked'] as String,
      },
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
  Future<void> setPhoto(String groupId, String? path) =>
      _c.from('groups').update({'photo': path}).eq('id', groupId);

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
  Future<String?> addItem(
    String groupId,
    SharedKind kind,
    Map<String, Object?> p,
  ) async {
    final r = await _c
        .from('shared_items')
        .insert({
          'group_id': groupId,
          'kind': kind.name,
          'payload': p,
          'created_by': myId,
        })
        .select('id')
        .single();
    return r['id'] as String?;
  }

  @override
  Future<List<String>> addItems(
    String groupId,
    SharedKind kind,
    List<Map<String, Object?>> ps,
  ) async {
    if (ps.isEmpty) return const [];
    final rows = await _c
        .from('shared_items')
        .insert([
          for (final p in ps)
            {
              'group_id': groupId,
              'kind': kind.name,
              'payload': p,
              'created_by': myId,
            },
        ])
        .select('id');
    return [for (final r in rows) r['id'] as String];
  }

  @override
  Future<List<String>> putItems(
    String groupId,
    SharedKind kind,
    List<(String, Map<String, Object?>)> ps,
  ) async {
    if (ps.isEmpty) return const [];
    // ON CONFLICT DO NOTHING: المكرر ما ينضاف ولا يرجع (فما ينعاد إشعاره).
    final rows = await _c
        .from('shared_items')
        .upsert([
          for (final (id, p) in ps)
            {
              'id': id,
              'group_id': groupId,
              'kind': kind.name,
              'payload': p,
              'created_by': myId,
            },
        ], ignoreDuplicates: true)
        .select('id');
    return [for (final r in rows) r['id'] as String];
  }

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

  @override
  Future<void> updateItem(String itemId, Map<String, Object?> payload) =>
      _c.from('shared_items').update({'payload': payload}).eq('id', itemId);

  @override
  Future<void> react(String itemId, String? emoji) => emoji == null
      ? _c
            .from('shared_reactions')
            .delete()
            .eq('item_id', itemId)
            .eq('user_id', myId!)
      : _c.from('shared_reactions').upsert({
          'item_id': itemId,
          'user_id': myId,
          'emoji': emoji,
        });

  @override
  Future<void> report(String itemId, String reason) => _c
      .from('shared_reports')
      .upsert({'item_id': itemId, 'reporter': myId, 'reason': reason});

  @override
  Future<void> block(String userId) =>
      _c.from('user_blocks').upsert({'blocker': myId, 'blocked': userId});

  @override
  Future<void> unblock(String userId) => _c
      .from('user_blocks')
      .delete()
      .eq('blocker', myId!)
      .eq('blocked', userId);

  @override
  Future<String> inviteFor(String groupId, String? itemId) async =>
      await _c.rpc(
            'create_invite',
            params: {'p_group': groupId, 'p_item': itemId},
          )
          as String;

  @override
  Future<(String, String?)> joinInvite(String code, String me) async {
    final r =
        (await _c.rpc('join_invite', params: {'p_code': code, 'p_me': me})
                as Map)
            .cast<String, Object?>();
    return (r['group']! as String, r['item'] as String?);
  }

  @override
  Future<void> revokeInvites(String groupId) =>
      _c.rpc('revoke_invites', params: {'p_group': groupId});

  @override
  Future<void> setPrefs(
    String groupId, {
    required bool muted,
    required bool shopSummary,
  }) => _c
      .from('group_members')
      .update({'muted': muted, 'shop_summary': shopSummary})
      .eq('group_id', groupId)
      .eq('user_id', myId!);

  @override
  Future<void> registerPush(
    String token,
    String platform, {
    bool hideDetails = false,
  }) => _c.from('push_tokens').upsert({
    'token': token,
    'user_id': myId,
    'platform': platform,
    'hide_details': hideDetails,
    'updated_at': DateTime.now().toUtc().toIso8601String(),
  });

  @override
  Future<void> notify(String itemId, String event) async {
    try {
      await _c.functions.invoke(
        'group-notify',
        body: {'item': itemId, 'event': event},
      );
    } catch (_) {}
  }

  @override
  Future<String?> uploadMedia(String groupId, List<int> bytes) async {
    final path =
        '$groupId/${DateTime.now().millisecondsSinceEpoch}_${myId!.substring(0, 6)}.jpg';
    await _c.storage
        .from('group-media')
        .uploadBinary(
          path,
          Uint8List.fromList(bytes),
          fileOptions: const FileOptions(contentType: 'image/jpeg'),
        );
    return path;
  }

  @override
  Future<List<int>?> loadMedia(String path) async {
    try {
      return await _c.storage.from('group-media').download(path);
    } catch (_) {
      return null;
    }
  }

  @override
  void Function() listen(void Function() onChange) {
    final ch = _c.channel('grp-${DateTime.now().millisecondsSinceEpoch}');
    for (final t in ['shared_items', 'shared_responses', 'shared_reactions']) {
      ch.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: t,
        callback: (_) => onChange(),
      );
    }
    ch.subscribe();
    return () => _c.removeChannel(ch);
  }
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
    this.sending = const {},
  });
  final GroupsSnapshot snap;
  final bool loading;
  final bool loaded;
  final String? error;

  /// بطاقات ما وصلت السيرفر للحين: ◷ ترسل، أو ! ما وصلت.
  final Map<String, SendState> sending;

  GroupsState copyWith({
    GroupsSnapshot? snap,
    bool? loading,
    bool? loaded,
    String? error,
    bool clearError = false,
    Map<String, SendState>? sending,
  }) => GroupsState(
    snap: snap ?? this.snap,
    loading: loading ?? this.loading,
    loaded: loaded ?? this.loaded,
    error: clearError ? null : (error ?? this.error),
    sending: sending ?? this.sending,
  );
}

/// حالة الإرسال: ◷ بالطريق، ! ما وصل (فيه «إعادة المحاولة»).
/// ✓ = ما عاد في الطابور (انحفظ في السيرفر). ما فيه ✓✓: ما عندنا
/// إيصال استلام من الأجهزة الثانية.
enum SendState { pending, failed }

/// عملية تنتظر السيرفر. تنحفظ في الجهاز (meta grp.outbox) فتكمل لو
/// انقفل التطبيق. كل عملية تتكرر بأمان: البطاقة برقم من الجهاز،
/// والتأشير والرد يكتبون نفس القيمة.
class OutOp {
  OutOp({
    required this.op,
    required this.item,
    required this.at,
    this.groupId,
    this.kind,
    this.payload,
    this.done,
    this.status,
    this.value,
    this.notify = false,
    this.failed = false,
    this.tries = 0,
  });

  /// add · done · respond · update · delete
  final String op;
  final String item;
  final DateTime at;
  final String? groupId;
  final SharedKind? kind;
  final Map<String, Object?>? payload;
  final bool? done;
  final String? status;
  final Map<String, Object?>? value;
  final bool notify;
  bool failed;
  int tries;

  Map<String, Object?> toJson() => {
    'op': op,
    'i': item,
    'at': at.toUtc().toIso8601String(),
    'g': ?groupId,
    'k': ?kind?.name,
    'p': ?payload,
    'd': ?done,
    's': ?status,
    'v': ?value,
    if (notify) 'n': true,
    if (failed) 'f': true,
    if (tries > 0) 't': tries,
  };

  static OutOp? fromJson(Object? j) {
    if (j is! Map) return null;
    final m = j.cast<String, Object?>();
    final op = m['op'] as String?;
    final item = m['i'] as String?;
    if (op == null || item == null) return null;
    return OutOp(
      op: op,
      item: item,
      at: DateTime.tryParse('${m['at']}')?.toLocal() ?? DateTime.now(),
      groupId: m['g'] as String?,
      kind: SharedKind.values.asNameMap()[m['k']],
      payload: (m['p'] as Map?)?.cast<String, Object?>(),
      done: m['d'] as bool?,
      status: m['s'] as String?,
      value: (m['v'] as Map?)?.cast<String, Object?>(),
      notify: m['n'] == true,
      failed: m['f'] == true,
      tries: (m['t'] as num?)?.toInt() ?? 0,
    );
  }
}

/// مفتاح الطابور في الجهاز.
const groupOutboxKey = 'grp.outbox';

/// كم أخذ: الظهور على الشاشة، والحفظ في السيرفر (بالملّي ثانية).
class SendTiming {
  SendTiming(this.start);
  final DateTime start;
  int? uiMs;
  int? serverMs;
}

/// مفتاح ربط المناسبة المشتركة بحدث في يومك.
String groupEventKey(String itemId) => 'grp.ev.$itemId';

/// اسمك في المجموعات (يتعدّل).
const groupNameKey = 'grp.me';

/// آخر مرة فتحت المجموعة (عشان عدد الجديد مثل الواتساب).
String groupSeenKey(String groupId) => 'grp.seen.$groupId';

/// بطاقات انقرت بعد آخر [groupSeenKey]: {رقم البطاقة: وقت آخر شي شفته فيها}.
String groupReadKey(String groupId) => 'grp.read.$groupId';

/// طلب عليك وله يوم: مفتاحه في يومك (+ رقم الطلب).
const groupRequestPrefix = 'grp.req.';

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

/// بصمة جدول الأدوار: نفس المهمة والأيام والوقت والمدة والترتيب.
String rotaSignature(SharedItem i) {
  final p = i.payload;
  final days = [
    for (final x in (p['days'] as List?) ?? const []) (x as num).toInt(),
  ]..sort();
  return [
    '${p['title'] ?? ''}'.trim(),
    days.join(','),
    '${p['start']}',
    '${p['dur']}',
    ((p['who'] as List?) ?? const []).join(','),
  ].join('|');
}

/// الجداول المكررة: الأقدم من كل نسخة بس هو اللي يدخل يومك.
/// يرجّع رقم الأصل لكل نسخة مكررة.
Map<String, String> rotaDuplicates(Iterable<SharedItem> items) {
  final rotas =
      [
        for (final i in items)
          if (i.kind == SharedKind.rota) i,
      ]..sort((a, b) {
        final t = a.at.compareTo(b.at);
        return t != 0 ? t : a.id.compareTo(b.id);
      });
  final first = <String, String>{};
  final dup = <String, String>{};
  for (final i in rotas) {
    final k = '${i.groupId}|${rotaSignature(i)}';
    final orig = first[k];
    if (orig == null) {
      first[k] = i.id;
    } else {
      dup[i.id] = orig;
    }
  }
  return dup;
}

/// البطاقة اللي نوصل لها في صفحة مجموعتها (بعد النشر، أو من الإشعار
/// والرابط): (المجموعة، البطاقة، رقم يتغيّر كل طلب).
final groupFocus = ValueNotifier<(String, String, int)?>(null);
var _focusN = 0;
void focusSharedItem(String groupId, String itemId) =>
    groupFocus.value = (groupId, itemId, ++_focusN);

/// اختيارات صوت واحد: {os: [..]} للمتعدد، أو {o: رقم}.
Set<int> pollChoices(Map<String, Object?>? v) {
  final os = v?['os'];
  if (os is List) return {for (final x in os) (x as num).toInt()};
  final o = (v?['o'] as num?)?.toInt();
  return o == null ? <int>{} : {o};
}

final groupsProvider = NotifierProvider<GroupsController, GroupsState>(
  GroupsController.new,
);

class GroupsController extends Notifier<GroupsState> {
  @override
  GroupsState build() {
    final r = ref.watch(groupsRemoteProvider);
    // تحديث فوري: أي تغيير من جهاز ثاني (تأشير غرض، صوت، تأكيد موعد).
    if (r != null) {
      Timer? t;
      final stop = r.listen(() {
        t?.cancel();
        t = Timer(const Duration(milliseconds: 600), refresh);
      });
      ref.onDispose(() {
        t?.cancel();
        stop();
      });
    }
    ref.onDispose(() => _retry?.cancel());
    ref.listen(appDataProvider.select((d) => d.logs), (_, _) => _onDayLog());
    // الصيام والنوم ينحفظون برّا السجلات، والتحدي يحتاج يوصل بنفس اللحظة.
    ref.listen(
      appDataProvider.select(
        (d) => [
          for (final e in d.meta.entries)
            if (e.key.startsWith('fast.') || e.key.startsWith('sleep.n.'))
              '${e.key}=${e.value}',
        ].join('|'),
      ),
      (_, _) => unawaited(_pushChallenges(state.snap)),
    );
    return const GroupsState();
  }

  String? get myId => _r?.myId;

  GroupsRemote? get _r => ref.read(groupsRemoteProvider);

  /// آخر نسخة من السيرفر (قبل ما نركّب عليها اللي بالطريق).
  GroupsSnapshot _raw = const GroupsSnapshot();

  Future<void> refresh() async {
    final r = _r;
    if (r == null) return;
    _loadOutbox();
    state = state.copyWith(loading: true, clearError: true);
    final started = DateTime.now();
    try {
      final raw = await r.fetch();
      // اللي حجبته ما تطلع بطاقاته.
      final snap = raw.blocked.isEmpty
          ? raw
          : GroupsSnapshot(
              groups: raw.groups,
              items: [
                for (final i in raw.items)
                  if (!raw.blocked.contains(i.by)) i,
              ],
              responses: raw.responses,
              reactions: raw.reactions,
              blocked: raw.blocked,
            );
      _raw = snap;
      // اللي انرسل قبل هالجلب صار في نسخة السيرفر.
      _sent.removeWhere((o) => !(_sentAt[o] ?? started).isAfter(started));
      _sentAt.removeWhere((o, _) => !_sent.contains(o));
      state = GroupsState(
        snap: _overlay(snap),
        loaded: true,
        sending: _sendingMap(),
      );
      // المزامنة مع يومك بعد ما تطلع البطاقات، بدون ما ننتظرها: الإضافة
      // كانت تعلّق ثواني لين يخلص كل هذا.
      unawaited(_afterFetch(snap));
      unawaited(_flush());
    } catch (e) {
      state = state.copyWith(
        loading: false,
        error: 'ما قدرنا نوصل. تأكد من النت وجرّب مرة ثانية.',
      );
    }
  }

  // -------------------------------------------------------------------------
  // الطابور: اللي تنشره يطلع على طول، وينرسل ورا الكواليس.
  // -------------------------------------------------------------------------

  final List<OutOp> _outbox = [];

  /// انرسلت وتنتظر أول جلب بعدها (عشان ما تختفي البطاقة لحظة).
  final List<OutOp> _sent = [];
  final Map<OutOp, DateTime> _sentAt = {};
  bool _outboxLoaded = false;
  Future<void>? _flushing;
  Timer? _retry;

  /// كم أخذ كل إرسال (للقياس: الظهور مقابل الحفظ).
  final Map<String, SendTiming> timings = {};

  void _loadOutbox() {
    if (_outboxLoaded) return;
    _outboxLoaded = true;
    final s = ref.read(appDataProvider).meta[groupOutboxKey];
    if (s == null || s.isEmpty) return;
    try {
      for (final j in jsonDecode(s) as List) {
        final o = OutOp.fromJson(j);
        if (o != null) _outbox.add(o);
      }
    } catch (_) {}
  }

  Future<void> _saveOutbox() async {
    final ctrl = ref.read(appDataProvider.notifier);
    if (_outbox.isEmpty) {
      await ctrl.deleteMeta(groupOutboxKey);
    } else {
      await ctrl.setMeta(
        groupOutboxKey,
        jsonEncode([for (final o in _outbox) o.toJson()]),
      );
    }
  }

  Map<String, SendState> _sendingMap() => {
    for (final o in _outbox)
      o.item: o.failed ? SendState.failed : SendState.pending,
  };

  /// نسخة السيرفر + اللي بالطريق (بالترتيب).
  GroupsSnapshot _overlay(GroupsSnapshot raw) {
    final ops = [..._sent, ..._outbox];
    if (ops.isEmpty) return raw;
    final me = myId ?? 'me';
    final items = [...raw.items];
    final responses = [...raw.responses];
    for (final o in ops) {
      switch (o.op) {
        case 'add':
          if (items.any((i) => i.id == o.item)) continue;
          items.insert(
            0,
            SharedItem(
              id: o.item,
              groupId: o.groupId!,
              kind: o.kind!,
              payload: o.payload ?? const {},
              by: me,
              at: o.at,
            ),
          );
        case 'done':
          final k = items.indexWhere((i) => i.id == o.item);
          if (k < 0) continue;
          final i = items[k];
          items[k] = SharedItem(
            id: i.id,
            groupId: i.groupId,
            kind: i.kind,
            payload: i.payload,
            by: i.by,
            at: i.at,
            doneBy: o.done! ? me : null,
            doneAt: o.done! ? o.at : null,
          );
        case 'update':
          final k = items.indexWhere((i) => i.id == o.item);
          if (k < 0) continue;
          final i = items[k];
          items[k] = SharedItem(
            id: i.id,
            groupId: i.groupId,
            kind: i.kind,
            payload: o.payload ?? i.payload,
            by: i.by,
            at: i.at,
            doneBy: i.doneBy,
            doneAt: i.doneAt,
          );
        case 'delete':
          items.removeWhere((i) => i.id == o.item);
        case 'respond':
          final k = responses.indexWhere(
            (r) => r.itemId == o.item && r.userId == me,
          );
          final r = SharedResponse(
            itemId: o.item,
            userId: me,
            status: o.status!,
            value: o.value,
            at: k < 0 ? o.at : responses[k].at ?? o.at,
          );
          k < 0 ? responses.add(r) : responses[k] = r;
      }
    }
    return GroupsSnapshot(
      groups: raw.groups,
      items: items,
      responses: responses,
      reactions: raw.reactions,
      blocked: raw.blocked,
    );
  }

  void _publish() {
    state = state.copyWith(snap: _overlay(_raw), sending: _sendingMap());
  }

  /// يدخل العملية: تطلع على الشاشة الحين، وتنحفظ في الجهاز، وتنرسل.
  void _enqueue(OutOp o) {
    _loadOutbox();
    if (_raw.groups.isEmpty && state.snap.groups.isNotEmpty) _raw = state.snap;
    final t = timings.putIfAbsent(o.item, () => SendTiming(o.at));
    _outbox.add(o);
    _publish();
    // زمن الظهور: لين ترتسم أول شاشة فيها البطاقة.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      t.uiMs ??= DateTime.now().difference(t.start).inMilliseconds;
    });
    SchedulerBinding.instance.scheduleFrame();
    unawaited(_saveOutbox());
    unawaited(_flush());
  }

  /// «إعادة المحاولة» على بطاقة ما وصلت.
  Future<void> retry(String itemId) async {
    for (final o in _outbox) {
      if (o.item == itemId) {
        o.failed = false;
        o.tries = 0;
      }
    }
    _publish();
    await _flush();
  }

  /// تشيل بطاقة ما وصلت (ما راحت لأحد).
  Future<void> discard(String itemId) async {
    _outbox.removeWhere((o) => o.item == itemId);
    _publish();
    await _saveOutbox();
  }

  /// للاختبارات: ينتظر الطابور لين يفضى (أو يوقف على فشل).
  @visibleForTesting
  Future<void> flushed() async {
    while (_flushing != null) {
      await _flushing;
    }
  }

  @visibleForTesting
  List<OutOp> get outbox => List.unmodifiable(_outbox);

  Future<void> _flush() async {
    if (_flushing != null) return _flushing;
    final done = Completer<void>();
    _flushing = done.future;
    var sentAny = false;
    try {
      while (true) {
        final r = _r;
        if (r == null) break;
        // أول عملية ما فشلت، وما تعتمد على بطاقة لسا ما وصلت.
        final waiting = {
          for (final o in _outbox)
            if (o.op == 'add' && o.failed) o.item,
        };
        final o = _outbox
            .where(
              (o) => !o.failed && (o.op == 'add' || !waiting.contains(o.item)),
            )
            .firstOrNull;
        if (o == null) break;
        try {
          await _send(r, o);
          _outbox.remove(o);
          _sent.add(o);
          _sentAt[o] = DateTime.now();
          final t = timings[o.item];
          if (t != null) {
            t.serverMs = DateTime.now().difference(t.start).inMilliseconds;
            debugPrint(
              'group send ${o.op} ${o.item}: ui ${t.uiMs}ms, '
              'server ${t.serverMs}ms',
            );
          }
          sentAny = true;
        } catch (e) {
          o.tries++;
          o.failed = true;
        }
        _publish();
        await _saveOutbox();
      }
    } finally {
      _flushing = null;
      done.complete();
    }
    if (_outbox.any((o) => o.failed)) {
      _scheduleRetry();
    } else {
      _retry?.cancel();
    }
    if (sentAny) unawaited(refresh());
  }

  /// يعيد المحاولة لحاله: 5 ث، 20 ث، دقيقة، ثم كل 5 دقايق.
  void _scheduleRetry() {
    _retry?.cancel();
    final n = _outbox.map((o) => o.tries).fold(0, (a, b) => a > b ? a : b);
    final wait = switch (n) {
      <= 1 => const Duration(seconds: 5),
      2 => const Duration(seconds: 20),
      3 => const Duration(minutes: 1),
      _ => const Duration(minutes: 5),
    };
    _retry = Timer(wait, () {
      for (final o in _outbox) {
        o.failed = false;
      }
      unawaited(_flush());
    });
  }

  /// التطبيق رجع قدّام: نكمل اللي ما انرسل على طول.
  void resume() {
    _loadOutbox();
    if (_outbox.isEmpty) return;
    for (final o in _outbox) {
      o.failed = false;
    }
    unawaited(_flush());
  }

  Future<void> _send(GroupsRemote r, OutOp o) async {
    switch (o.op) {
      case 'add':
        // كذا غرض ورا بعض لنفس المجموعة (المقاضي): طلب واحد.
        final batch = [
          for (final x in _outbox)
            if (x.op == 'add' &&
                !x.failed &&
                x.groupId == o.groupId &&
                x.kind == o.kind &&
                x.notify == o.notify)
              x,
        ];
        final added = await r.putItems(o.groupId!, o.kind!, [
          for (final x in batch) (x.item, x.payload ?? const {}),
        ]);
        // الباقي من الدفعة انرسل معها.
        for (final x in batch) {
          if (identical(x, o)) continue;
          _outbox.remove(x);
          _sent.add(x);
          _sentAt[x] = DateTime.now();
          final t = timings[x.item];
          if (t != null) {
            t.serverMs = DateTime.now().difference(t.start).inMilliseconds;
          }
        }
        if (o.notify) {
          for (final id in added) {
            unawaited(r.notify(id, 'new'));
          }
        }
      case 'done':
        await r.setDone(o.item, o.done!);
      case 'respond':
        await r.respond(o.item, o.status!, o.value);
      case 'update':
        await r.updateItem(o.item, o.payload!);
      case 'delete':
        await r.deleteItem(o.item);
    }
  }

  Future<void>? _syncing;
  GroupsSnapshot? _syncNext;

  /// وحدة ورا الثانية: لو جا تحديث وهي شغالة، تعيد مرة وحدة بآخر نسخة.
  Future<void> _afterFetch(GroupsSnapshot snap) async {
    if (_syncing != null) {
      _syncNext = snap;
      return;
    }
    final done = Completer<void>();
    _syncing = done.future;
    var cur = snap;
    try {
      while (true) {
        try {
          await ref
              .read(appDataProvider.notifier)
              .setMeta('grp.has', cur.groups.isEmpty ? '0' : '1');
          await _pushChallenges(cur);
          await _syncRota(cur);
          await _syncEvents(cur);
          await _syncRequests(cur);
        } catch (_) {}
        final n = _syncNext;
        if (n == null) break;
        _syncNext = null;
        cur = n;
      }
    } finally {
      _syncing = null;
      done.complete();
    }
  }

  /// للاختبارات: ينتظر المزامنة لين تخلص.
  @visibleForTesting
  Future<void> settled() async {
    while (_syncing != null) {
      await _syncing;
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
      state = state.copyWith(loading: false, error: _err(e));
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

  /// يضيف بطاقة: تطلع عندك على طول، وتنرسل ورا الكواليس (ولو انقفل
  /// التطبيق تكمل بعدين). الإشعار للي يهمهم بعد ما توصل.
  Future<String?> add(
    String groupId,
    SharedKind k,
    Map<String, Object?> p,
  ) async {
    if (_r == null) return null;
    final id = const Uuid().v4();
    _enqueue(
      OutOp(
        op: 'add',
        item: id,
        at: DateTime.now(),
        groupId: groupId,
        kind: k,
        payload: p,
        notify: _notifyOnAdd(k, p),
      ),
    );
    // النشر يرجعك لنفس المجموعة وتنزل عند البطاقة الجديدة.
    if (k != SharedKind.cheer) focusSharedItem(groupId, id);
    return id;
  }

  /// الإشعار للدعوة والاقتراح والتصويت، والطلب الموجّه لشخص. الباقي صامت.
  bool _notifyOnAdd(SharedKind k, Map<String, Object?> p) => switch (k) {
    SharedKind.event || SharedKind.poll => true,
    SharedKind.request => p['to'] != null,
    _ => false,
  };

  /// كذا غرض مرة وحدة (المقاضي والطلبات)، وتحديث واحد بعدها.
  /// [to]: طلب موجّه لشخص (يوصله إشعار)، وإلا للكل.
  Future<List<String>> addTexts(
    String groupId,
    SharedKind k,
    List<String> texts, {
    String? to,
  }) async => [
    for (final t in texts) ?await add(groupId, k, {'text': t, 'to': ?to}),
  ];

  /// كذا بطاقة جاهزة مرة وحدة (نشر قائمة كاملة): تنرسل دفعة وحدة.
  Future<void> addMany(
    String groupId,
    SharedKind k,
    List<Map<String, Object?>> ps,
  ) async {
    if (_r == null) return;
    for (final p in ps) {
      _enqueue(
        OutOp(
          op: 'add',
          item: const Uuid().v4(),
          at: DateTime.now(),
          groupId: groupId,
          kind: k,
          payload: p,
          notify: _notifyOnAdd(k, p),
        ),
      );
    }
  }

  /// تعديل بطاقة (كمية، سعر، اسم): يبان على طول وينرسل ورا الكواليس.
  /// قيمة null تشيل الحقل.
  Future<void> update(SharedItem i, Map<String, Object?> patch) async {
    if (_r == null) return;
    final cur = state.snap.items.where((x) => x.id == i.id).firstOrNull ?? i;
    final p = {...cur.payload, ...patch}..removeWhere((_, v) => v == null);
    // تعديل أحدث يغني عن اللي ينتظر قبله.
    _outbox.removeWhere((o) => o.op == 'update' && o.item == i.id);
    _enqueue(OutOp(op: 'update', item: i.id, at: DateTime.now(), payload: p));
  }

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

  /// صورة جديدة للمجموعة: ترفعها ثم تحطها.
  Future<bool> setPhoto(String groupId, List<int>? bytes) async {
    final ok = await _run<bool>((r) async {
      final path = bytes == null ? null : await r.uploadMedia(groupId, bytes);
      if (bytes != null && path == null) return false;
      await r.setPhoto(groupId, path);
      return true;
    });
    return ok ?? false;
  }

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

  /// «تمّ» أو تأشير غرض: يتغيّر على طول، وينرسل ورا الكواليس.
  Future<void> setDone(SharedItem i, bool done) async {
    if (_r == null) return;
    _enqueue(OutOp(op: 'done', item: i.id, at: DateTime.now(), done: done));
    if (i.kind == SharedKind.shop) _shopTick(i, done);
  }

  /// ملخّص التسوّق: بعد ما يهدأ التأشير دقيقتين، إشعار واحد للي مفعّلينه.
  final _shopTimers = <String, Timer>{};
  final _shopCount = <String, int>{};
  final _shopLast = <String, String>{};
  void _shopTick(SharedItem i, bool done) {
    final g = i.groupId;
    _shopLast[g] = i.id;
    _shopCount[g] = ((_shopCount[g] ?? 0) + (done ? 1 : -1)).clamp(0, 999);
    _shopTimers[g]?.cancel();
    _shopTimers[g] = Timer(const Duration(minutes: 2), () {
      final n = _shopCount.remove(g) ?? 0;
      _shopTimers.remove(g);
      _shopLast.remove(g);
      if (n > 0) unawaited(_r?.notify(i.id, 'shop_done'));
    });
  }

  /// «خلّصت التسوّق»: الملخّص ينرسل الحين مرة وحدة ([send])، أو ما ينرسل.
  void endShop(String groupId, {required bool send}) {
    _shopTimers.remove(groupId)?.cancel();
    _shopCount.remove(groupId);
    final id = _shopLast.remove(groupId);
    if (send && id != null) unawaited(_r?.notify(id, 'shop_done'));
  }

  /// حذف بطاقة أو غرض: يختفي على طول وينرسل ورا الكواليس.
  Future<void> delete(SharedItem i) async {
    if (_r == null) return;
    // ما انرسل أصلًا: نشيله من الطابور بس.
    final unsent = _outbox.any(
      (o) => o.op == 'add' && o.item == i.id && o.failed,
    );
    if (unsent) return discard(i.id);
    _outbox.removeWhere((o) => o.op == 'update' && o.item == i.id);
    _enqueue(OutOp(op: 'delete', item: i.id, at: DateTime.now()));
  }

  /// ردّك (حضور، صوت، «عليّ»…): يطلع على طول، وينرسل ورا الكواليس.
  Future<void> respond(
    SharedItem i,
    String status, [
    Map<String, Object?>? value,
  ]) async {
    if (_r == null) return;
    _enqueue(
      OutOp(
        op: 'respond',
        item: i.id,
        at: DateTime.now(),
        status: status,
        value: value,
      ),
    );
  }

  /// «بحضر»: يدخل يومك حدث بنفس الوقت (ويتذكّر نسخة الموعد). «أعتذر»: ينشال.
  Future<void> rsvp(SharedItem i, bool going) async {
    await _linkEvent(i, going);
    await respond(i, going ? 'going' : 'sorry', {'rev': i.rev});
  }

  /// يضيف موعد البطاقة ليومك أو يشيله (وتذكيراته معه).
  Future<void> _linkEvent(SharedItem i, bool on) async {
    final ctrl = ref.read(appDataProvider.notifier);
    final link = ref.read(appDataProvider).meta[groupEventKey(i.id)];
    if (on && link == null && i.date != null) {
      final id = 'g${i.id.substring(0, 8)}r${i.rev}';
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
      await ctrl.setMeta(groupEventRevKey(i.id), '${i.rev}');
    } else if (!on && link != null) {
      await ctrl.deleteOneOff(link);
      await ctrl.deleteMeta(groupEventKey(i.id));
      await ctrl.deleteMeta(groupEventRevKey(i.id));
    }
  }

  /// حالتي مع المناسبة/الطلعة.
  AttendState attendOf(SharedItem i, [GroupsSnapshot? snap]) {
    final s = snap ?? state.snap;
    final a = s.answer(i.id, myId);
    if (i.isProposal && i.confirmedOpt == null) {
      return a?.status == 'vote' ? AttendState.voted : AttendState.vote;
    }
    if (a?.status == 'going') {
      final rev = (a!.value?['rev'] as num?)?.toInt() ?? 1;
      return rev == i.rev ? AttendState.going : AttendState.changed;
    }
    if (a?.status == 'sorry') return AttendState.sorry;
    return AttendState.invited;
  }

  /// التصويت على مواعيد الطلعة: أكثر من موعد، أو «ما يناسبني أي موعد».
  /// [auto]: «أضف الموعد لي إذا تأكّد أحد اختياراتي» (يبدأ غير محدد).
  Future<void> voteTimes(
    SharedItem i,
    Set<int> picks, {
    bool none = false,
    bool auto = false,
  }) => respond(i, 'vote', {
    'o': none ? <int>[] : (picks.toList()..sort()),
    if (none) 'none': true,
    if (auto && !none) 'auto': true,
  });

  /// المنظّم يأكّد موعد: البطاقة تتحدّث للكل.
  Future<void> confirmTime(SharedItem i, int opt) async {
    final o = i.opts[opt];
    await _run((r) async {
      await r.updateItem(i.id, {
        ...i.payload,
        'conf': opt,
        'date': o.date.key,
        'start': o.start,
        'dur': o.dur,
        'rev': 1,
      });
      unawaited(r.notify(i.id, 'confirmed'));
    });
    // المنظّم حاضر.
    final fresh = state.snap.items.where((x) => x.id == i.id).firstOrNull;
    if (fresh != null) await rsvp(fresh, true);
  }

  /// تغيير موعد مؤكد: نسخة جديدة، والكل يأكّد من جديد. التذكير القديم ينشال.
  Future<void> changeTime(SharedItem i, EventOpt o) async {
    await _run((r) async {
      await r.updateItem(i.id, {
        ...i.payload,
        'date': o.date.key,
        'start': o.start,
        'dur': o.dur,
        'rev': i.rev + 1,
      });
      unawaited(r.notify(i.id, 'changed'));
    });
    final fresh = state.snap.items.where((x) => x.id == i.id).firstOrNull;
    if (fresh != null) await rsvp(fresh, true);
  }

  /// بعد كل تحديث: الموعد اللي تغيّر ينشال من يومك لين تأكّد، واللي
  /// تأكّد وأنت مفعّل «أضف لي» ينضاف.
  Future<void> _syncEvents(GroupsSnapshot snap) async {
    final me = myId;
    if (me == null) return;
    final meta = ref.read(appDataProvider).meta;
    for (final i in snap.items) {
      if (i.kind != SharedKind.event || i.date == null) continue;
      final link = meta[groupEventKey(i.id)];
      final linkedRev = int.tryParse(meta[groupEventRevKey(i.id)] ?? '') ?? 1;
      if (link != null && linkedRev != i.rev) {
        await _linkEvent(i, false);
        continue;
      }
      final a = snap.answer(i.id, me);
      if (link == null &&
          i.isProposal &&
          i.rev == 1 &&
          a?.status == 'vote' &&
          a?.value?['auto'] == true &&
          ((a?.value?['o'] as List?) ?? const []).contains(i.confirmedOpt)) {
        await _linkEvent(i, true);
        try {
          await _r?.respond(i.id, 'going', {'rev': i.rev});
        } catch (_) {}
      }
    }
  }

  /// «بانتظار ردّك»: دعوات ما رديت عليها، مواعيد تغيّرت، طلعات تصويتها
  /// مفتوح، وطلبات موجّهة لك.
  List<SharedItem> pending([String? groupId]) {
    final s = state.snap;
    final me = myId;
    final today = ref.read(todayProvider);
    final out = <SharedItem>[];
    for (final i in s.items) {
      if (groupId != null && i.groupId != groupId) continue;
      if (i.by == me && i.kind != SharedKind.event) continue;
      switch (i.kind) {
        case SharedKind.event:
          final st = attendOf(i, s);
          if (st == AttendState.vote && !i.votingClosed) out.add(i);
          if ((st == AttendState.invited && i.by != me) ||
              st == AttendState.changed) {
            if (i.date != null && !i.date!.isBefore(today)) out.add(i);
          }
        case SharedKind.request:
          if (targetOf(i, s) == me && !i.done && claimerOf(i, s) == null) {
            out.add(i);
          }
        case SharedKind.poll:
          final until = i.until;
          if (s.answer(i.id, me) == null &&
              (until == null || DateTime.now().isBefore(until))) {
            out.add(i);
          }
        default:
      }
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }

  /// لمين الطلب الحين؟ لو الشخص قال «ما أقدر» يصير لأي أحد (null).
  String? targetOf(SharedItem i, [GroupsSnapshot? snap]) {
    final to = i.to;
    if (to == null) return null;
    return (snap ?? state.snap).answer(i.id, to)?.status == 'left' ? null : to;
  }

  /// الطلب: مين قال «عليّ». لو قالوها اثنين بنفس اللحظة، الأسبق عند
  /// السيرفر (وقت السيرفر نفسه للكل) هو صاحبه، فالجهازين يشوفون نفس الشخص.
  String? claimerOf(SharedItem i, [GroupsSnapshot? snap]) {
    final cs = (snap ?? state.snap)
        .answers(i.id)
        .where((r) => r.status == 'claim')
        .toList();
    if (cs.isEmpty) return null;
    cs.sort((a, b) {
      final ta = a.at, tb = b.at;
      if (ta != null && tb != null && ta != tb) return ta.compareTo(tb);
      if (ta == null && tb != null) return 1;
      if (tb == null && ta != null) return -1;
      return a.userId.compareTo(b.userId);
    });
    return cs.first.userId;
  }

  /// «عليّ»: يطلع لك على طول، وبعد ما يأكّد السيرفر نشوف مين سبق.
  /// يرجّع اسم اللي سبقك (وردّك يتشال)، أو null لو صار عليك.
  Future<String?> claim(SharedItem i) async {
    await respond(i, 'claim');
    await flushed();
    if (_outbox.any((o) => o.item == i.id)) return null;
    await refresh();
    final fresh = state.snap.items.where((x) => x.id == i.id).firstOrNull;
    final who = fresh == null ? null : claimerOf(fresh);
    if (who == null || who == myId) return null;
    await respond(i, 'left');
    return state.snap.group(i.groupId)?.nameOf(who) ?? 'أحد ثاني';
  }

  /// «رجّعه للمجموعة».
  Future<void> release(SharedItem i) => respond(i, 'left');

  /// إيموجي: لمسة على نفس الإيموجي تشيله.
  Future<void> react(SharedItem i, String emoji) {
    final mine = state.snap
        .reactionsOf(i.id)
        .where((r) => r.userId == myId)
        .firstOrNull;
    return _run((r) => r.react(i.id, mine?.emoji == emoji ? null : emoji));
  }

  Future<void> report(SharedItem i, String reason) =>
      _run((r) => r.report(i.id, reason));
  Future<void> block(String userId) => _run((r) => r.block(userId));
  Future<void> unblock(String userId) => _run((r) => r.unblock(userId));

  /// رابط واتساب يفتح البطاقة نفسها بعد ما ينضم.
  Future<String?> inviteLink(String groupId, [String? itemId]) =>
      _run((r) async => inviteUrl(await r.inviteFor(groupId, itemId)));

  /// رابط أو كود: ينضم (لو مو عضو) ويرجّع المجموعة والبطاقة.
  Future<(String, String?)?> openInvite(String code, String me) =>
      _run((r) => r.joinInvite(code, me));

  Future<void> revokeInvites(String groupId) =>
      _run((r) => r.revokeInvites(groupId));

  Future<void> setPrefs(
    String groupId, {
    required bool muted,
    required bool shopSummary,
  }) =>
      _run((r) => r.setPrefs(groupId, muted: muted, shopSummary: shopSummary));

  /// قفل التطبيق بعد التسوّق: نرسل الملخّص على طول بدل ما ننتظر.
  void flushShop() {
    for (final g in [..._shopTimers.keys]) {
      final t = _shopTimers.remove(g);
      if (t == null) continue;
      t.cancel();
      final n = _shopCount.remove(g) ?? 0;
      final id = _shopLast.remove(g);
      if (n > 0 && id != null) unawaited(_r?.notify(id, 'shop_done'));
    }
  }

  /// صورة الغلاف: ترتفع لمخزن المجموعة.
  Future<String?> upload(String groupId, List<int> bytes) =>
      _run<String?>((r) => r.uploadMedia(groupId, bytes));

  /// صوتك في التصويت (لمسة ثانية على نفس الخيار تشيله).
  /// لو التصويت «أكثر من إجابة»: اللمسة تضيف الخيار أو تشيله من اختياراتك.
  Future<void> vote(SharedItem i, int option) {
    final mine = state.snap.answer(i.id, _r?.myId);
    if (i.payload['multi'] == true) {
      final cur = mine?.status == 'vote' ? pollChoices(mine!.value) : <int>{};
      cur.contains(option) ? cur.remove(option) : cur.add(option);
      if (cur.isEmpty) return respond(i, 'left');
      final l = cur.toList()..sort();
      return respond(i, 'vote', {'o': l.first, 'os': l});
    }
    final same = mine?.status == 'vote' && mine?.value?['o'] == option;
    return respond(i, same ? 'left' : 'vote', same ? null : {'o': option});
  }

  /// تعليق قصير على بطاقة.
  Future<String?> comment(SharedItem on, String text) =>
      add(on.groupId, SharedKind.comment, {'on': on.id, 'text': text});

  /// الطلب اللي عليك وله يوم: يدخل يومك. لو أنجزته من «يومي» يكمل عند
  /// المجموعة، ولو كمّله أحد أو رجع للمجموعة ينشال من يومك.
  Future<void> _syncRequests(GroupsSnapshot snap) async {
    final me = myId;
    if (me == null || _reqBusy) return;
    _reqBusy = true;
    try {
      await _linkRequests(snap, me);
    } finally {
      _reqBusy = false;
    }
  }

  bool _reqBusy = false;

  Future<void> _linkRequests(GroupsSnapshot snap, String me) async {
    final ctrl = ref.read(appDataProvider.notifier);
    final today = ref.read(todayProvider);
    final byId = {
      for (final i in snap.items)
        if (i.kind == SharedKind.request) i.id: i,
    };
    bool doneInDay(String oneOffId) {
      final key = 'once:$oneOffId';
      return ref
          .read(appDataProvider)
          .logs
          .values
          .any((l) => l.itemKey == key && l.status == ItemStatus.done);
    }

    for (final e in {...ref.read(appDataProvider).meta}.entries) {
      if (!e.key.startsWith(groupRequestPrefix)) continue;
      final i = byId[e.key.substring(groupRequestPrefix.length)];
      final mine = i != null && !i.done && claimerOf(i, snap) == me;
      final logged = doneInDay(e.value);
      if (mine && !logged) continue;
      if (mine) {
        await setDone(i, true);
      } else if (!logged) {
        await ctrl.deleteOneOff(e.value);
      }
      await ctrl.deleteMeta(e.key);
    }
    for (final i in byId.values) {
      final d = i.date;
      if (d == null || d.isBefore(today) || i.done) continue;
      if (claimerOf(i, snap) != me) continue;
      final key = '$groupRequestPrefix${i.id}';
      if (ref.read(appDataProvider).meta.containsKey(key)) continue;
      final before = (i.payload['before'] as num?)?.toInt();
      final id = 'q${i.id.substring(0, 8)}';
      if (doneInDay(id)) continue;
      await ctrl.addOneOff(
        OneOff(
          id: id,
          kind: OneOffKind.task,
          title: i.text,
          date: d,
          start: before == null ? null : (before - 30).clamp(0, 1410),
          duration: 30,
          note: snap.group(i.groupId)?.name,
        ),
      );
      await ctrl.setMeta(key, id);
    }
  }

  /// أنجزت طلب من «يومي» أو سجّلت لتحدي؟ يوصل المجموعة على طول، بدون ما تفتحها.
  void _onDayLog() {
    final hit = ref
        .read(appDataProvider)
        .meta
        .keys
        .any((k) => k.startsWith(groupRequestPrefix));
    if (hit) unawaited(_syncRequests(state.snap));
    // وتقدّمك في التحدي يوصلهم بنفس اللحظة.
    unawaited(_pushChallenges(state.snap));
  }

  /// جدول الأدوار: دورك خلال الأسبوع الجاي يدخل يومك حدث، واللي مو دورك ينشال.
  Future<void> _syncRota(GroupsSnapshot snap) async {
    final me = _r?.myId;
    if (me == null) return;
    final ctrl = ref.read(appDataProvider.notifier);
    final today = ref.read(todayProvider);
    // جدول انحفظ أكثر من مرة (ضغطات ورا بعض): الأصل بس يدخل يومك،
    // فيطلع دورك مرة وحدة وتذكير واحد.
    final dups = rotaDuplicates(snap.items);
    final rotas = [
      for (final i in snap.items)
        if (i.kind == SharedKind.rota && !dups.containsKey(i.id)) i,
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
        'today': p.latestMet,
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

/// حالتي مع المناسبة أو الطلعة.
enum AttendState {
  /// طلعة بعدة مواعيد: ما صوّتت.
  vote,

  /// صوّتت وتنتظر تأكيد المنظّم.
  voted,

  /// موعد مؤكد وما رديت.
  invited,

  /// حضورك مؤكد.
  going,

  /// اعتذرت.
  sorry,

  /// تغيّر الموعد بعد ما أكّدت: أكّد من جديد.
  changed,
}

/// نسخة الموعد اللي في يومك (عشان نعرف لو تغيّر).
String groupEventRevKey(String itemId) => 'grp.evrev.$itemId';

/// رابط الدعوة: يفتح التطبيق لو موجود، وإلا صفحة التحميل والكود.
String inviteUrl(String code) => 'https://muttasa.app/j/?c=$code';

/// يطلع الكود من رابط الدعوة (أو الكود نفسه).
String? inviteCodeOf(String s) {
  final u = Uri.tryParse(s.trim());
  final c = u?.queryParameters['c'];
  if (c != null && RegExp(r'^\d{6}$').hasMatch(c)) return c;
  final m = RegExp(r'\d{3}\s?\d{3}').firstMatch(s);
  return m?.group(0)?.replaceAll(' ', '');
}
