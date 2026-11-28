import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flash_dox/features/photo/domain/brush_stroke.dart';
import 'package:flash_dox/features/photo/presentation/photo_choice.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';

/// Round 11f, P0-31: what the refine brush has painted, owned by the
/// background step, so Back from the brush keeps it.
class BrushSession {
  BrushSession({this.base});

  /// A layer saved earlier (a photo opened again), under the strokes;
  /// null after Reset.
  String? base;

  /// This visit's strokes, oldest first (Undo takes the last one).
  final strokes = <BrushStroke>[];

  /// [base] plus [strokes] as one layer, or null when nothing is painted.
  String? layer;

  bool get isEmpty => base == null && strokes.isEmpty;

  /// Draws [base] and [strokes] into a new [layer] for a photo of
  /// [imageSize] pixels (its shape, at most 1600 px), or clears it when
  /// nothing is painted. Returns it.
  Future<String?> render(Size imageSize) async {
    if (isEmpty) return layer = null;
    final k = math.min(1.0, 1600 / math.max(imageSize.width, imageSize.height));
    final out = getIt<FileStore>().newCapturePath('brush_${newId()}').replaceAll('.jpg', '.png');
    return layer = await getIt<ImageProcessor>().brushLayer(
      base,
      List.of(strokes),
      width: math.max(1, (imageSize.width * k).round()),
      height: math.max(1, (imageSize.height * k).round()),
      outputPath: out,
    );
  }
}

class PhotoRefineArgs {
  const PhotoRefineArgs({
    required this.photoPath,
    required this.maskPath,
    required this.imageSize,
    required this.background,
    required this.enhance,
    required this.session,
  });

  final String photoPath;
  final String maskPath;

  /// The upright photo's size in pixels.
  final Size imageSize;
  final PhotoBackground background;
  final PhotoEnhance enhance;
  final BrushSession session;
}

/// Round 11f, P0-31: the passport photo's refine brush. Keep paints the
/// person back, Remove paints the background; a soft round brush, a size
/// slider, Undo and Reset. One finger paints, two pinch and pan. While a
/// finger is down the person shows as a light tint over the photo; else
/// the photo with its new background. Back (or Done) returns to the
/// background step with the strokes kept.
class PhotoRefinePage extends StatefulWidget {
  const PhotoRefinePage({required this.args, super.key});

  final PhotoRefineArgs args;

  @override
  State<PhotoRefinePage> createState() => _PhotoRefinePageState();
}

class _PhotoRefinePageState extends State<PhotoRefinePage> {
  /// The tint's colour (a light blue, clear on skin and on walls).
  static const _tintArgb = 0xFF2F80ED;

  /// The brush's radius on screen, in logical pixels.
  static const _minSize = 8.0;
  static const _maxSize = 56.0;

  BrushSession get _session => widget.args.session;

  bool _keep = false;
  double _size = 22;

  /// The photo with its new background, and the person's tint, for the
  /// strokes so far (null until the first render).
  String? _preview;
  String? _tint;
  bool _rendering = false;
  int _gen = 0;

  /// Strokes painted since the last render, drawn on top until it lands.
  final _pending = <BrushStroke>[];

  /// The stroke under the finger.
  List<double>? _live;
  bool get _painting => _live != null;

  // Zoom: content = stage · _scale + _offset.
  double _scale = 1;
  Offset _offset = Offset.zero;
  double? _zoomStartScale;
  Offset _zoomStartFocal = Offset.zero;
  Offset _zoomStartOffset = Offset.zero;

  /// Where the photo sits in the stage at zoom 1.
  Rect _image = Rect.zero;

  @override
  void initState() {
    super.initState();
    unawaited(_render());
  }

  Future<void> _render() async {
    final gen = ++_gen;
    final drawn = _pending.length;
    setState(() => _rendering = true);
    final proc = getIt<ImageProcessor>();
    final files = getIt<FileStore>();
    String png(String name) => files.newCapturePath('${name}_${newId()}').replaceAll('.jpg', '.png');
    try {
      final layer = await _session.render(widget.args.imageSize);
      final a = widget.args;
      final preview = await proc.previewWithBackground(
        a.photoPath,
        a.maskPath,
        a.background,
        enhance: a.enhance,
        brushPath: layer,
        outputPath: files.newCapturePath('refine_${newId()}'),
      );
      final tint = await proc.personTint(a.photoPath, a.maskPath, argb: _tintArgb, brushPath: layer, outputPath: png('tint'));
      if (!mounted || gen != _gen) return;
      setState(() {
        _preview = preview;
        _tint = tint;
        _pending.removeRange(0, math.min(drawn, _pending.length));
        _rendering = false;
      });
    } on Object catch (e) {
      debugPrint('[refine] render: $e');
      if (mounted && gen == _gen) setState(() => _rendering = false);
    }
  }

  /// A point on the stage as fractions of the photo.
  Offset _toPhoto(Offset stage) {
    final content = (stage - _offset) / _scale;
    return Offset(
      (content.dx - _image.left) / _image.width,
      (content.dy - _image.top) / _image.height,
    );
  }

  void _onStart(ScaleStartDetails d) {
    if (d.pointerCount >= 2) {
      _startZoom(d.localFocalPoint);
      return;
    }
    final p = _toPhoto(d.localFocalPoint);
    setState(() => _live = [p.dx, p.dy]);
  }

  void _startZoom(Offset focal) {
    _zoomStartScale = _scale;
    _zoomStartFocal = focal;
    _zoomStartOffset = _offset;
  }

  void _onUpdate(ScaleUpdateDetails d) {
    if (d.pointerCount >= 2) {
      // A second finger: this is a pinch, not a stroke.
      if (_zoomStartScale == null) _startZoom(d.localFocalPoint);
      final start = _zoomStartScale!;
      final scale = (start * d.scale).clamp(1.0, 6.0);
      final anchor = (_zoomStartFocal - _zoomStartOffset) / start;
      setState(() {
        _live = null;
        _scale = scale;
        _offset = d.localFocalPoint - anchor * scale;
      });
      return;
    }
    final live = _live;
    if (live == null) return;
    final p = _toPhoto(d.localFocalPoint);
    setState(() => live.addAll([p.dx, p.dy]));
  }

  void _onEnd(ScaleEndDetails d) {
    _zoomStartScale = null;
    final live = _live;
    if (live == null) return;
    final stroke = BrushStroke(keep: _keep, radius: _size / (_image.width * _scale), points: live);
    _session.strokes.add(stroke);
    setState(() {
      _live = null;
      _pending.add(stroke);
    });
    unawaited(_render());
  }

  void _undo() {
    if (_session.strokes.isEmpty) return;
    _session.strokes.removeLast();
    _pending.clear();
    unawaited(_render());
  }

  void _reset() {
    if (_session.isEmpty) return;
    _session
      ..base = null
      ..strokes.clear();
    _pending.clear();
    unawaited(_render());
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final shown = _painting || _preview == null ? widget.args.photoPath : _preview!;
    return AppScaffold(
      topBar: AppTopBar(
        leading: TopBarLeading.back,
        title: l.photoRefine,
        actions: [
          TopBarTextAction(label: l.commonDone, onPressed: () => Navigator.of(context).maybePop()),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ColoredBox(
              color: c.stage,
              child: LayoutBuilder(
                builder: (context, box) {
                  final s = widget.args.imageSize;
                  final k = math.min(box.maxWidth / s.width, box.maxHeight / s.height);
                  final size = Size(s.width * k, s.height * k);
                  _image = Rect.fromLTWH((box.maxWidth - size.width) / 2, (box.maxHeight - size.height) / 2, size.width, size.height);
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onScaleStart: _onStart,
                    onScaleUpdate: _onUpdate,
                    onScaleEnd: _onEnd,
                    child: ClipRect(
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: Transform(
                              transform: Matrix4.identity()
                                ..translateByDouble(_offset.dx, _offset.dy, 0, 1)
                                ..scaleByDouble(_scale, _scale, 1, 1),
                              child: Stack(
                                children: [
                                  Positioned.fromRect(
                                    rect: _image,
                                    child: Image.file(
                                      File(shown),
                                      key: ValueKey(shown),
                                      fit: BoxFit.fill,
                                      gaplessPlayback: true,
                                      cacheWidth: 1600,
                                    ),
                                  ),
                                  if (_painting && _tint != null)
                                    Positioned.fromRect(
                                      rect: _image,
                                      child: Image.file(File(_tint!), fit: BoxFit.fill, gaplessPlayback: true),
                                    ),
                                  Positioned.fromRect(
                                    rect: _image,
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        painter: _StrokesPainter(
                                          [
                                            ..._pending,
                                            if (_live != null) BrushStroke(keep: _keep, radius: _size / (_image.width * _scale), points: _live!),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_rendering)
                            const Positioned(left: 0, right: 0, top: 0, child: LinearProgressIndicator(minHeight: 2)),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(border: Border(top: BorderSide(color: c.border))),
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: Space.x3),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.x4, Space.x3, Space.x4, Space.x2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: PhotoChoice(label: l.photoBrushKeep, selected: _keep, onTap: () => setState(() => _keep = true)),
                        ),
                        const SizedBox(width: Space.x2),
                        Expanded(
                          child: PhotoChoice(label: l.photoBrushRemove, selected: !_keep, onTap: () => setState(() => _keep = false)),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 96),
                          child: FitText(l.photoBrushSize, style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                        ),
                        Expanded(
                          child: Slider(
                            value: _size,
                            min: _minSize,
                            max: _maxSize,
                            onChanged: (v) => setState(() => _size = v),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: SecondaryButton(
                            label: l.commonUndo,
                            dense: true,
                            onPressed: _session.strokes.isEmpty ? null : _undo,
                          ),
                        ),
                        const SizedBox(width: Space.x2),
                        Expanded(
                          child: SecondaryButton(
                            label: l.photoBrushReset,
                            dense: true,
                            onPressed: _session.isEmpty ? null : _reset,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Space.x2),
                    Text(
                      l.photoRefineHint,
                      textAlign: TextAlign.center,
                      style: context.text.bodySmall?.copyWith(color: c.muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Strokes not rendered yet, in the photo's box: Keep green, Remove red,
/// see-through.
class _StrokesPainter extends CustomPainter {
  _StrokesPainter(this.strokes);

  final List<BrushStroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      final paint = Paint()
        ..color = s.keep ? const Color(0x6634C759) : const Color(0x66FF3B30)
        ..strokeWidth = 2 * s.radius * size.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path();
      for (var i = 0; i + 1 < s.points.length; i += 2) {
        final p = Offset(s.points[i] * size.width, s.points[i + 1] * size.height);
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      if (s.points.length == 2) {
        canvas.drawCircle(Offset(s.points[0] * size.width, s.points[1] * size.height), s.radius * size.width, paint..style = PaintingStyle.fill);
      } else {
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_StrokesPainter old) => true;
}
