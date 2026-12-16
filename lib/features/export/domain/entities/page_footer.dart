import 'package:flash_dox/features/documents/domain/entities/entities.dart';

/// The "FD Scanner" footer on exported document pages
/// (round 10, P1-6; round 11 style, artboard *FooterBadge*). It sits in its
/// own white band under the page, so it never covers the scan: a black
/// rounded square with the white logo mark and the name beside it,
/// right-aligned. On by default and free to turn off. Drawn only at export,
/// never on the stored page.
abstract final class PageFooter {
  /// R2-02: just "FD Scanner".
  static const brand = 'FD Scanner';
  static const tagline = '';
  static const text = '$brand$tagline';

  /// The store page. (The fix list wrote `com.swatnoa…`; the app id is
  /// `com.swtnoa.flashdox`.)
  static const url = 'https://play.google.com/store/apps/details?id=com.swtnoa.flashdox';

  /// R2-02, on an A4 page: a 10 mm white strip, a 6.5 mm black square
  /// (radius 1.3 mm) with the 4.5 mm white mark, a 1.6 mm gap and 10 pt
  /// Manrope SemiBold text, 8 mm from the right edge, centred in the strip.
  /// Every other page or image scales it by its width ([scaleFor]): text
  /// 1.7 %, square 3.1 %, strip 4.8 % of the width.
  static const double bandMm = 10;
  static const double squareMm = 6.5;
  static const double squareRadiusMm = 1.3;
  static const double markMm = 4.5;
  static const int squareColor = 0xFF111111;
  static const double gapMm = 1.6;
  static const double textPt = 10;
  static const int textColor = 0xFF111111;
  static const double rightMm = 8;

  /// The page width the sizes above are for.
  static const double a4WidthMm = 210;

  /// How much bigger or smaller the footer is on a page [widthMm] wide.
  static double scaleFor(double widthMm) => widthMm / a4WidthMm;

  /// JPG / PNG and other sheets, as shares of the width.
  static const double stripOfWidth = bandMm / a4WidthMm; // 4.8 %
  static const double squareOfWidth = squareMm / a4WidthMm; // 3.1 %
  static const double rightOfWidth = rightMm / a4WidthMm;

  /// Document pages only: never ID cards or passports (people hand those to
  /// offices), passport photos or extracted text.
  static bool appliesTo(ScanDocument doc) => doc.mode == ScanMode.document;
}
