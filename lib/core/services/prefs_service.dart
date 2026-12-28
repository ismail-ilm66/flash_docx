import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Thin typed wrapper so features don't scatter string keys.
@lazySingleton
class PrefsService {
  PrefsService(this._prefs);

  final SharedPreferences _prefs;

  static const _themeMode = 'theme_mode';
  static const _defaultFilter = 'default_filter';
  static const _defaultFormat = 'default_export_format';
  static const _defaultPageSize = 'default_page_size';
  static const _flashOn = 'camera_flash_on';
  static const _consentDone = 'ads_consent_done';
  static const _shutterSound = 'camera_shutter_sound';
  static const _magneticEdges = 'crop_magnetic_edges';
  static const _defaultQuality = 'default_export_quality';
  static const _signatureInk = 'signature_ink';
  static const _shareMoreOpen = 'share_more_open';
  static const _detectTestFiles = 'detect_test_files';
  static const _saveLiveFrames = 'save_live_frames';
  static const _perfLog = 'perf_log_on';
  static const _softUpdateLaterCode = 'soft_update_later_code';
  static const _softUpdateLaterAt = 'soft_update_later_at';
  static const _exportFooter = 'export_footer';
  static const _photoBackground = 'photo_background';
  static const _autoCapture = 'camera_auto_capture';
  static const _hdPhotos = 'camera_hd_photos';
  static const _tiltGuide = 'camera_tilt_guide';
  static const _grid = 'camera_grid';
  static const _autoCrop = 'camera_auto_crop';
  static const _autoRotate = 'auto_rotate_pages';
  static const _hdWarned = 'camera_hd_warned';
  static const _lastCardFilter = 'last_card_filter';
  static const _defaultFilterChosen = 'default_filter_chosen';
  static const _filterResetV21 = 'filter_reset_b21';

  String? get themeMode => _prefs.getString(_themeMode);
  Future<void> setThemeMode(String v) => _prefs.setString(_themeMode, v);

  /// The Document scans' filter (Settings → Default filter; Auto when
  /// unset). v1.4 B21-5: changed only from Settings, which also marks it as
  /// the user's choice ([defaultFilterChosen]); Enhance never writes it.
  String? get defaultFilter => _prefs.getString(_defaultFilter);
  Future<void> setDefaultFilter(String v) async {
    await _prefs.setString(_defaultFilter, v);
    await _prefs.setBool(_defaultFilterChosen, true);
  }

  bool get defaultFilterChosen => _prefs.getBool(_defaultFilterChosen) ?? false;

  /// v1.4 B21-5, once on the first start of this version: Update 2's U2-22
  /// saved the last filter tapped on Enhance as the default (often
  /// "Original", so new scans came out grey and unprocessed). A default
  /// the user didn't pick in Settings goes back to Auto, and the ID card /
  /// passport one (no longer used) is dropped.
  Future<void> resetRememberedFilters() async {
    if (_prefs.getBool(_filterResetV21) ?? false) return;
    if (!defaultFilterChosen) await _prefs.remove(_defaultFilter);
    await _prefs.remove(_lastCardFilter);
    await _prefs.setBool(_filterResetV21, true);
  }

  String? get defaultExportFormat => _prefs.getString(_defaultFormat);
  Future<void> setDefaultExportFormat(String v) =>
      _prefs.setString(_defaultFormat, v);

  String? get defaultPageSize => _prefs.getString(_defaultPageSize);
  Future<void> setDefaultPageSize(String v) =>
      _prefs.setString(_defaultPageSize, v);

  /// R2-08 e: the hidden "Save detection test files" switch (Settings →
  /// tap the version 7 times). Off by default.
  bool get detectTestFiles => _prefs.getBool(_detectTestFiles) ?? false;
  Future<void> setDetectTestFiles(bool on) => _prefs.setBool(_detectTestFiles, on);

  /// R2-13: the hidden "Save live frame" switch (same sheet). Off by default.
  bool get saveLiveFrames => _prefs.getBool(_saveLiveFrames) ?? false;

  /// v1.4 B22-4 (internal): every camera photo, untouched, also goes to
  /// Pictures/Flash Dox/fd_originals, so the owner can send same-room
  /// originals to tune Auto on.
  bool get saveOriginals => _prefs.getBool('save_original_photos') ?? false;
  Future<void> setSaveOriginals(bool on) => _prefs.setBool('save_original_photos', on);
  Future<void> setSaveLiveFrames(bool on) => _prefs.setBool(_saveLiveFrames, on);

  /// The test panel's "Write logs" switch (Settings → long-press the
  /// version; debug, profile and test builds). Off by default in the test
  /// build, so nothing is logged until the tester turns it on.
  bool get perfLog => _prefs.getBool(_perfLog) ?? !kReleaseMode;
  Future<void> setPerfLog(bool on) => _prefs.setBool(_perfLog, on);

  /// The version the user tapped "Later" for on the update sheet, and when.
  int? get softUpdateLaterCode => _prefs.getInt(_softUpdateLaterCode);
  DateTime? get softUpdateLaterAt {
    final ms = _prefs.getInt(_softUpdateLaterAt);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> setSoftUpdateLater(int versionCode, DateTime at) async {
    await _prefs.setInt(_softUpdateLaterCode, versionCode);
    await _prefs.setInt(_softUpdateLaterAt, at.millisecondsSinceEpoch);
  }

  bool get flashOn => _prefs.getBool(_flashOn) ?? false;
  Future<void> setFlashOn(bool v) => _prefs.setBool(_flashOn, v);

  /// v1.4 B22-5: the flash setting (`off`, `auto`, `on`; the torch is never
  /// remembered). Older installs saved only on / off ([flashOn]).
  String get cameraFlash => _prefs.getString('camera_flash_mode') ?? (flashOn ? 'on' : 'off');
  Future<void> setCameraFlash(String v) async {
    await _prefs.setString('camera_flash_mode', v);
    await setFlashOn(v == 'on');
  }

  bool get magneticEdges => _prefs.getBool(_magneticEdges) ?? true;
  Future<void> setMagneticEdges(bool v) => _prefs.setBool(_magneticEdges, v);

  bool get shutterSound => _prefs.getBool(_shutterSound) ?? true;
  Future<void> setShutterSound(bool v) => _prefs.setBool(_shutterSound, v);

  // Round 11, P1-6: camera settings (⋮).
  bool get autoCapture => _prefs.getBool(_autoCapture) ?? false;
  Future<void> setAutoCapture(bool v) => _prefs.setBool(_autoCapture, v);
  bool get hdPhotos => _prefs.getBool(_hdPhotos) ?? false;
  Future<void> setHdPhotos(bool v) => _prefs.setBool(_hdPhotos, v);
  bool get tiltGuide => _prefs.getBool(_tiltGuide) ?? true;
  Future<void> setTiltGuide(bool v) => _prefs.setBool(_tiltGuide, v);
  bool get grid => _prefs.getBool(_grid) ?? false;
  Future<void> setGrid(bool v) => _prefs.setBool(_grid, v);
  bool get autoCrop => _prefs.getBool(_autoCrop) ?? true;

  /// v1.4 B21-1: Settings → Scanning → "Auto-rotate pages" (text decides
  /// which way up a page is). On by default.
  bool get autoRotatePages => _prefs.getBool(_autoRotate) ?? true;

  /// One-time jobs that have run (round 11b).
  bool flag(String key) => _prefs.getBool(key) ?? false;
  Future<void> setFlag(String key) => _prefs.setBool(key, true);

  /// Update 2, U2-18: a NEW badge shows until its tool is opened
  /// ([setFlag] with [key]) or 30 days after it was first shown.
  bool showNewBadge(String key, DateTime now) {
    if (flag(key)) return false;
    final since = _prefs.getInt('${key}_since');
    if (since == null) {
      unawaited(_prefs.setInt('${key}_since', now.millisecondsSinceEpoch));
      return true;
    }
    return now.difference(DateTime.fromMillisecondsSinceEpoch(since)) < const Duration(days: 30);
  }

  /// Round 11b, P0-20: "HD uses more memory…" was shown.
  bool get hdWarned => _prefs.getBool(_hdWarned) ?? false;
  Future<void> setHdWarned() => _prefs.setBool(_hdWarned, true);
  Future<void> setAutoCrop(bool v) => _prefs.setBool(_autoCrop, v);
  Future<void> setAutoRotatePages(bool v) => _prefs.setBool(_autoRotate, v);

  String? get defaultQuality => _prefs.getString(_defaultQuality);
  Future<void> setDefaultQuality(String v) => _prefs.setString(_defaultQuality, v);

  String? get signatureInk => _prefs.getString(_signatureInk);
  Future<void> setSignatureInk(String v) => _prefs.setString(_signatureInk, v);

  /// Update 2, U2-17: where a signature (or date stamp, [kind]) was last
  /// placed, as "cx,cy,width,rotation" (page fractions, degrees).
  String? stampPlacement(String kind) => _prefs.getString('stamp_placement_$kind');
  Future<void> setStampPlacement(String kind, String v) => _prefs.setString('stamp_placement_$kind', v);

  /// The passport photo background last chosen (round 10, P1-7).
  String? get photoBackground => _prefs.getString(_photoBackground);
  Future<void> setPhotoBackground(String v) => _prefs.setString(_photoBackground, v);

  /// "Add Flash Dox footer to pages" (round 10, P1-6): on by default.
  bool get exportFooter => _prefs.getBool(_exportFooter) ?? true;
  Future<void> setExportFooter(bool v) => _prefs.setBool(_exportFooter, v);

  /// Share sheet › More options open (round 10, P1-1).
  bool get shareMoreOpen => _prefs.getBool(_shareMoreOpen) ?? false;
  Future<void> setShareMoreOpen(bool v) => _prefs.setBool(_shareMoreOpen, v);

  /// The format and layout last shared, per scan mode (round 10, P1-2).
  String? lastShareFormat(String mode) => _prefs.getString('share_format_$mode');
  String? lastShareLayout(String mode) => _prefs.getString('share_layout_$mode');
  Future<void> setLastShare(String mode, {required String format, required String layout}) async {
    await _prefs.setString('share_format_$mode', format);
    await _prefs.setString('share_layout_$mode', layout);
  }

  bool get consentDone => _prefs.getBool(_consentDone) ?? false;
  Future<void> setConsentDone(bool v) => _prefs.setBool(_consentDone, v);

  // ---- v1.4 R3, V14-J: the Play rating prompt ----

  /// App starts so far (the prompt never shows on the first).
  int get appOpens => _prefs.getInt('app_opens') ?? 0;
  Future<void> addAppOpen() => _prefs.setInt('app_opens', appOpens + 1);

  /// Shares and saves that reached their target.
  int get shareSuccessCount => _prefs.getInt('share_success_count') ?? 0;
  Future<void> addShareSuccess() => _prefs.setInt('share_success_count', shareSuccessCount + 1);

  int get reviewAskedCount => _prefs.getInt('review_asked_count') ?? 0;
  DateTime? get reviewLastAsked {
    final ms = _prefs.getInt('review_last_asked');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// [shareSuccessCount] when it was last asked: the next try waits for a
  /// share after that.
  int get reviewSharesAtAsk => _prefs.getInt('review_shares_at_ask') ?? 0;

  Future<void> setReviewAsked(DateTime at) async {
    await _prefs.setInt('review_asked_count', reviewAskedCount + 1);
    await _prefs.setInt('review_last_asked', at.millisecondsSinceEpoch);
    await _prefs.setInt('review_shares_at_ask', shareSuccessCount);
  }

  // ---- v1.4 B2-1 / B2-2 ----

  /// The rollout bucket's id (Firebase's app instance id once known, else a
  /// random one), kept so a phone stays in or out of a rollout step.
  String? get edgeInstallId => _prefs.getString('edge_install_id');
  Future<void> setEdgeInstallId(String id) => _prefs.setString('edge_install_id', id);

  /// A + B together took over 150 ms (median of the first 5 pages): this
  /// phone runs model A only, with the classic detection when A isn't sure.
  bool get edgeModelsSlow => _prefs.getBool('edge_models_slow') ?? false;
  Future<void> setEdgeModelsSlow() => _prefs.setBool('edge_models_slow', true);

  /// The first pages' A + B times (ms), until there are 5.
  List<int> get edgeModelTimes => [for (final v in _prefs.getStringList('edge_model_times') ?? const <String>[]) ?int.tryParse(v)];
  Future<void> setEdgeModelTimes(List<int> ms) => _prefs.setStringList('edge_model_times', [for (final v in ms) '$v']);

  /// The camera's Flash Magic switch (off by default).
  bool get flashMagicOn => _prefs.getBool('flash_magic_on') ?? false;
  Future<void> setFlashMagicOn(bool on) => _prefs.setBool('flash_magic_on', on);

  /// When Flash Magic first became available here (the Home card's NEW
  /// badge shows for 14 days).
  DateTime? get flashMagicSeenAt {
    final ms = _prefs.getInt('flash_magic_seen_at');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> setFlashMagicSeenAt(DateTime at) => _prefs.setInt('flash_magic_seen_at', at.millisecondsSinceEpoch);

  /// The card's NEW badge: 14 days from when the card was first shown.
  bool showMagicNew(DateTime now) {
    final seen = flashMagicSeenAt;
    if (seen == null) {
      unawaited(setFlashMagicSeenAt(now));
      return true;
    }
    return now.difference(seen) < const Duration(days: 14);
  }

  /// Hidden test switch: Flash Magic on this phone whatever Remote Config
  /// and the rollout say (never on low-RAM phones).
  bool get flashMagicTest => _prefs.getBool('flash_magic_test') ?? false;
  Future<void> setFlashMagicTest(bool on) => _prefs.setBool('flash_magic_test', on);

  /// Hidden test switch (B2-1, from R1): at Next on Adjust edges, save the
  /// photo and its final corners for labelling (fd_train).
  bool get saveLabelSamples => _prefs.getBool('save_label_samples') ?? false;
  Future<void> setSaveLabelSamples(bool on) => _prefs.setBool('save_label_samples', on);
}
