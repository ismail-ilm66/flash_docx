import 'dart:io';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/router/routes.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/constants/app_info.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/perf/debug_switches.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/perf/perf_run_dialog.dart';
import 'package:flash_dox/core/services/ad_sdk.dart';
import 'package:flash_dox/core/services/device_profile.dart';
import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/core/services/review_prompt.dart';
import 'package:flash_dox/core/services/share_service.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/export/domain/entities/export_options.dart';
import 'package:flash_dox/features/export/presentation/share_sheet.dart';
import 'package:flash_dox/features/feedback/send_feedback.dart';
import 'package:flash_dox/features/rewards/domain/reward_gate.dart';
import 'package:flash_dox/features/settings/presentation/cubit/settings_cubit.dart';
import 'package:flash_dox/features/settings/presentation/cubit/theme_cubit.dart';
import 'package:flash_dox/features/signature/data/signature_store.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => getIt<SettingsCubit>(),
      child: const _SettingsView(),
    );
  }
}

class _SettingsView extends StatelessWidget {
  const _SettingsView();

  Future<void> _open(String url) async {
    final uri = Uri.parse(url);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  String _bytes(int? b) {
    if (b == null) return '…';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
    if (b < 1024 * 1024 * 1024) return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _pageSize(BuildContext context, PdfPageSize p) {
    final l = context.l10n;
    return switch (p) {
      PdfPageSize.auto => l.sharePageAuto,
      PdfPageSize.a4 => l.sharePageA4,
      PdfPageSize.letter => l.sharePageLetter,
      PdfPageSize.fit => l.sharePageFit,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final storeUrl = Platform.isIOS ? AppInfo.appStoreUrl : AppInfo.playStoreUrl;
    return BlocBuilder<SettingsCubit, SettingsState>(
      builder: (context, s) {
        final cubit = context.read<SettingsCubit>();
        final format = s.defaultFormat == ExportFormat.png ? ExportFormat.jpg : s.defaultFormat;
        // Round 11: Settings opens from Home's gear; Back returns to Home
        // (also when it was opened directly).
        void back() => context.canPop() ? context.pop() : context.go(Routes.home);
        return PopScope(
          canPop: context.canPop(),
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) back();
          },
          child: AppScaffold(
          topBar: AppTopBar(title: l.settingsTitle, onLeading: back),
          body: SafeArea(
            bottom: false,
            top: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(Space.x4, Space.x2, Space.x4, Space.x6),
              children: [
                if (Platform.isAndroid) const _PrivacySettings(),
                _Section(
                  title: l.settingsAppearance,
                  child: BlocBuilder<ThemeCubit, ThemeMode>(
                    builder: (context, mode) => SegmentedPills<ThemeMode>(
                      accent: true,
                      height: 44,
                      values: const [ThemeMode.system, ThemeMode.light, ThemeMode.dark],
                      selected: mode,
                      labelOf: (m) => switch (m) {
                        ThemeMode.system => l.settingsThemeSystem,
                        ThemeMode.light => l.settingsThemeLight,
                        ThemeMode.dark => l.settingsThemeDark,
                      },
                      onChanged: context.read<ThemeCubit>().set,
                    ),
                  ),
                ),
                _Section(
                  title: l.settingsScan,
                  child: _Group(
                    rows: [
                      _Row(
                        label: l.settingsDefaultFilter,
                        value: filterLabel(context, s.defaultFilter),
                        onTap: () async {
                          final v = await showChoiceSheet<FilterType>(
                            context,
                            title: l.settingsDefaultFilter,
                            // B23-2: FD Magic is for testing, never the default.
                            values: filterChoices(fdMagic: false),
                            selected: s.defaultFilter,
                            labelOf: (f) => filterLabel(context, f),
                          );
                          if (v != null) await cubit.setDefaultFilter(v);
                        },
                      ),
                      _Row(
                        label: l.settingsAutoRotate,
                        trailing: Switch.adaptive(value: s.autoRotate, onChanged: cubit.setAutoRotate),
                        onTap: () => cubit.setAutoRotate(!s.autoRotate),
                      ),
                      _Row(
                        label: l.settingsMagneticEdges,
                        trailing: Switch.adaptive(value: s.magneticEdges, onChanged: cubit.setMagneticEdges),
                        onTap: () => cubit.setMagneticEdges(!s.magneticEdges),
                      ),
                      _Row(
                        label: l.settingsShutterSound,
                        trailing: Switch.adaptive(value: s.shutterSound, onChanged: cubit.setShutterSound),
                        onTap: () => cubit.setShutterSound(!s.shutterSound),
                      ),
                    ],
                  ),
                ),
                _Section(
                  title: l.settingsShare,
                  child: _Group(
                    rows: [
                      _Row(
                        label: l.settingsDefaultFormat,
                        value: format == ExportFormat.pdf ? l.sharePdf : l.shareJpg,
                        onTap: () async {
                          final v = await showChoiceSheet<ExportFormat>(
                            context,
                            title: l.settingsDefaultFormat,
                            values: const [ExportFormat.pdf, ExportFormat.jpg],
                            selected: format,
                            labelOf: (f) => f == ExportFormat.pdf ? l.sharePdf : l.shareJpg,
                          );
                          if (v != null) await cubit.setDefaultFormat(v);
                        },
                      ),
                      _Row(
                        label: l.settingsDefaultPageSize,
                        value: _pageSize(context, s.defaultPageSize),
                        onTap: () async {
                          final v = await showChoiceSheet<PdfPageSize>(
                            context,
                            title: l.settingsDefaultPageSize,
                            values: PdfPageSize.values,
                            selected: s.defaultPageSize,
                            labelOf: (p) => _pageSize(context, p),
                          );
                          if (v != null) await cubit.setDefaultPageSize(v);
                        },
                      ),
                      _Row(
                        label: l.settingsDefaultQuality,
                        value: qualityLabel(context, s.defaultQuality),
                        onTap: () async {
                          final v = await showChoiceSheet<ExportQuality>(
                            context,
                            title: l.settingsDefaultQuality,
                            values: ExportQuality.values,
                            selected: s.defaultQuality,
                            labelOf: (q) => qualityLabel(context, q),
                          );
                          if (v != null) await cubit.setDefaultQuality(v);
                        },
                      ),
                      _Row(
                        label: l.settingsFooter,
                        trailing: Switch.adaptive(value: s.exportFooter, onChanged: cubit.setExportFooter),
                        onTap: () => cubit.setExportFooter(!s.exportFooter),
                      ),
                    ],
                  ),
                ),
                _Section(
                  title: l.settingsSignature,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: getIt<SignatureStore>().saved,
                    builder: (context, saved, _) => _Group(
                      rows: [
                        _Row(
                          label: l.settingsMySignature,
                          value: saved ? l.settingsSignatureSaved : l.settingsSignatureNone,
                          onTap: () => context.push(Routes.signature),
                        ),
                        if (saved)
                          _Row(
                            label: l.settingsSignatureDelete,
                            onTap: () async {
                              final ok = await AppDialog.confirm(
                                context,
                                title: l.settingsSignatureDelete,
                                body: l.settingsSignatureDeleteBody,
                                confirmLabel: l.commonDelete,
                                destructive: true,
                              );
                              if (ok) await getIt<SignatureStore>().delete();
                            },
                          ),
                      ],
                    ),
                  ),
                ),
                _Section(
                  title: l.settingsStorage,
                  child: _Group(
                    rows: [
                      _Row(label: l.settingsStorageUsed, value: _bytes(s.storageBytes)),
                      _Row(
                        label: l.settingsClearTemp,
                        trailing: s.clearing
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : null,
                        onTap: s.clearing
                            ? null
                            : () async {
                                await cubit.clearTemp();
                                if (context.mounted) context.showSnack(l.settingsClearedTemp);
                              },
                      ),
                    ],
                  ),
                ),
                _Section(
                  title: l.settingsAbout,
                  child: _Group(
                    rows: [
                      _Row(label: l.settingsPrivacy, onTap: () => _open(AppInfo.privacyPolicyUrl)),
                      _Row(label: l.settingsFaq, onTap: () => _open(AppInfo.faqUrl)),
                      _Row(label: l.settingsRate, onTap: () => _open(storeUrl)),
                      // v1.4 R3, V14-I.
                      _Row(
                        label: l.settingsFeedback,
                        subtitle: l.settingsFeedbackSub,
                        icon: AppIcons.feedback,
                        onTap: () => sendFeedback(context),
                      ),
                      _Row(
                        label: l.settingsShareApp,
                        onTap: () => getIt<ShareService>().shareText('${AppInfo.name} — $storeUrl', subject: AppInfo.name),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.x1),
                Center(child: _VersionLabel(version: s.version)),
                const SizedBox(height: Space.x1),
                Center(
                  child: Text(
                    AppInfo.publisher,
                    style: context.text.labelSmall?.copyWith(color: c.muted, fontWeight: FontWeight.w700, letterSpacing: 3),
                  ),
                ),
              ],
            ),
          ),
          ),
        );
      },
    );
  }
}

class _PrivacySettings extends StatelessWidget {
  const _PrivacySettings();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: AdSdk.privacyRequired,
      builder: (context, privacy, _) {
        if (!privacy) return const SizedBox.shrink();
        Future<void> change(Future<void> Function() action) async {
          try {
            await action();
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Privacy settings are unavailable. Please try again.')),
              );
            }
          }
        }
        return _Section(title: 'Privacy', child: ListTile(title: const Text('Ad privacy choices'), onTap: () =>
          change(getIt<RewardGate>().privacyOptions)));
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionLabel(title, padding: const EdgeInsets.only(left: Space.x1, bottom: Space.x2)),
            child,
          ],
        ),
      );
}

/// Rounded card of rows separated by hairlines.
class _Group extends StatelessWidget {
  const _Group({required this.rows});
  final List<_Row> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(color: c.surface, borderRadius: Radii.lgR, border: Border.all(color: c.border)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) Divider(color: c.border, height: 1),
            r,
          ],
        ],
      ),
    );
  }
}

/// Label on the left; value, then a chevron when tappable.
class _Row extends StatelessWidget {
  const _Row({required this.label, this.value, this.onTap, this.trailing, this.subtitle, this.icon});
  final String label;
  final String? subtitle;
  final AppIcons? icon;
  final String? value;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.only(left: Space.x4, right: 14),
          child: Row(
            children: [
              if (icon != null) ...[
                AppIcon(icon!, size: 20, color: c.text),
                const SizedBox(width: Space.x3),
              ],
              Expanded(
                child: subtitle == null
                    ? Text(label, style: context.text.bodyLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w600))
                    : Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label, style: context.text.bodyLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Text(subtitle!, style: context.text.bodySmall?.copyWith(color: c.muted)),
                          ],
                        ),
                      ),
              ),
              if (value != null && value!.isNotEmpty)
                Text(value!, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: c.muted)),
              if (trailing != null) ...[
                const SizedBox(width: 6),
                trailing!,
              ] else if (onTap != null) ...[
                const SizedBox(width: 6),
                AppIcon(AppIcons.chevronRight, size: 16, color: c.muted),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Round 11c, section 0 and C2: the [FD-PERF] log and the four feature
/// switches for timing runs on the test phone. Never in a normal release
/// build ([PerfLog.available]). The log itself is off in the test build until
/// "Write logs" is turned on there.
/// The version line. Round 11c (section 0, C2): long-press for the test
/// panel (debug, profile and test builds only). R2-08 e: 7 taps for the
/// "Save detection test files" switch (every build; off by default).
class _VersionLabel extends StatefulWidget {
  const _VersionLabel({required this.version});

  final String version;

  @override
  State<_VersionLabel> createState() => _VersionLabelState();
}

class _VersionLabelState extends State<_VersionLabel> {
  int _taps = 0;
  DateTime _last = DateTime(0);

  void _tap() {
    final now = DateTime.now();
    _taps = now.difference(_last) < const Duration(seconds: 2) ? _taps + 1 : 1;
    _last = now;
    if (_taps < 7) return;
    _taps = 0;
    _DetectTestSheet.show(context);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: _tap,
    onLongPress: PerfLog.available ? () => _TestPanel.show(context) : null,
    child: Text(
      context.l10n.settingsVersion(widget.version),
      style: context.text.bodySmall?.copyWith(color: context.colors.muted),
    ),
  );
}

/// R2-08 e: the hidden "Save detection test files" switch.
class _DetectTestSheet extends StatefulWidget {
  const _DetectTestSheet();

  static Future<void> show(BuildContext context) => AppBottomSheet.show<void>(context, builder: (_) => const _DetectTestSheet());

  @override
  State<_DetectTestSheet> createState() => _DetectTestSheetState();
}

class _DetectTestSheetState extends State<_DetectTestSheet> {
  final PrefsService _prefs = getIt<PrefsService>();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AppBottomSheet(
      title: l.detectTestTitle,
      subtitle: l.detectTestBody,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile(
            title: Text(l.detectTestSwitch),
            value: _prefs.detectTestFiles,
            onChanged: (v) async {
              await _prefs.setDetectTestFiles(v);
              if (mounted) setState(() {});
            },
          ),
          // R2-13: the live outline's frames, as the detector sees them.
          SwitchListTile(
            title: Text(l.liveFrameSwitch),
            subtitle: Text(l.liveFrameSwitchBody),
            value: _prefs.saveLiveFrames,
            onChanged: (v) async {
              await _prefs.setSaveLiveFrames(v);
              if (mounted) setState(() {});
            },
          ),
          // v1.4 B22-4: the camera's originals, to tune Auto on.
          SwitchListTile(
            title: Text(l.saveOriginalsSwitch),
            subtitle: Text(l.saveOriginalsSwitchBody),
            value: _prefs.saveOriginals,
            onChanged: (v) async {
              await _prefs.setSaveOriginals(v);
              if (mounted) setState(() {});
            },
          ),
          // v1.4 B2-2: Flash Magic before Remote Config turns it on.
          SwitchListTile(
            title: Text(l.detectTestMagic),
            subtitle: Text(l.detectTestMagicSub),
            value: _prefs.flashMagicTest,
            onChanged: (v) async {
              await _prefs.setFlashMagicTest(v);
              if (mounted) setState(() {});
            },
          ),
          // v1.4 B2-1: the debug sample export (from R1).
          SwitchListTile(
            title: Text(l.detectTestLabels),
            subtitle: Text(l.detectTestLabelsSub),
            value: _prefs.saveLabelSamples,
            onChanged: (v) async {
              await _prefs.setSaveLabelSamples(v);
              if (mounted) setState(() {});
            },
          ),
        ],
      ),
    );
  }
}

class _TestPanel extends StatefulWidget {
  const _TestPanel();

  static Future<void> show(BuildContext context) => AppBottomSheet.show<void>(
        context,
        builder: (_) => const _TestPanel(),
      );

  @override
  State<_TestPanel> createState() => _TestPanelState();
}

class _TestPanelState extends State<_TestPanel> {
  void _set(void Function() change) {
    setState(change);
    PerfLog.mark('switches: ${DebugSwitches.describe()}');
    // The worker uses three of them; it gets the new values at once.
    getIt<IsolateRunner>().run(applyDebugSwitches, DebugSwitches.toMap()).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    Widget toggle(String label, bool value, void Function(bool) onChanged) =>
        SwitchListTile(title: Text(label), value: value, onChanged: (v) => _set(() => onChanged(v)));
    return AppBottomSheet(
      title: l.testPanelTitle,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Nothing is logged until this is on (test build).
          SwitchListTile(
            title: Text(l.testWriteLogs),
            subtitle: Text(l.testWriteLogsBody),
            value: PerfLog.on,
            onChanged: (v) {
              getIt<PrefsService>().setPerfLog(v).ignore();
              _set(() => PerfLog.on = v);
            },
          ),
          toggle(l.testLiveOutline, DebugSwitches.liveOutline, (v) => DebugSwitches.liveOutline = v),
          toggle(l.testBentPages, DebugSwitches.bentPages, (v) => DebugSwitches.bentPages = v),
          toggle(l.testFingers, DebugSwitches.fingers, (v) => DebugSwitches.fingers = v),
          toggle(l.testGrain, DebugSwitches.grain, (v) => DebugSwitches.grain = v),
          toggle(l.testFailPage2, DebugSwitches.failPage2, (v) => DebugSwitches.failPage2 = v),
          const SizedBox(height: Space.x2),
          SheetAction(
            label: l.testSharePerfLog,
            leading: const AppIcon(AppIcons.share),
            // Round 11h: the whole log and the last run's report, as files.
            onTap: PerfRunDialog.shareFiles,
          ),
          if (PerfLog.lastRun.value case final run?)
            SheetAction(
              label: l.testCopyLastRun,
              leading: const AppIcon(AppIcons.copy),
              onTap: () => PerfRunDialog.copy(context, run),
            ),
          SheetAction(
            label: l.testShareCrashLog,
            leading: const AppIcon(AppIcons.share),
            onTap: () async {
              final text = await DeviceProfile.crashLog();
              final perf = PerfLog.path;
              if (text == null || perf == null) return;
              final file = File('${File(perf).parent.path}/flashdox_crash_log.txt');
              await file.writeAsString(text);
              await getIt<ShareService>().shareFiles([file], subject: 'Flash Dox crash log', counts: false);
            },
          ),
          // v1.4 R3, V14-J: Play's rating dialog now ([FD-REVIEW] line).
          // It only appears in an app installed from Play.
          SheetAction(
            label: l.testReviewPrompt,
            leading: const AppIcon(AppIcons.star),
            onTap: () => ReviewPrompt.ask(getIt<PrefsService>()),
          ),
          SheetAction(
            label: l.testClearPerfLog,
            leading: const AppIcon(AppIcons.delete),
            onTap: () async {
              await PerfLog.clear();
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
  }
}
