import 'package:flash_dox/features/documents/domain/entities/entities.dart';

/// The "Flash Dox: Document Scanner" footer on exported document pages
/// (round 10, P1-6; round 11 style, artboard *FooterBadge*). It sits in its
/// own white band under the page, so it never covers the scan: a black
/// rounded square with the white logo mark and the name beside it,
/// right-aligned. On by default and free to turn off. Drawn only at export,
/// never on the stored page.
abstract final class PageFooter {
  static const brand = 'Flash Dox';
  static const tagline = ': Document Scanner';
  static const text = '$brand$tagline';

  /// The store page. (The fix list wrote `com.swatnoa…`; the app id is
  /// `com.swtnoa.flashdox`.)
  static const url = 'https://play.google.com/store/apps/details?id=com.swtnoa.flashdox';

  /// Round 11d, section E (owner: bigger), on an A4 page: a 12 mm white
  /// strip, an 8 mm black square (radius 1.6 mm) with the 5.5 mm white
  /// mark, a 2 mm gap and 12 pt Manrope SemiBold text, 8 mm from the right
  /// edge, centred in the strip. Every other page or image scales it by
  /// its width ([scaleFor]): text 2.0 %, square 3.8 %, strip 5.7 % of the
  /// width.
  static const double bandMm = 12;
  static const double squareMm = 8;
  static const double squareRadiusMm = 1.6;
  static const double markMm = 5.5;
  static const int squareColor = 0xFF111111;
  static const double gapMm = 2;
  static const double textPt = 12;
  static const int textColor = 0xFF111111;
  static const double rightMm = 8;

  /// The page width the sizes above are for.
  static const double a4WidthMm = 210;

  /// How much bigger or smaller the footer is on a page [widthMm] wide.
  static double scaleFor(double widthMm) => widthMm / a4WidthMm;

  /// JPG / PNG and other sheets, as shares of the width.
  static const double stripOfWidth = bandMm / a4WidthMm; // 5.7 %
  static const double squareOfWidth = squareMm / a4WidthMm; // 3.8 %
  static const double rightOfWidth = rightMm / a4WidthMm;

  /// Document pages only: never ID cards or passports (people hand those to
  /// offices), passport photos or extracted text.
  static bool appliesTo(ScanDocument doc) => doc.mode == ScanMode.document;
}
