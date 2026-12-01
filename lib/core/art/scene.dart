import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_drawing/path_drawing.dart';

/// رسومات «مُتَّسَع»: مشاهد مبنية من مربعات متدرجة، محوّلة من ملف التصميم
/// (assets/art/scenes.json) وترسم بألوان الهوية مع حركة خفيفة.
///
/// الحركة تقف إذا «تقليل الحركة» شغّال (MediaQuery.disableAnimations)،
/// وهذا يشمل وضع توفير البطارية.

/// ألوان المشاهد حسب الوضع.
abstract final class SceneVars {
  static const light = <String, Color>{
    'bgS': Color(0xFFFAEDE1),
    's1': Color(0xFFD690A3),
    's2': Color(0xFFE4A6B4),
    's3': Color(0xFFC98097),
    'm1': Color(0xFF7A3A5D),
    'm2': Color(0xFFD690A3),
    'gapc': Color(0xFFFAEDE1),
    'ol': Color(0xFF5A2846),
    'pp': Color(0xFFFBF1E8),
    'sq': Color(0xFFEC7A5F),
    'moon': Color(0xFFEC7A5F),
    'cat': Color(0xFFEB978F),
    'water': Color(0xFF9BBBDD),
    'rug': Color(0xFF8E4467),
    'sofa': Color(0xFF9A4D6E),
    'shoe': Color(0xFFD9707A),
    'leaf': Color(0xFF7FA36B),
    'date': Color(0xFF8C3B2E),
    'cres': Color(0xFFB0577F),
    'mk': Color(0xFF4F233E),
  };
  static const dark = <String, Color>{
    'bgS': Color(0xFF141114),
    's1': Color(0xFF5E2D4B),
    's2': Color(0xFF74395D),
    's3': Color(0xFF4F2342),
    'm1': Color(0xFF3B1931),
    'm2': Color(0xFF74395D),
    'gapc': Color(0xFFF3E3D6),
    'ol': Color(0xFF1F0C19),
    'pp': Color(0xFFF3E3D6),
    'sq': Color(0xFFF2805F),
    'moon': Color(0xFFF3D9C6),
    'cat': Color(0xFFE0908A),
    'water': Color(0xFF7FA8D4),
    'rug': Color(0xFF9A4A70),
    'sofa': Color(0xFF8C3F62),
    'shoe': Color(0xFFC9636F),
    'leaf': Color(0xFF7FA36B),
    'date': Color(0xFFA4493A),
    'cres': Color(0xFFF3E3D6),
    'mk': Color(0xFFF6E9DE),
  };

  /// ألوان الكتل الثلاث القديمة (الشريط في «يومي»).
  static const bandLight = <String, Color>{
    'm1': Color(0xFF66354F),
    'm2': Color(0xFFD59CA5),
    'sq': Color(0xFFE8735C),
    'cat': Color(0xFFE7949A),
  };
  static const bandDark = <String, Color>{
    'm1': Color(0xFF4E2140),
    'm2': Color(0xFFCC8699),
    'sq': Color(0xFFEC7059),
    'cat': Color(0xFFE7949A),
  };
}

/// المكتبة: تُحمّل مرة وحدة.
class SceneLib {
  SceneLib._(this._scenes);
  final Map<String, SceneData> _scenes;

  static SceneLib? _inst;
  static Future<SceneLib>? _loading;

  static SceneLib? get maybe => _inst;

  static Future<SceneLib> load() => _loading ??= () async {
    final raw = await rootBundle.loadString('assets/art/scenes.json');
    return _inst = SceneLib.parse(raw);
  }();

  /// للاختبارات.
  factory SceneLib.parse(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    return SceneLib._({
      for (final e in j.entries)
        e.key: SceneData.fromJson(e.value as Map<String, dynamic>),
    });
  }

  bool has(String name) => _scenes.containsKey(name);
  Iterable<String> get names => _scenes.keys;
  SceneData? operator [](String name) => _scenes[name];
}

/// ألوان الكتل المتدرجة (الدرج) اللي تنشال في «الشكل وحده».
const _blockVars = {'s1', 's2', 's3', 'm1', 'm2'};

class SceneData {
  SceneData(this.vb, this._children);
  final Rect vb;
  final List<_Node> _children;
  List<Object> get children => _children;

  SceneData? _object;

  /// الشكل وحده: بدون كتل الدرج اللي وراه، ومقصوص على حدوده
  /// (بنفس نسبة المشهد الأصلي). المربعات الخفيفة تنرسم في الركن بعدين.
  SceneData get objectOnly => _object ??= () {
    final blocks = _children.where((n) => n.isBlock).toList();
    var kept = _children.where((n) => !n.isBlock && !n.isDecor).toList();
    if (blocks.isEmpty || kept.isEmpty) return this;
    // الأشياء اللي كانت واقفة على درجات مختلفة تنزل على أرض وحدة.
    final tops = [for (final b in blocks) b.bounds(Matrix4.identity())!];
    final resting = <_Node, double>{};
    final nbs = {for (final n in kept) n: n.bounds(Matrix4.identity())};
    bool onTop(Rect nb, Rect t) =>
        (nb.bottom - t.top).abs() <= 4 &&
        nb.right > t.left &&
        nb.left < t.right;
    for (final n in kept) {
      final nb = nbs[n];
      if (nb == null || n.anims.isNotEmpty) continue;
      if (tops.any((t) => onTop(nb, t))) resting[n] = nb.bottom;
    }
    if (resting.length > 1) {
      final floor = resting.values.reduce(math.max);
      final shift = {for (final e in resting.entries) e.key: floor - e.value};
      // اللي فوق شي نزل، ينزل معه.
      for (var changed = true; changed;) {
        changed = false;
        for (final n in kept) {
          final nb = nbs[n];
          if (nb == null || shift.containsKey(n) || n.anims.isNotEmpty) {
            continue;
          }
          for (final e in shift.entries) {
            final ob = nbs[e.key]!;
            if (onTop(nb, ob) ||
                (ob.contains(nb.center) && nb.height < ob.height)) {
              shift[n] = e.value;
              changed = true;
              break;
            }
          }
        }
      }
      kept = [
        for (final n in kept)
          if (shift[n] case final d? when d > .5)
            _Node({
              't': 'g',
              'transform': 'translate(0 $d)',
              'c': [n.j],
            })
          else
            n,
      ];
    }
    Rect? b;
    for (final n in kept) {
      final nb = n.bounds(Matrix4.identity());
      if (nb == null) continue;
      b = b == null ? nb : b.expandToInclude(nb);
    }
    if (b == null) return this;
    b = b.intersect(vb.inflate(20));
    // هامش حول الشكل، ثم نوسّع للنسبة الأصلية.
    final pad = math.max(b.width, b.height) * .16 + 6;
    var r = b.inflate(pad);
    final ar = vb.width / vb.height;
    if (r.width / r.height < ar) {
      r = Rect.fromCenter(
        center: r.center,
        width: r.height * ar,
        height: r.height,
      );
    } else {
      r = Rect.fromCenter(
        center: r.center,
        width: r.width,
        height: r.width / ar,
      );
    }
    return SceneData(r, kept).._object = null;
  }();
  factory SceneData.fromJson(Map<String, dynamic> j) {
    final vb = (j['vb'] as List).map((e) => (e as num).toDouble()).toList();
    return SceneData(Rect.fromLTWH(vb[0], vb[1], vb[2], vb[3]), [
      for (final c in j['c'] as List) _Node(c as Map<String, dynamic>),
    ]);
  }
}

class _Anim {
  _Anim(Map<String, dynamic> j)
    : transform = j['k'] == 'animateTransform',
      attr = j['at'] as String,
      type = j['type'] as String?,
      dur = (j['dur'] as num).toDouble(),
      begin = (j['begin'] as num).toDouble(),
      values = [
        for (final v in j['values'] as List)
          (v as String)
              .trim()
              .split(RegExp(r'[\s,]+'))
              .where((s) => s.isNotEmpty)
              .map(double.parse)
              .toList(),
      ],
      keyTimes = (j['kt'] as List?)?.map((e) => (e as num).toDouble()).toList();
  final bool transform;
  final String attr;
  final String? type;
  final double dur, begin;
  final List<List<double>> values;
  final List<double>? keyTimes;

  /// القيمة عند الثانية t (null قبل البداية).
  List<double>? at(double t) {
    if (t < begin) return null;
    if (values.length == 1) return values.first;
    final p = ((t - begin) % dur) / dur;
    final kt =
        keyTimes ??
        [for (var i = 0; i < values.length; i++) i / (values.length - 1)];
    var i = 0;
    while (i < kt.length - 2 && p > kt[i + 1]) {
      i++;
    }
    final span = (kt[i + 1] - kt[i]);
    final f = span <= 0 ? 0.0 : ((p - kt[i]) / span).clamp(0.0, 1.0);
    final a = values[i], b = values[i + 1];
    return [
      for (var k = 0; k < a.length; k++)
        a[k] + ((k < b.length ? b[k] : a[k]) - a[k]) * f,
    ];
  }
}

final _tfRe = RegExp(r'(\w+)\(([^)]*)\)');

List<double> _nums(String s) => s
    .trim()
    .split(RegExp(r'[\s,]+'))
    .where((e) => e.isNotEmpty)
    .map(double.parse)
    .toList();

void _applyTf(Canvas c, String kind, List<double> v) {
  switch (kind) {
    case 'translate':
      c.translate(v[0], v.length > 1 ? v[1] : 0);
    case 'scale':
      c.scale(v[0], v.length > 1 ? v[1] : v[0]);
    case 'rotate':
      final cx = v.length > 2 ? v[1] : 0.0;
      final cy = v.length > 2 ? v[2] : 0.0;
      c.translate(cx, cy);
      c.rotate(v[0] * math.pi / 180);
      c.translate(-cx, -cy);
  }
}

class _Node {
  _Node(this.j)
    : t = j['t'] as String,
      children = [
        for (final c in (j['c'] as List?) ?? const [])
          _Node(c as Map<String, dynamic>),
      ],
      anims = [
        for (final a in (j['an'] as List?) ?? const [])
          _Anim(a as Map<String, dynamic>),
      ],
      tf = [
        for (final m in _tfRe.allMatches((j['transform'] as String?) ?? ''))
          (m.group(1)!, _nums(m.group(2)!)),
      ];
  final Map<String, dynamic> j;
  final String t;
  final List<_Node> children;
  final List<_Anim> anims;
  final List<(String, List<double>)> tf;
  Path? _path;
  Path get path => _path ??= parseSvgPathData(j['d'] as String);

  double? n(String k) => (j[k] as num?)?.toDouble();

  /// كتلة درج: مستطيل أو مسار كبير بلون الكتل وبدون حد.
  bool get isBlock {
    if (t != 'rect' && t != 'path') return false;
    final f = j['fill'];
    if (f is! Map || !_blockVars.contains(f['v'])) return false;
    if (j['stroke'] != null && j['stroke'] != 'none') return false;
    if (anims.isNotEmpty) return false;
    final b = t == 'rect'
        ? Rect.fromLTWH(
            n('x') ?? 0,
            n('y') ?? 0,
            n('width') ?? 0,
            n('height') ?? 0,
          )
        : path.getBounds();
    return b.width >= 40 && b.height >= 20 && b.width * b.height >= 1400;
  }

  /// زينة الدرج: مربع مفرد بلون الكتل أو «الحين»، أو خط أرض رفيع.
  bool get isDecor {
    if (t != 'rect') return false;
    final f = j['fill'];
    if (f is! Map) return false;
    final v = f['v'];
    if (!_blockVars.contains(v) && v != 'sq') return false;
    if (j['stroke'] != null && j['stroke'] != 'none') return false;
    if (anims.isNotEmpty || tf.isNotEmpty) return false;
    final w = n('width') ?? 0, h = n('height') ?? 0;
    if (w >= 12 && (w - h).abs() < 1) return true;
    return w >= 30 && h <= 4;
  }

  /// حدود العنصر تقريبًا (مع التحويلات، بدون الحركة).
  Rect? bounds(Matrix4 m) {
    final mm = m.clone();
    for (final (k, v) in tf) {
      switch (k) {
        case 'translate':
          mm.translateByDouble(v[0], v.length > 1 ? v[1] : 0, 0, 1);
        case 'scale':
          mm.scaleByDouble(v[0], v.length > 1 ? v[1] : v[0], 1, 1);
        case 'rotate':
          final cx = v.length > 2 ? v[1] : 0.0;
          final cy = v.length > 2 ? v[2] : 0.0;
          mm
            ..translateByDouble(cx, cy, 0, 1)
            ..rotateZ(v[0] * math.pi / 180)
            ..translateByDouble(-cx, -cy, 0, 1);
      }
    }
    Path? p;
    switch (t) {
      case 'g':
        Rect? b;
        for (final c in children) {
          final cb = c.bounds(mm);
          if (cb == null) continue;
          b = b == null ? cb : b.expandToInclude(cb);
        }
        return b;
      case 'rect':
        p = Path()
          ..addRect(
            Rect.fromLTWH(
              n('x') ?? 0,
              n('y') ?? 0,
              n('width') ?? 0,
              n('height') ?? 0,
            ),
          );
      case 'circle':
        p = Path()
          ..addOval(
            Rect.fromCircle(
              center: Offset(n('cx') ?? 0, n('cy') ?? 0),
              radius: n('r') ?? 0,
            ),
          );
      case 'ellipse':
        p = Path()
          ..addOval(
            Rect.fromCenter(
              center: Offset(n('cx') ?? 0, n('cy') ?? 0),
              width: (n('rx') ?? 0) * 2,
              height: (n('ry') ?? 0) * 2,
            ),
          );
      case 'path':
        p = path;
      case 'text':
        final fs = double.tryParse('${j['font-size']}') ?? 16;
        p = Path()
          ..addRect(
            Rect.fromLTWH(
              (n('x') ?? 0) - fs * .6,
              (n('y') ?? 0) - fs,
              fs * 1.2,
              fs,
            ),
          );
      default:
        return null;
    }
    return p.transform(mm.storage).getBounds();
  }
}

/// الخصائص الموروثة من المجموعة الأب.
class _Style {
  const _Style({
    this.fill = const _Paint.color(Color(0xFF000000)),
    this.stroke,
    this.strokeWidth = 1,
    this.cap = StrokeCap.butt,
    this.join = StrokeJoin.miter,
    this.dash,
    this.opacity = 1,
    this.fillOpacity = 1,
    this.fontSize = 16,
    this.fontWeight = FontWeight.w400,
    this.anchor = 'start',
  });
  final _Paint? fill;
  final _Paint? stroke;
  final double strokeWidth;
  final StrokeCap cap;
  final StrokeJoin join;
  final List<double>? dash;
  final double opacity;
  final double fillOpacity;
  final double fontSize;
  final FontWeight fontWeight;
  final String anchor;
}

class _Paint {
  const _Paint.color(this.color) : glow = false;
  const _Paint.glow() : color = const Color(0xFFFF9A6B), glow = true;
  final Color color;
  final bool glow;
}

class ScenePainter extends CustomPainter {
  ScenePainter({
    required this.scene,
    required this.vars,
    required this.time,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
    this.glow = 0,
    this.corner,
  }) : super(repaint: time);

  /// لون المربعات الخفيفة في الركن السفلي (null = بدون).
  final Color? corner;

  final SceneData scene;
  final Map<String, Color> vars;
  final ValueListenable<double> time;
  final BoxFit fit;
  final Alignment alignment;
  final double glow;

  _Paint? _paintOf(Object? v, _Paint? inherited) {
    if (v == null) return inherited;
    if (v == 'none') return null;
    if (v is String) {
      if (v == '#fff') return const _Paint.color(Color(0xFFFFFFFF));
      final h = v.replaceFirst('#', '');
      return _Paint.color(Color(int.parse('FF$h', radix: 16)));
    }
    final m = v as Map<String, dynamic>;
    if (m['g'] != null) return const _Paint.glow();
    final c = vars[m['v']] ?? vars[m['fb']] ?? const Color(0xFF000000);
    return _Paint.color(c);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final vb = scene.vb;
    final fs = applyBoxFit(fit, vb.size, size);
    final dst = alignment.inscribe(fs.destination, Offset.zero & size);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(dst.left, dst.top);
    canvas.scale(dst.width / fs.source.width, dst.height / fs.source.height);
    // المصدر بعد القص (slice) يتمركز حسب المحاذاة.
    final src = alignment.inscribe(fs.source, vb);
    canvas.translate(-src.left, -src.top);
    final t = time.value;
    for (final n in scene._children) {
      _draw(canvas, n, const _Style(), t);
    }
    canvas.restore();
    final cc = corner;
    if (cc != null && size.shortestSide >= 80) _corner(canvas, size, cc);
  }

  /// درج صغير من مربعات في الركن السفلي الأيسر (المكان الفاضي في العربي).
  void _corner(Canvas canvas, Size size, Color col) {
    final u = (math.min(size.width, size.height) * .075).clamp(4.0, 14.0);
    final paint = Paint()..color = col;
    // عمودين: ثلاث مربعات ثم مربعين ثم واحد، من الطرف للداخل.
    final cols = [3, 2, 1];
    for (var i = 0; i < cols.length; i++) {
      for (var k = 0; k < cols[i]; k++) {
        canvas.drawRect(
          Rect.fromLTWH(i * u, size.height - (k + 1) * u, u, u),
          paint..color = col.withValues(alpha: col.a * (1 - i * .22)),
        );
      }
    }
  }

  void _draw(Canvas canvas, _Node n, _Style inh, double t) {
    final over = <String, List<double>>{};
    List<double>? tfAnim;
    String? tfType;
    for (final a in n.anims) {
      final v = a.at(t);
      if (v == null) continue;
      if (a.transform) {
        tfAnim = v;
        tfType = a.type;
      } else {
        over[a.attr] = v;
      }
    }
    double num(String k) => over[k]?.first ?? n.n(k) ?? 0;

    var opacity = inh.opacity * (over['opacity']?.first ?? n.n('opacity') ?? 1);
    if (n.j['opv'] == 'glow') opacity *= glow;
    if (opacity <= 0.001) return;

    final dashRaw = n.j['stroke-dasharray'] as String?;
    final st = _Style(
      fill: _paintOf(n.j['fill'], inh.fill),
      stroke: _paintOf(n.j['stroke'], inh.stroke),
      strokeWidth: n.n('stroke-width') ?? inh.strokeWidth,
      cap: switch (n.j['stroke-linecap']) {
        'round' => StrokeCap.round,
        'square' => StrokeCap.square,
        null => inh.cap,
        _ => StrokeCap.butt,
      },
      join: switch (n.j['stroke-linejoin']) {
        'round' => StrokeJoin.round,
        'bevel' => StrokeJoin.bevel,
        null => inh.join,
        _ => StrokeJoin.miter,
      },
      dash:
          over['stroke-dasharray'] ??
          (dashRaw == null ? inh.dash : _nums(dashRaw)),
      opacity: opacity,
      fillOpacity: n.n('fill-opacity') ?? inh.fillOpacity,
      fontSize: double.tryParse('${n.j['font-size']}') ?? inh.fontSize,
      fontWeight: n.j['font-weight'] == null ? inh.fontWeight : FontWeight.w600,
      anchor: (n.j['text-anchor'] as String?) ?? inh.anchor,
    );

    canvas.save();
    if (tfAnim != null) {
      _applyTf(canvas, tfType!, tfAnim);
    } else {
      for (final (k, v) in n.tf) {
        _applyTf(canvas, k, v);
      }
    }

    switch (n.t) {
      case 'g':
        for (final c in n.children) {
          _draw(canvas, c, st, t);
        }
      case 'rect':
        final r = Rect.fromLTWH(
          num('x'),
          num('y'),
          num('width'),
          num('height'),
        );
        final rx = n.n('rx') ?? 0;
        final p = Path();
        if (rx > 0) {
          p.addRRect(RRect.fromRectAndRadius(r, Radius.circular(rx)));
        } else {
          p.addRect(r);
        }
        _shape(canvas, p, st, r, over);
      case 'circle':
        final r = Rect.fromCircle(
          center: Offset(num('cx'), num('cy')),
          radius: num('r'),
        );
        _shape(canvas, Path()..addOval(r), st, r, over);
      case 'ellipse':
        final r = Rect.fromCenter(
          center: Offset(num('cx'), num('cy')),
          width: num('rx') * 2,
          height: num('ry') * 2,
        );
        _shape(canvas, Path()..addOval(r), st, r, over);
      case 'path':
        _shape(canvas, n.path, st, null, over);
      case 'text':
        final f = st.fill;
        if (f != null) {
          final tp = TextPainter(
            text: TextSpan(
              text: n.j['text'] as String,
              style: TextStyle(
                fontFamily: 'ReadexPro',
                fontSize: st.fontSize,
                fontWeight: st.fontWeight,
                color: f.color.withValues(alpha: f.color.a * st.opacity),
              ),
            ),
            textDirection: TextDirection.rtl,
          )..layout();
          final base = tp.computeDistanceToActualBaseline(
            TextBaseline.alphabetic,
          );
          var x = num('x');
          if (st.anchor == 'middle') x -= tp.width / 2;
          if (st.anchor == 'end') x -= tp.width;
          tp.paint(canvas, Offset(x, num('y') - base));
        }
    }
    canvas.restore();
  }

  void _shape(
    Canvas canvas,
    Path p,
    _Style st,
    Rect? bounds,
    Map<String, List<double>> over,
  ) {
    final f = st.fill;
    if (f != null) {
      final paint = Paint()..isAntiAlias = true;
      final a = st.opacity * st.fillOpacity;
      if (f.glow) {
        final b = bounds ?? p.getBounds();
        paint.shader = RadialGradient(
          colors: [
            f.color.withValues(alpha: .6 * a),
            f.color.withValues(alpha: 0),
          ],
        ).createShader(b);
      } else {
        paint.color = f.color.withValues(alpha: f.color.a * a);
      }
      canvas.drawPath(p, paint);
    }
    final s = st.stroke;
    if (s != null && st.strokeWidth > 0) {
      var path = p;
      final dash = st.dash;
      if (dash != null && dash.isNotEmpty) {
        path = dashPath(
          p,
          dashArray: CircularIntervalList(dash),
          dashOffset: DashOffset.absolute(
            over['stroke-dashoffset']?.first ?? 0,
          ),
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..isAntiAlias = true
          ..strokeWidth = st.strokeWidth
          ..strokeCap = st.cap
          ..strokeJoin = st.join
          ..color = s.color.withValues(alpha: s.color.a * st.opacity),
      );
    }
  }

  @override
  bool shouldRepaint(ScenePainter old) =>
      old.scene != scene ||
      old.vars != vars ||
      old.fit != fit ||
      old.glow != glow ||
      old.corner != corner ||
      old.alignment != alignment;
}

/// مشهد بالاسم (مثل sc-fajr أو x-nogoals أو mass).
class SceneArt extends StatefulWidget {
  const SceneArt(
    this.name, {
    super.key,
    this.vars = const {},
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
    this.dark,
    this.background = false,
    this.width,
    this.height,
    this.semanticLabel,
    this.full = false,
  });
  final String name;

  /// المشهد كامل بالدرج اللي وراه. الافتراضي للرسومات (x- و sc-):
  /// الشكل وحده، ومربعات خفيفة في الركن.
  final bool full;

  /// تغيير ألوان معينة فوق ألوان الوضع.
  final Map<String, Color> vars;
  final BoxFit fit;
  final Alignment alignment;

  /// null = حسب الثيم.
  final bool? dark;

  /// يرسم خلفية المشهد (bgS) تحته.
  final bool background;
  final double? width, height;
  final String? semanticLabel;

  @override
  State<SceneArt> createState() => _SceneArtState();
}

class _SceneArtState extends State<SceneArt>
    with SingleTickerProviderStateMixin {
  final _time = ValueNotifier<double>(.8);
  Ticker? _ticker;
  SceneLib? _lib = SceneLib.maybe;

  @override
  void initState() {
    super.initState();
    if (_lib == null) {
      SceneLib.load().then((l) {
        if (mounted) setState(() => _lib = l);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _ticker?.dispose();
      _ticker = null;
      _time.value = .8;
    } else {
      _ticker ??= createTicker((e) => _time.value = .8 + e.inMicroseconds / 1e6)
        ..start();
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final raw = _lib?[widget.name];
    final object =
        !widget.full &&
        (widget.name.startsWith('x-') || widget.name.startsWith('sc-'));
    final scene = object ? raw?.objectOnly : raw;
    final themeDark =
        widget.dark ?? Theme.of(context).brightness == Brightness.dark;
    final base = (themeDark ? SceneVars.dark : SceneVars.light);
    final vars = {...base, ...widget.vars};
    Widget child = scene == null
        ? const SizedBox.expand()
        : CustomPaint(
            size: Size.infinite,
            painter: ScenePainter(
              scene: scene,
              vars: vars,
              time: _time,
              // الشكل وحده دايمًا كامل في مكانه (بدون قص).
              fit: object ? BoxFit.contain : widget.fit,
              alignment: object ? Alignment.center : widget.alignment,
              glow: themeDark ? 1 : 0,
              corner: object && widget.background
                  ? vars['s2']!.withValues(alpha: themeDark ? .35 : .45)
                  : null,
            ),
          );
    if (widget.background) {
      child = ColoredBox(color: vars['bgS']!, child: child);
    }
    child = RepaintBoundary(child: child);
    if (widget.width != null || widget.height != null) {
      child = SizedBox(
        width: widget.width,
        height: widget.height,
        child: child,
      );
    }
    return Semantics(
      label: widget.semanticLabel,
      excludeSemantics: true,
      image: widget.semanticLabel != null,
      child: child,
    );
  }
}
