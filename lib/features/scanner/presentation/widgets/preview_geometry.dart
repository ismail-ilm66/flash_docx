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

  /// v1.5 P1-3/4: the part of the photo (fractions) the [viewport] shows:
  /// its middle, of the viewport's shape. Ingest cuts the photo to it
  /// (`CaptureMeta.shownAspect`).
  static Rect shownPart({required double photoAspect, required Size viewport}) {
    final a = viewportToPhoto(Offset.zero, photoAspect: photoAspect, viewport: viewport);
    final b = viewportToPhoto(const Offset(1, 1), photoAspect: photoAspect, viewport: viewport);
    return Rect.fromLTRB(a.dx, a.dy, b.dx, b.dy);
  }

  /// [q] (fractions of the whole photo) as fractions of its [part]: where
  /// it lies once the photo is cut to what was shown. Clamped to the part.
  static Quad intoPart(Quad q, Rect part) {
    Pt map(Pt p) => Pt(
      ((p.x - part.left) / part.width).clamp(0.0, 1.0),
      ((p.y - part.top) / part.height).clamp(0.0, 1.0),
    );
    return Quad(tl: map(q.tl), tr: map(q.tr), br: map(q.br), bl: map(q.bl));
  }

  /// Whether [q] (whole-photo fractions) lies inside [part], give or take
  /// [slack] of the part's size: a live outline that ran off the screen is
  /// not handed to ingest once the photo is cut.
  static bool insidePart(Quad q, Rect part, {double slack = 0.03}) {
    bool inside(Pt p) =>
        p.x >= part.left - slack * part.width &&
        p.x <= part.right + slack * part.width &&
        p.y >= part.top - slack * part.height &&
        p.y <= part.bottom + slack * part.height;
    return q.points.every(inside);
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

/// v1.4 B23-6 (like CamScanner, replaces round 11e's 3:4 "contain" box):
/// the status bar is hidden on the camera, and the preview fills the
/// screen from the top down to the mode strip, cover-fitted (a centred
/// crop of the 4:3 stream; [PreviewGeometry] maps the crop). The top bar
/// floats on it on a soft gradient, the hint is a pill near its bottom
/// edge, and under it, on black, one compact block: the mode strip right
/// above the shutter row (about 150 dp).
class CameraLayout {
  const CameraLayout._(this.box, this.guideArea, this.controlsTop);

  /// Builds the layout for a [screen] with system [padding] (the status bar
  /// hidden: only a cut-out is left on top). [modes]: the mode strip is
  /// shown.
  factory CameraLayout.of(Size screen, EdgeInsets padding, {required bool modes}) {
    final controlsTop = screen.height - padding.bottom - controlsHeight;
    final bottom = math.max(screen.height * 0.4, controlsTop - (modes ? modeBand : 0));
    final box = Rect.fromLTWH(0, 0, screen.width, bottom);
    final h = box.height;
    final top = (padding.top + topBar) / h;
    final low = (h - hintChip - 2 * gap) / h;
    return CameraLayout._(
      box,
      Rect.fromLTRB(0, math.min(top, 0.4), 1, math.max(low, 0.6)),
      controlsTop,
    );
  }

  /// The mode strip's band between the preview and the shutter row.
  static const double modeBand = modePills + gap;

  /// ✕ · title · flash, over the top of the box.
  static const double topBar = 70;

  /// The shutter row (80) and its margins, at the bottom of the screen.
  static const double controlsHeight = 80 + 2 * 14;

  static const double modePills = 36;
  static const double hintChip = 40;
  static const double gap = 10;

  /// The preview box, in screen pixels: from the top of the screen to the
  /// mode strip (B23-6; the 4:3 stream is cover-fitted into it).
  final Rect box;

  /// Where the shutter row starts, in screen pixels.
  final double controlsTop;

  /// Where the ID / passport frame is centred: the part of the box between
  /// the top bar and the pills, as fractions of the box.
  final Rect guideArea;
}
