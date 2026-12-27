import 'package:flash_dox/features/ocr/domain/text_recognizer.dart';
import 'package:flash_dox/features/scanner/data/page_orienter.dart';
import 'package:flutter_test/flutter_test.dart';

TextLineInfo line(String text, double angle, [double? c = 0.95]) => (text: text, angle: angle, confidence: c);

/// v1.4 B21-1, layer 2: which way up a page is, from its text lines.
void main() {
  test('the line direction picks the turn (clockwise quarter turns)', () {
    expect(PageOrienter.turnsForAngle(2), 0);
    expect(PageOrienter.turnsForAngle(-12), 0);
    // Text running down the page (90°): the page turns −90°.
    expect(PageOrienter.turnsForAngle(88), 3);
    // Text running up (270° = −90°): +90°.
    expect(PageOrienter.turnsForAngle(-91), 1);
    expect(PageOrienter.turnsForAngle(270), 1);
    expect(PageOrienter.turnsForAngle(178), 2);
    expect(PageOrienter.turnsForAngle(-175), 2);
    // Between the bands: unsure, kept.
    expect(PageOrienter.turnsForAngle(45), isNull);
  });

  test('median direction across ±180 and short lines ignored', () {
    final lines = PageOrienter.textLines([line('Invoice no', 179), line('Total due', -178), line('Date 12', 177), line('ab', 0), line(' x ', 0)]);
    expect(lines, hasLength(3));
    expect(PageOrienter.medianAngle(lines).abs(), greaterThan(170));
    expect(PageOrienter.medianAngle([line('aaa', 85), line('bbb', 90), line('ccc', 95)]), closeTo(90, 0.01));
  });

  test('upside down: read 180° only when unsure, turn only when clearly better', () {
    final sure = [line('The quick brown fox', 0), line('jumps over the lazy', 1), line('dog again today', -1)];
    expect(PageOrienter.mayBeUpsideDown(sure), isFalse);
    final weak = [line('qɟ uʍoɹq', 0, 0.4), line('sdɯnɾ ɹǝʌo', 0, 0.5), line('ʎzɐl ǝɥʇ', 0, 0.45)];
    expect(PageOrienter.mayBeUpsideDown(weak), isTrue);
    expect(PageOrienter.upsideDown(weak, sure), isTrue);
    expect(PageOrienter.upsideDown(sure, weak), isFalse);
    // Fewer than 3 lines on the turned page: kept.
    expect(PageOrienter.upsideDown(weak, sure.take(2).toList()), isFalse);
  });

  test('the camera turn from the [orient] line', () {
    expect(PageOrienter.exifFrom('[orient] exif=6 import pixels=4000x3000 final=90° (tag only)'), 90);
    expect(PageOrienter.exifFrom(null), isNull);
  });
}
