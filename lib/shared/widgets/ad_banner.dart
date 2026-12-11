import 'dart:async';

import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/services/ad_sdk.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Puts an anchored adaptive banner under [child]. Takes no space until an ad
/// has loaded, and none at all while Remote Config's `banner_ads_enabled` is
/// off, consent forbids ads, or the phone is offline. While the banner shows
/// it owns the bottom inset, so [child]'s floating buttons sit right above it.
/// Hidden while the keyboard is up, away from the keys (AdMob placement policy).
class AdBannerFrame extends StatefulWidget {
  const AdBannerFrame({required this.child, super.key});
  final Widget child;

  @override
  State<AdBannerFrame> createState() => _AdBannerFrameState();
}

class _AdBannerFrameState extends State<AdBannerFrame>
    with WidgetsBindingObserver {
  final FirebaseServices _services = FirebaseServices.instance;
  // Banner height cap in dp: a standard banner strip, not a block of Home.
  static const _maxHeight = 60;
  BannerAd? _ad;
  late AdSize _size;
  int _width = 0;
  int _generation = 0;
  bool _wanted = false;
  bool _keyboard = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _services.addListener(_sync);
    AdSdk.consentChanges.addListener(_reload);
  }

  // The window's inset: a Scaffold above has already removed it from this
  // context's MediaQuery.
  @override
  void didChangeMetrics() {
    final keyboard = View.of(context).viewInsets.bottom > 0;
    if (keyboard != _keyboard) setState(() => _keyboard = keyboard);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final width = MediaQuery.sizeOf(context).width.truncate();
    if (width != _width) {
      _width = width;
      _reload();
    }
  }

  bool get _enabled => AdSdk.bannerConfigured && _services.bannerAds;

  void _sync() {
    if (_enabled != _wanted) _reload();
  }

  void _reload() {
    _generation++;
    _wanted = _enabled;
    final old = _ad;
    if (old != null) {
      // Take the AdWidget out of the tree before the ad is disposed.
      setState(() => _ad = null);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => old.dispose().ignore(),
      );
    }
    if (_wanted && _width > 0) unawaited(_load(_generation, _width));
  }

  Future<void> _load(int generation, int width) async {
    if (!await AdSdk.ready() || !mounted || generation != _generation) return;
    await BannerAd(
      adUnitId: AdSdk.bannerUnit,
      // Full width, Google picks the height up to the cap.
      size: AdSize.getInlineAdaptiveBannerAdSize(width, _maxHeight),
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) async {
          final size = await (ad as BannerAd).getPlatformAdSize();
          if (!mounted || generation != _generation || size == null) {
            ad.dispose().ignore();
            return;
          }
          setState(() {
            _ad = ad;
            _size = size;
          });
        },
        onAdFailedToLoad: (ad, _) => ad.dispose().ignore(),
      ),
    ).load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _services.removeListener(_sync);
    AdSdk.consentChanges.removeListener(_reload);
    _ad?.dispose().ignore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    final keyboard = _keyboard;
    final show = ad != null && !keyboard;
    // The same tree shape with or without an ad, so [child] keeps its state.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeBottom: show,
            child: widget.child,
          ),
        ),
        if (ad != null)
          Offstage(
            offstage: keyboard,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.colors.bg,
                border: Border(top: BorderSide(color: context.colors.border)),
              ),
              child: SafeArea(
                top: false,
                child: Center(
                  heightFactor: 1,
                  child: SizedBox(
                    width: _size.width.toDouble(),
                    height: _size.height.toDouble(),
                    child: AdWidget(ad: ad),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
