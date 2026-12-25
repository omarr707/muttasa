import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import '../../core/art/logo.dart' show LogoLoader;
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/cloud/cloud.dart';
import '../../state/providers.dart';
import 'settings_screen.dart' show SettingsPage;
import '../../core/app_sheet.dart';

/// «حسابك والمزامنة»: اختياري. بدونه التطبيق يشتغل مثل ما هو على جهازك.
class AccountPage extends ConsumerWidget {
  const AccountPage({super.key, this.restore = false});

  /// من صفحة البداية: «عندي حساب». بعد الدخول نرجع للبداية أو نفتح يومي.
  final bool restore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(cloudProvider);
    final ctrl = ref.read(cloudProvider.notifier);
    if (!CloudController.available) {
      return const SettingsPage(
        title: 'حسابك والمزامنة',
        children: [
          SettingsGroup(
            children: [
              SettingsRow(
                icon: Icons.cloud_off_outlined,
                title: 'ما قدرنا نوصل للسحابة',
                subtitle:
                    'تأكد من النت وافتح التطبيق من جديد. بياناتك على جهازك سليمة.',
              ),
            ],
          ),
        ],
      );
    }
    if (!s.signedIn) {
      return SettingsPage(
        title: 'حسابك والمزامنة',
        children: [
          const SettingsGroup(
            children: [
              SettingsRow(
                icon: Icons.cloud_outlined,
                title: 'احفظ بياناتك في السحابة',
                subtitle:
                    'روتينك وسجلاتك ترجع لك لو غيّرت جوالك. التطبيق يشتغل بدون نت ويزامن لما يتصل.',
              ),
            ],
          ),
          SettingsGroup(
            title: 'ادخل بـ',
            children: [
              if (Platform.isIOS)
                SettingsRow(
                  icon: Icons.apple,
                  title: 'Apple',
                  onTap: () => _run(
                    context,
                    ref,
                    ctrl.signInWithApple,
                    restore: restore,
                  ),
                ),
              SettingsRow(
                icon: Icons.g_mobiledata,
                title: 'Google',
                onTap: () =>
                    _run(context, ref, ctrl.signInWithGoogle, restore: restore),
              ),
              SettingsRow(
                icon: Icons.mail_outline,
                title: 'رمز على الإيميل',
                subtitle: 'نرسل لك رمز على إيميلك، بدون كلمة مرور',
                onTap: () => _emailFlow(context, ref, restore: restore),
              ),
            ],
          ),
          const SettingsGroup(
            title: 'الخصوصية',
            children: [
              SettingsRow(
                icon: Icons.lock_outline,
                title: 'الحساس يتشفّر من جوالك',
                subtitle:
                    'أرقام الناس، الصحة والأدوية، اليوميات، وترك العادات تتشفّر قبل ما ترتفع. خطط ترك العادة الخاصة ما ترتفع أبدًا.',
              ),
            ],
          ),
        ],
      );
    }
    final last = s.lastSyncAt;
    return SettingsPage(
      title: 'حسابك والمزامنة',
      children: [
        SettingsGroup(
          children: [
            SettingsRow(
              icon: Icons.person_outline,
              title: s.email ?? 'حسابك',
              subtitle: 'داخل',
            ),
            SettingsRow(
              icon: s.phase == CloudPhase.error
                  ? Icons.cloud_off_outlined
                  : Icons.cloud_done_outlined,
              title: switch (s.phase) {
                CloudPhase.syncing => 'نزامن الحين…',
                CloudPhase.error => s.error ?? 'ما زامنّا',
                _ => last == null ? 'جاهز' : 'آخر مزامنة ${agoLabel(last)}',
              },
              subtitle: 'تلقائي بعد كل تعديل، ولما ترجع للتطبيق',
              trailing: s.phase == CloudPhase.syncing
                  ? const LogoLoader(size: 20)
                  : null,
              onTap: s.phase == CloudPhase.syncing ? null : ctrl.syncNow,
            ),
          ],
        ),
        SettingsGroup(
          children: [
            SettingsRow(
              icon: Icons.logout,
              title: 'تسجيل الخروج',
              subtitle: 'بياناتك تبقى على هذا الجهاز',
              onTap: () => _run(context, ref, ctrl.signOut, link: false),
            ),
            SettingsRow(
              icon: Icons.delete_forever_outlined,
              title: 'احذف حسابي',
              subtitle: 'يمسح نسختك في السحابة. جهازك ما يتأثر',
              danger: true,
              onTap: () => _confirmDelete(context, ref),
            ),
          ],
        ),
      ],
    );
  }

  /// الدخول بـ Apple من أي شاشة (صفحات البداية مثلًا).
  /// [pop] = نسكّر الصفحة بعد الاسترجاع (لما تكون صفحة الحساب مفتوحة).
  static Future<void> signInApple(
    BuildContext context,
    WidgetRef ref, {
    bool restore = false,
    bool pop = false,
  }) => _run(
    context,
    ref,
    ref.read(cloudProvider.notifier).signInWithApple,
    restore: restore,
    pop: pop,
  );

  /// الدخول بـ Google من أي شاشة.
  static Future<void> signInGoogle(
    BuildContext context,
    WidgetRef ref, {
    bool restore = false,
    bool pop = false,
  }) => _run(
    context,
    ref,
    ref.read(cloudProvider.notifier).signInWithGoogle,
    restore: restore,
    pop: pop,
  );

  /// الدخول برمز الإيميل من أي شاشة.
  static Future<void> signInEmail(
    BuildContext context,
    WidgetRef ref, {
    bool restore = false,
    bool pop = false,
  }) => _emailFlow(context, ref, restore: restore, pop: pop);

  /// يشغّل خطوة دخول، ثم يربط الجهاز (ويسأل أول مرة لو لزم).
  static Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() step, {
    bool link = true,
    bool restore = false,
    bool pop = true,
  }) async {
    try {
      await step();
      if (!link || !context.mounted) return;
      await signedInLink(context, ref);
      if (!context.mounted) return;
      if (!restore) {
        // شاشة تأكيد واضحة بعد الدخول، ثم نرجع للمكان اللي جا منه.
        await Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const SignedInPage()));
        if (pop && context.mounted) Navigator.of(context).maybePop();
        return;
      }
      final found = ref.read(appDataProvider).onboarded;
      toast(
        context,
        found
            ? 'رجّعنا بياناتك'
            : 'ما لقينا بيانات محفوظة. كمّل الأسئلة وتنحفظ في حسابك.',
      );
      if (pop) Navigator.of(context).pop();
    } on AuthException catch (e) {
      if (context.mounted) toast(context, _authMsg(e));
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return;
      if (context.mounted) {
        toast(context, 'ما ضبط الدخول بـ Google. جرّب مرة ثانية.');
      }
    } on PlatformException catch (_) {
      // المستخدم سكّر نافذة Apple.
    } catch (e) {
      if ('$e'.contains('canceled') ||
          '$e'.contains('AuthorizationErrorCode.canceled')) {
        return;
      }
      if (context.mounted) toast(context, 'ما ضبط الدخول. جرّب مرة ثانية.');
    }
  }

  static String _authMsg(AuthException e) {
    final m = e.message.toLowerCase();
    if (m.contains('expired') || m.contains('invalid')) {
      return 'الرمز غلط أو انتهى. اطلب رمز جديد.';
    }
    if (m.contains('rate') || m.contains('seconds')) {
      return 'استنّ شوي قبل ما تطلب رمز ثاني.';
    }
    if (m.contains('provider') || m.contains('not enabled')) {
      return 'طريقة الدخول هذي ما تفعّلت بعد.';
    }
    return 'ما ضبط الدخول: ${e.message}';
  }

  static Future<void> _emailFlow(
    BuildContext context,
    WidgetRef ref, {
    bool restore = false,
    bool pop = true,
  }) async {
    final ok = await showAppSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => const _EmailSheet(),
    );
    if (ok == true && context.mounted) {
      await _run(context, ref, () async {}, restore: restore, pop: pop);
    }
  }

  static Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('نحذف حسابك؟'),
        content: const Text(
          'نمسح حسابك وكل نسختك في السحابة نهائيًا. بياناتك على هذا الجهاز تبقى.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('احذف'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(cloudProvider.notifier).deleteAccount();
      if (context.mounted) toast(context, 'انحذف حسابك. بياناتك على جهازك.');
    } catch (_) {
      if (context.mounted) toast(context, 'ما قدرنا نحذف الحين. جرّب بعد شوي.');
    }
  }
}

/// بعد الدخول: لو في السحابة بيانات وهذا الجهاز فيه بيانات، نسأل مرة وحدة.
Future<void> signedInLink(BuildContext context, WidgetRef ref) async {
  final ctrl = ref.read(cloudProvider.notifier);
  var mode = FirstLink.merge;
  if (await ctrl.needsFirstLinkChoice()) {
    if (!context.mounted) return;
    final pick = await showDialog<FirstLink>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('لقينا بيانات محفوظة لك'),
        content: const Text(
          'حسابك فيه روتين وسجلات من جهاز ثاني. وش نسوي مع اللي على هذا الجهاز؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, FirstLink.merge),
            child: const Text('ادمجهم'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, FirstLink.restore),
            child: const Text('رجّع المحفوظ'),
          ),
        ],
      ),
    );
    mode = pick ?? FirstLink.merge;
  }
  await ctrl.link(mode: mode);
  if (context.mounted) {
    toast(
      context,
      mode == FirstLink.restore
          ? 'رجّعنا بياناتك'
          : 'بياناتك صارت محفوظة في السحابة',
    );
  }
}

class _EmailSheet extends ConsumerStatefulWidget {
  const _EmailSheet();
  @override
  ConsumerState<_EmailSheet> createState() => _EmailSheetState();
}

class _EmailSheetState extends ConsumerState<_EmailSheet> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _emailFocus = FocusNode();
  final _codeFocus = FocusNode();
  final _emailKey = GlobalKey();
  final _codeKey = GlobalKey();
  bool _sent = false;
  bool _busy = false;

  bool get _emailOk =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim());
  bool get _codeOk => RegExp(r'^\d{6,8}$').hasMatch(_code.text.trim());

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _emailFocus.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      await ref.read(cloudProvider.notifier).sendEmailCode(_email.text);
      if (!mounted) return;
      setState(() => _sent = true);
      _codeFocus.requestFocus();
    } on AuthException catch (e) {
      if (mounted) toast(context, AccountPage._authMsg(e));
    } catch (_) {
      if (mounted) toast(context, 'ما قدرنا نرسل الرمز. تأكد من النت.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    setState(() => _busy = true);
    try {
      await ref
          .read(cloudProvider.notifier)
          .verifyEmailCode(_email.text, _code.text);
      if (mounted) Navigator.pop(context, true);
    } on AuthException catch (e) {
      if (mounted) toast(context, AccountPage._authMsg(e));
    } catch (_) {
      if (mounted) toast(context, 'ما ضبط. تأكد من النت وجرّب.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final needs = [
      if (!_emailOk) Need(_emailKey, 'إيميلك', focus: _emailFocus),
      if (_sent && !_codeOk) Need(_codeKey, 'الرمز', focus: _codeFocus),
    ];
    return FormSheet(
      title: 'ادخل برمز على الإيميل',
      subtitle: _sent
          ? 'أرسلنا رمز إلى ${_email.text.trim()}'
          : 'نرسل لك رمز، بدون كلمة مرور',
      saveLabel: _busy ? 'لحظة…' : (_sent ? 'ادخل' : 'أرسل الرمز'),
      saveIcon: _sent ? Icons.login : Icons.send_outlined,
      needs: needs,
      onSave: _busy ? null : (_sent ? _verify : _send),
      children: [
        KeyedSubtree(
          key: _emailKey,
          child: TextField(
            controller: _email,
            focusNode: _emailFocus,
            enabled: !_sent,
            autofocus: true,
            keyboardType: TextInputType.emailAddress,
            textDirection: TextDirection.ltr,
            autofillHints: const [AutofillHints.email],
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: 'name@example.com'),
          ),
        ),
        if (_sent) ...[
          const SizedBox(height: 12),
          KeyedSubtree(
            key: _codeKey,
            child: TextField(
              controller: _code,
              focusNode: _codeFocus,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.center,
              maxLength: 8,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setState(() {}),
              style: T.section.copyWith(letterSpacing: 8),
              decoration: const InputDecoration(
                hintText: '000000',
                counterText: '',
              ),
            ),
          ),
          TextButton(
            onPressed: _busy ? null : () => setState(() => _sent = false),
            child: Text(
              'غيّر الإيميل أو أرسل من جديد',
              style: T.label.copyWith(color: c.ink2),
            ),
          ),
        ],
      ],
    );
  }
}

/// «قبل 5 د» وما شابه، لوقت آخر مزامنة.
String agoLabel(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'الحين';
  if (d.inMinutes < 60) return 'قبل ${d.inMinutes} د';
  if (d.inHours < 24) return 'قبل ${d.inHours} س';
  return 'قبل ${d.inDays} يوم';
}

/// وصف الحساب في سطر: «متصل بـ Apple» أو «متصل بالإيميل» أو «بدون حساب».
String accountBadge(CloudState s) {
  if (!s.signedIn) return 'بدون حساب';
  return s.provider == 'apple' ? 'متصل بـ Apple' : 'متصل بالإيميل';
}

/// «دخلت بحسابك»: تأكيد بعد الدخول، مع وش ينحفظ.
class SignedInPage extends ConsumerWidget {
  const SignedInPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final s = ref.watch(cloudProvider);
    final who = s.email ?? 'حساب Apple';
    Widget line(IconData i, String t) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(i, size: 20, color: c.accent),
          const SizedBox(width: 10),
          Expanded(child: Text(t, style: T.body)),
        ],
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Center(
                child: Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.check_rounded, size: 52, color: c.accent),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'دخلت بحسابك',
                textAlign: TextAlign.center,
                style: T.onboardTitle,
              ),
              const SizedBox(height: 6),
              Text(
                who,
                textAlign: TextAlign.center,
                style: T.body.copyWith(color: c.muted),
              ),
              const SizedBox(height: 28),
              MCard(
                child: Column(
                  children: [
                    line(
                      Icons.cloud_done_outlined,
                      s.phase == CloudPhase.syncing
                          ? 'نرفع نسخة من بياناتك الحين…'
                          : 'بياناتك محفوظة في السحابة',
                    ),
                    line(
                      Icons.phone_iphone,
                      'لو غيّرت جوالك، ادخل بنفس الحساب وترجع لك',
                    ),
                    line(
                      Icons.lock_outline,
                      'الحساس يتشفّر من جوالك قبل ما يرتفع',
                    ),
                  ],
                ),
              ),
              const Spacer(),
              PrimaryButton(
                label: 'تمام',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
