import 'dart:math' as math;
import 'dart:ui';

import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flutter/painting.dart' show EdgeInsets;

/// Pure geometry for the camera preview.
///
/// Round 4 cover-fitted the photo to the whole screen, which cut its sides
/// off: pages looked further away than they were, and users stepped back
/// (round 7, P0-2). The preview is now shown whole in a box of the photo's
/// shape ([CameraLayout]), so with the box as the viewport these helpers
/// map screen fractions to the same photo fractions. They still handle a
/// viewport of another shape (cover fit) for safety.
abstract final class PreviewGeometry {
  /// Portrait aspect (width / height) of a capture: round 11c, 3:4 (the
  /// camera runs at 4:3, so the photo, the preview and the small analysis
  /// frames all see the same view). The layout uses it from the first
  /// frame, so nothing moves when the camera is ready (round 10, P0-2).
  static const double defaultPhotoAspect = 3 / 4;

  /// The guide frame as fractions of the [viewport]: a constant shape on
  /// screen (P1-4), 84 % of the width, or 72 % of the height of [area] if
  /// that is smaller, centred in [area] (fractions of the viewport — the
  /// part between the top bar and the controls). [aspect] is width / height.
  static Rect guideRect(double aspect, {required Size viewport, Rect area = const Rect.fromLTWH(0, 0, 1, 1)}) {
    final vw = viewport.width;
    final vh = viewport.height;
    final a = Rect.fromLTWH(area.left * vw, area.top * vh, area.width * vw, area.height * vh);
    var w = 0.84 * vw;
    var h = w / aspect;
    if (h > 0.72 * a.height) {
      h = 0.72 * a.height;
      w = h * aspect;
    }
    final c = a.center;
    return Rect.fromLTWH((c.dx - w / 2) / vw, (c.dy - h / 2) / vh, w / vw, h / vh);
  }

  /// Maps a point given as fractions of the [viewport] to fractions of the
  /// photo (0..1) for a photo of [photoAspect] (portrait width / height)
  /// cover-fitted to the viewport. Points outside the photo are clamped.
  static Offset viewportToPhoto(Offset p, {required double photoAspect, required Size viewport}) {
    final vw = viewport.width;
    final vh = viewport.height;
    // Photo of width photoAspect, height 1, scaled by k to cover.
    final k = math.max(vw / photoAspect, vh);
    final shownW = photoAspect * k;
    final shownH = k;
    final offX = (vw - shownW) / 2;
    final offY = (vh - shownH) / 2;
    final x = (p.dx * vw - offX) / shownW;
    final y = (p.dy * vh - offY) / shownH;
    return Offset(x.clamp(0, 1), y.clamp(0, 1));
  }

  /// The inverse of [viewportToPhoto]: a photo point (fractions) as
  /// fractions of the [viewport] the photo is cover-fitted to.
  static Offset photoToViewport(Offset p, {required double photoAspect, required Size viewport}) {
    final vw = viewport.width;
    final vh = viewport.height;
    final k = math.max(vw / photoAspect, vh);
    final shownW = photoAspect * k;
    final shownH = k;
    return Offset(((vw - shownW) / 2 + p.dx * shownW) / vw, ((vh - shownH) / 2 + p.dy * shownH) / vh);
  }

  /// Round 11e, P0-28: a point of the analysis frame (fractions, portrait
  /// [frameAspect] = width / height) as fractions of the photo
  /// ([photoAspect]). Both see the same view; a frame of another shape is
  /// its centred part (CameraX crops the middle), so a 4:3 frame maps 1:1.
  static Offset frameToPhoto(Offset p, {required double frameAspect, required double photoAspect}) {
    if ((frameAspect - photoAspect).abs() < 1e-3) return p;
    if (frameAspect < photoAspect) {
      // Narrower: the frame has the photo's full height, part of its width.
      final k = frameAspect / photoAspect;
      return Offset((1 - k) / 2 + p.dx * k, p.dy);
    }
    final k = photoAspect / frameAspect;
    return Offset(p.dx, (1 - k) / 2 + p.dy * k);
  }

  /// The guide frame in photo coordinates, as a [Quad].
  static Quad guideQuad(
    double aspect, {
    required double photoAspect,
    required Size viewport,
    Rect area = const Rect.fromLTWH(0, 0, 1, 1),
  }) {
    final r = guideRect(aspect, viewport: viewport, area: area);
    Pt pt(Offset o) {
      final m = viewportToPhoto(o, photoAspect: photoAspect, viewport: viewport);
      return Pt(m.dx, m.dy);
    }

    return Quad(tl: pt(r.topLeft), tr: pt(r.topRight), br: pt(r.bottomRight), bl: pt(r.bottomLeft));
  }
}

/// Round 11e, P0-28 (replaces 11d's full-screen cover): what you see is
/// exactly what you get. The preview, the analysis frames and the photo
/// are all 4:3; the preview is shown whole ("contain", nothing cut off) at
/// full width, 3:4 portrait, right under the status bar. The top bar sits
/// on it; under it, on black, the status chip, the mode strip and the
/// shutter row. On a phone too short for that, the chip and the strip sit
/// on the bottom of the preview (on a gradient); the shutter row is always
/// on black, and the preview shrinks (centred, still 3:4) only if even the
/// shutter row wouldn't fit.
class CameraLayout {
  const CameraLayout._(this.box, this.guideArea, this.controlsTop, {required this.controlsOnPreview});

  /// Builds the layout for a [screen] with system [padding]. [modes]: the
  /// mode strip is shown. The preview has the photo's shape (3:4).
  factory CameraLayout.of(Size screen, EdgeInsets padding, {required bool modes}) {
    const aspect = PreviewGeometry.defaultPhotoAspect;
    final controlsTop = screen.height - padding.bottom - controlsHeight;
    var w = screen.width;
    var h = w / aspect;
    final maxH = controlsTop - padding.top;
    if (h > maxH && maxH > 0) {
      h = maxH;
      w = h * aspect;
    }
    final box = Rect.fromLTWH((screen.width - w) / 2, padding.top, w, h);
    final under = bottomOverlay(modes: modes) + chipGap;
    final onPreview = controlsTop - box.bottom < under;
    final top = topBar / h;
    final bottom = onPreview ? (h - bottomOverlay(modes: modes)) / h : 1.0;
    return CameraLayout._(
      box,
      Rect.fromLTRB(0, math.min(top, 0.4), 1, math.max(bottom, 0.6)),
      controlsTop,
      controlsOnPreview: onPreview,
    );
  }

  /// The status chip's gap under the preview.
  static const double chipGap = 12;

  /// ✕ · title · flash, over the top of the box.
  static const double topBar = 70;

  /// The shutter row (80) and its margins, at the bottom of the screen.
  static const double controlsHeight = 80 + 2 * 14;


  static const double modePills = 36;
  static const double hintChip = 40;
  static const double gap = 10;

  /// How much of the box bottom the pills and the hint cover.
  static double bottomOverlay({required bool modes}) => (modes ? modePills + gap : 0) + hintChip + gap;

  /// The preview box, in screen pixels: 3:4, the photo exactly.
  final Rect box;

  /// Where the shutter row starts, in screen pixels.
  final double controlsTop;

  /// The chip and the mode strip sit on the bottom of the preview (a phone
  /// too short to put them under it).
  final bool controlsOnPreview;

  /// Where the ID / passport frame is centred: the part of the box between
  /// the top bar and the pills, as fractions of the box.
  final Rect guideArea;
}
