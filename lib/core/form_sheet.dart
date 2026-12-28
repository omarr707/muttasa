import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';
import 'widgets.dart';

// ---------------------------------------------------------------------------
// صفحات وأوراق الإدخال: المحتوى يتمرر، وزر الحفظ ثابت تحت فوق الكيبورد.
// إذا فيه معلومة ناقصة، الزر يصير «التالي» ويوديك عندها (ويفتح الكيبورد
// لو هي حقل نص)، لين تكتمل فيصير «أضف» أو «احفظ».
// ---------------------------------------------------------------------------

/// معلومة ناقصة: مكانها في الصفحة، واسمها، وحقلها لو نص.
class Need {
  const Need(this.key, this.label, {this.focus, this.action});
  final GlobalKey key;
  final String label;
  final FocusNode? focus;

  /// اسم الخطوة على الزر: «اكتب العنوان»، «اختر الشخص».
  final String? action;
  String get step => action ?? (focus != null ? 'اكتب $label' : 'اختر $label');
}

/// يودّيك للناقص.
void goToNeed(Need n) {
  HapticFeedback.selectionClick();
  final ctx = n.key.currentContext;
  if (ctx != null) {
    Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      alignment: .15,
    );
  }
  n.focus?.requestFocus();
}

/// الحفظ: دالة عادية أو async. لو async، الزر ينتظرها ويمنع الضغط المكرر.
typedef SaveAction = FutureOr<void> Function();

/// شريط الحفظ الثابت. وقت الإرسال يلف حوله لون (مثل AirDrop) والضغط
/// الثاني ما يسوي شي، فما يتكرر العنصر.
class SaveBar extends StatefulWidget {
  const SaveBar({
    super.key,
    required this.label,
    required this.onSave,
    this.needs = const [],
    this.icon,
    this.busyLabel,
    this.note,
  });
  final String label;
  final SaveAction? onSave;
  final List<Need> needs;
  final IconData? icon;

  /// سطر فوق الزر: ليش ما انحفظ (مثل خطأ من السيرفر أو حد الخطة).
  final String? note;

  /// وش يكتب وقت الإرسال (افتراضيًا «لحظة…»).
  final String? busyLabel;

  @override
  State<SaveBar> createState() => _SaveBarState();
}

class _SaveBarState extends State<SaveBar> {
  var _busy = false;

  Future<void> _tap() async {
    final f = widget.onSave;
    if (f == null || _busy) return;
    final r = f();
    if (r is! Future) return;
    setState(() => _busy = true);
    try {
      await r;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final needs = widget.needs;
    final need = needs.firstOrNull;
    final button = SizedBox(
      height: 50,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          foregroundColor: c.onAccent,
          disabledBackgroundColor: c.line,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(R.md),
          ),
          textStyle: T.section.copyWith(fontSize: 15),
        ),
        onPressed: need != null
            ? () => goToNeed(need)
            : widget.onSave == null
            ? null
            : _busy
            ? () {}
            : _tap,
        // «التالي»: سهم الدخول لليسار (يتقلب تلقائيًا في العربي).
        icon: _busy
            ? SizedBox.square(
                dimension: 17,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: c.onAccent,
                ),
              )
            : Icon(
                need != null
                    ? Icons.arrow_forward
                    : (widget.icon ?? Icons.check),
                size: 19,
              ),
        label: Text(
          need != null
              ? need.step
              : _busy
              ? (widget.busyLabel ?? 'لحظة…')
              : widget.label,
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.note != null && !_busy)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, size: 16, color: c.amber),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        widget.note!,
                        style: T.micro.copyWith(color: c.amber),
                      ),
                    ),
                  ],
                ),
              ),
            if (need != null && needs.length > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'باقي: ${needs.map((n) => n.label).join('، ')}',
                  textAlign: TextAlign.center,
                  style: T.micro.copyWith(
                    color: c.muted,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
            SendingRing(active: _busy, radius: R.md, child: button),
          ],
        ),
      ),
    );
  }
}

/// حلقة لون تلف حول الشي وقت الإرسال (فكرة AirDrop في الماك).
class SendingRing extends StatefulWidget {
  const SendingRing({
    super.key,
    required this.active,
    required this.child,
    this.radius = 14,
    this.width = 3,
  });
  final bool active;
  final Widget child;
  final double radius;
  final double width;

  @override
  State<SendingRing> createState() => _SendingRingState();
}

class _SendingRingState extends State<SendingRing>
    with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _spin.repeat();
  }

  @override
  void didUpdateWidget(SendingRing old) {
    super.didUpdateWidget(old);
    if (widget.active && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!widget.active && _spin.isAnimating) {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return widget.child;
    final c = context.c;
    return AnimatedBuilder(
      animation: _spin,
      child: widget.child,
      builder: (context, child) => CustomPaint(
        foregroundPainter: _RingPainter(
          turn: _spin.value,
          radius: widget.radius,
          width: widget.width,
          colors: [c.accent.withValues(alpha: 0), c.accent, c.now, c.accent],
        ),
        child: child,
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.turn,
    required this.radius,
    required this.width,
    required this.colors,
  });
  final double turn;
  final double radius;
  final double width;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(-width / 2 - 1);
    final rr = RRect.fromRectAndRadius(r, Radius.circular(radius + width));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..shader = SweepGradient(
        colors: colors,
        transform: GradientRotation(turn * 2 * math.pi),
      ).createShader(r);
    canvas.drawRRect(rr, paint);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.turn != turn;
}

/// ورقة إدخال من تحت: عنوان، محتوى يتمرر، وزر ثابت فوق الكيبورد.
class FormSheet extends StatelessWidget {
  const FormSheet({
    super.key,
    required this.title,
    required this.children,
    required this.saveLabel,
    required this.onSave,
    this.subtitle,
    this.needs = const [],
    this.saveIcon,
    this.trailing,
  });
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final String saveLabel;
  final SaveAction? onSave;
  final List<Need> needs;
  final IconData? saveIcon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: (mq.size.height - mq.viewInsets.bottom - mq.padding.top)
              .clamp(200.0, double.infinity),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SheetHeader(
                        title,
                        subtitle: subtitle,
                        trailing: trailing,
                      ),
                      ...children,
                    ],
                  ),
                ),
              ),
              SaveBar(
                label: saveLabel,
                onSave: onSave,
                needs: needs,
                icon: saveIcon,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// صفحة إدخال كاملة بنفس الفكرة.
class FormPage extends StatelessWidget {
  const FormPage({
    super.key,
    required this.title,
    required this.children,
    required this.saveLabel,
    required this.onSave,
    this.needs = const [],
    this.actions,
    this.note,
  });
  final String title;
  final List<Widget> children;
  final String saveLabel;
  final SaveAction? onSave;
  final List<Need> needs;
  final List<Widget>? actions;
  final String? note;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title), actions: actions),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              children: children,
            ),
          ),
          SaveBar(
            label: saveLabel,
            onSave: onSave,
            needs: needs,
            note: note,
          ),
        ],
      ),
    ),
  );
}

/// «خيارات أكثر»: مطوية افتراضيًا عشان الصفحة تبقى قصيرة.
class MoreOptions extends StatefulWidget {
  const MoreOptions({
    super.key,
    required this.children,
    this.label = 'خيارات أكثر',
    this.summary,
    this.initiallyOpen = false,
  });
  final List<Widget> children;
  final String label;
  final String? summary;
  final bool initiallyOpen;
  @override
  State<MoreOptions> createState() => _MoreOptionsState();
}

class _MoreOptionsState extends State<MoreOptions> {
  late bool _open = widget.initiallyOpen;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        InkWell(
          borderRadius: BorderRadius.circular(R.sm),
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Icon(Icons.tune, size: 18, color: c.ink2),
                const SizedBox(width: 8),
                Text(widget.label, style: T.label.copyWith(color: c.ink)),
                if (!_open && widget.summary != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.summary!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.micro.copyWith(
                        color: c.muted,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ] else
                  const Spacer(),
                Icon(
                  _open ? Icons.expand_less : Icons.expand_more,
                  color: c.muted,
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: _open
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: widget.children,
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}
