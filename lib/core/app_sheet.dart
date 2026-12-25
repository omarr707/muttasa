import 'package:flutter/material.dart';

import 'theme.dart';

/// كل النوافذ السفلية في التطبيق تمر من هنا: نفس `showModalBottomSheet`، بس
/// فوقها شريط السحب وعلامة ✕ للإغلاق، عشان ما يعلق أحد في نافذة طويلة
/// تغطي الشاشة وما يقدر يطلع منها إلا لو اختار شي (umar 2026-12-25).
Future<V?> showAppSheet<V>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool useRootNavigator = false,
  bool isScrollControlled = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool? showDragHandle,
  Color? backgroundColor,
  ShapeBorder? shape,
  BoxConstraints? constraints,
}) {
  return showModalBottomSheet<V>(
    context: context,
    useRootNavigator: useRootNavigator,
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    backgroundColor: backgroundColor,
    shape: shape,
    constraints: constraints,
    showDragHandle: false,
    // النافذة الطويلة ما تطلع فوق شريط الجوال (كان ✕ تحت الساعة).
    useSafeArea: true,
    builder: (ctx) =>
        SheetFrame(handle: showDragHandle ?? true, child: builder(ctx)),
  );
}

/// شريط أعلى النافذة: مقبض السحب بالنص و✕ في الطرف.
class SheetFrame extends StatelessWidget {
  const SheetFrame({super.key, required this.child, this.handle = true});
  final Widget child;
  final bool handle;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (handle)
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              PositionedDirectional(
                end: 6,
                top: 2,
                child: IconButton(
                  tooltip: 'سكّر',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.close_rounded, color: c.muted, size: 22),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ],
          ),
        ),
        Flexible(child: child),
      ],
    );
  }
}
