import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;

/// v1.5 (owner's phone, 30 Dec): ID colour evens out a shadow on a card,
/// colours kept, never more than [pipe.kCardShadowMaxGain] brighter.
void main() {
  cv.Mat shadowedCard(double depth) {
    final card = cv.Mat.fromScalar(760, 1200, cv.MatType.CV_8UC3, cv.Scalar(200, 225, 205));
    final shadow = cv.Mat.zeros(760, 1200, cv.MatType.CV_8UC1);
    cv.rectangle(shadow, cv.Rect(0, 380, 500, 380), cv.Scalar.all(255), thickness: -1);
    final soft = cv.gaussianBlur(shadow, (0, 0), 25);
    final sd = soft.data;
    final cd = card.data;
    for (var i = 0; i < 760 * 1200; i++) {
      final k = 1 - depth * sd[i] / 255;
      for (var c = 0; c < 3; c++) {
        cd[i * 3 + c] = (cd[i * 3 + c] * k).round();
      }
    }
    shadow.dispose();
    soft.dispose();
    cv.putText(card, 'PAKISTAN 37405', cv.Point(80, 200), cv.FONT_HERSHEY_SIMPLEX, 3, cv.Scalar.all(20), thickness: 8);
    return card;
  }

  test('a very dark shadow (60 %) is lifted part way: the cap protects the photo', () {
    final card = shadowedCard(0.4);
    final out = pipe.cardEvenLight(card);
    final before = card.atPixel(650, 150)[1];
    final after = out.atPixel(650, 150)[1];
    expect(after, greaterThan(before + 40));
    expect(after / before, lessThanOrEqualTo(pipe.kCardShadowMaxGain + 0.05));
    card.dispose();
    out.dispose();
  });

  test('a shadow on a light green card is lifted, capped, hue kept', () {
    // 1200 × 760 card, light green; its lower left third in a soft shadow
    // (×0.7, like a phone's shadow); a block of print on top.
    final card = shadowedCard(0.3);
    final out = pipe.cardEvenLight(card);
    final inShadow = card.atPixel(650, 150);
    final lifted = out.atPixel(650, 150);
    final lit = out.atPixel(650, 1000);
    // Lifted towards the lit card, by at most the cap.
    expect(lifted[1], greaterThan(inShadow[1] + 30));
    expect(lifted[1] / inShadow[1], lessThanOrEqualTo(pipe.kCardShadowMaxGain + 0.05));
    expect((lifted[1] - lit[1]).abs(), lessThan(25));
    // Still green: G above B and R, as on the lit card.
    expect(lifted[1], greaterThan(lifted[0]));
    expect(lifted[1], greaterThan(lifted[2]));
    for (final m in [card, out]) {
      m.dispose();
    }
  });

  test('with the photo found, the shadow is lifted fully and the photo is not', () {
    // A dark "photo" (face) on the right, in the light; the shadow on the left.
    final card = shadowedCard(0.4);
    cv.rectangle(card, cv.Rect(900, 200, 180, 260), cv.Scalar(70, 75, 70), thickness: -1);
    // Face box: the middle of that photo.
    const box = [920 / 1200, 260 / 760, 1060 / 1200, 400 / 760];
    final out = pipe.cardEvenLight(card, photoBox: box);
    final photoBefore = card.atPixel(330, 990)[1];
    final photoAfter = out.atPixel(330, 990)[1];
    // Only the light lift of the card around it (~1.1x), never the 2.4x its
    // own dark areas would get.
    expect(photoAfter / photoBefore, lessThan(1.2), reason: 'the photo keeps its tone');
    final shadowBefore = card.atPixel(650, 150)[1];
    final shadowAfter = out.atPixel(650, 150)[1];
    final lit = out.atPixel(650, 700)[1];
    expect(shadowAfter, greaterThan(shadowBefore + 60), reason: 'lifted further than the 1.6x cap');
    expect((shadowAfter - lit).abs(), lessThan(30));
    card.dispose();
    out.dispose();
  });
}
