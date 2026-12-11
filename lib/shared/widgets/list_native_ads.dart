import 'dart:async';

import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/services/ad_sdk.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Native ads between the rows of a list (Home's Recent): the first after
/// item [first], then one every `recent_ad_every` items (Remote Config, 0 =
/// off), at most [maxSlots]. Each slot loads once and is kept while the list
/// lives, so scrolling never reloads an ad. A slot shows only once its ad has
/// loaded; no fill or no consent leaves the list as it is.
class ListNativeAds extends ChangeNotifier {
  ListNativeAds() {
    // `recent_ad_every` can change while the list is open.
    FirebaseServices.instance.addListener(notifyListeners);
  }

  static const first = 3;
  static const maxSlots = 3;

  final _ads = <int, NativeAd>{};
  final _pending = <int>{};
  final _failed = <int>{};
  Brightness? _brightness;
  int _generation = 0;
  bool _disposed = false;

  int get _every => AdSdk.nativeConfigured ? FirebaseServices.instance.recentAdEvery : 0;

  /// The ad slot after the [position]-th item (1-based) of a [count]-item
  /// list, or null. Ads only go between items, never after the last one.
  int? slotAfter(int position, int count) => slotFor(position, count, _every);

  @visibleForTesting
  static int? slotFor(int position, int count, int every) {
    if (every <= 0 || position < first || position >= count) return null;
    if ((position - first) % every != 0) return null;
    final slot = (position - first) ~/ every;
    return slot < maxSlots ? slot : null;
  }

  NativeAd? adFor(int slot) => _ads[slot];

  /// Loads the ads a [count]-item list has room for, styled for [context]'s
  /// theme. Call after each build; it only starts what isn't loaded yet.
  void ensure(BuildContext context, int count) {
    final brightness = Theme.of(context).brightness;
    if (_brightness != null && brightness != _brightness) _clear();
    _brightness = brightness;
    final every = _every;
    if (every <= 0) return;
    for (var slot = 0; slot < maxSlots && first + slot * every < count; slot++) {
      if (_ads.containsKey(slot) || _pending.contains(slot) || _failed.contains(slot)) continue;
      unawaited(_load(slot, _style(context), _generation));
    }
  }

  Future<void> _load(int slot, NativeTemplateStyle style, int generation) async {
    _pending.add(slot);
    if (!await AdSdk.ready() || _disposed || generation != _generation) {
      _pending.remove(slot);
      return;
    }
    await NativeAd(
      adUnitId: AdSdk.nativeUnit,
      request: const AdRequest(),
      nativeTemplateStyle: style,
      listener: NativeAdListener(
        onAdLoaded: (ad) {
          _pending.remove(slot);
          if (_disposed || generation != _generation) {
            ad.dispose().ignore();
            return;
          }
          _ads[slot] = ad as NativeAd;
          notifyListeners();
        },
        onAdFailedToLoad: (ad, _) {
          ad.dispose().ignore();
          _pending.remove(slot);
          // No retry for this slot while the list lives: no-fill is common.
          if (generation == _generation) _failed.add(slot);
        },
      ),
    ).load();
  }

  /// Template colors are fixed at load, so a theme change reloads every slot.
  void _clear() {
    _generation++;
    final old = _ads.values.toList();
    _ads.clear();
    _pending.clear();
    _failed.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final ad in old) {
        ad.dispose().ignore();
      }
    });
    notifyListeners();
  }

  static NativeTemplateStyle _style(BuildContext context) {
    final c = context.colors;
    return NativeTemplateStyle(
      templateType: TemplateType.small,
      mainBackgroundColor: c.surface,
      cornerRadius: 12,
      callToActionTextStyle: NativeTemplateTextStyle(
        textColor: c.accentText,
        backgroundColor: c.accentSoft,
        style: NativeTemplateFontStyle.bold,
        size: 14,
      ),
      primaryTextStyle: NativeTemplateTextStyle(textColor: c.text, style: NativeTemplateFontStyle.bold, size: 15),
      secondaryTextStyle: NativeTemplateTextStyle(textColor: c.muted, size: 13),
      tertiaryTextStyle: NativeTemplateTextStyle(textColor: c.muted, size: 13),
    );
  }

  @override
  void dispose() {
    FirebaseServices.instance.removeListener(notifyListeners);
    _disposed = true;
    _generation++;
    for (final ad in _ads.values) {
      ad.dispose().ignore();
    }
    _ads.clear();
    super.dispose();
  }
}

/// One native ad in a list, on a card so it reads apart from the user's files
/// (AdMob: ads must be clearly distinguished from content). The template
/// draws the "Ad" badge and the AdChoices icon.
class NativeAdRow extends StatelessWidget {
  const NativeAdRow({required this.ad, super.key});
  final NativeAd ad;

  // The small template's own layout needs about this much height.
  static const _height = 100.0;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.colors.border)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(height: _height, child: AdWidget(ad: ad)),
      ),
    );
  }
}
