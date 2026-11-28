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

/// Round 11d, P0-25: the preview fills the whole screen ("cover": scaled
/// up until both sides are filled, the extra width cut off left and
/// right); the top bar and the controls sit on top of it on gradients. The
/// photo is the full sensor frame (Adjust edges shows all of it). The live
/// outline and the ID / passport frames map through the same cover scale
/// ([PreviewGeometry]), so they line up with the page.
class CameraLayout {
  const CameraLayout._(this.box, this.guideArea, this.controlsTop);

  /// Builds the layout for a [screen] with system [padding]. [modes]: the
  /// mode strip is shown above the shutter row. The box is the screen,
  /// whatever the photo's shape.
  factory CameraLayout.of(Size screen, EdgeInsets padding, {required bool modes}) {
    final box = Offset.zero & screen;
    final h = screen.height;
    final controlsTop = h - padding.bottom - controlsHeight;
    final top = padding.top + topBar;
    final bottom = controlsTop - bottomOverlay(modes: modes);
    final guideTop = math.min(top / h, 0.4);
    final guideBottom = math.max(bottom / h, 0.6);
    return CameraLayout._(box, Rect.fromLTRB(0, guideTop, 1, guideBottom), controlsTop);
  }

  /// ✕ · title · flash, over the top of the box.
  static const double topBar = 70;

  /// The shutter row (80) and its margins, at the bottom of the screen.
  static const double controlsHeight = 80 + 2 * 14;

  /// The dark gradient under the controls (round 11d: #000 0 → 70 %).
  static const double bottomGradient = 190;

  static const double modePills = 36;
  static const double hintChip = 40;
  static const double gap = 10;

  /// How much of the box bottom the pills and the hint cover.
  static double bottomOverlay({required bool modes}) => (modes ? modePills + gap : 0) + hintChip + gap;

  /// The preview box, in screen pixels: the whole screen (round 11d).
  final Rect box;

  /// Where the shutter row starts, in screen pixels.
  final double controlsTop;

  /// Where the ID / passport frame is centred: the part of the box between
  /// the top bar and the pills, as fractions of the box.
  final Rect guideArea;
}
