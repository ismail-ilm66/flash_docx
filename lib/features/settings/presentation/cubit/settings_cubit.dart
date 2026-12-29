import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flash_dox/core/constants/app_info.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/document_usecases.dart';
import 'package:flash_dox/features/export/domain/entities/export_options.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';
import 'package:package_info_plus/package_info_plus.dart';

class SettingsState extends Equatable {
  const SettingsState({
    this.defaultFilter = FilterType.auto,
    this.defaultFormat = ExportFormat.pdf,
    this.defaultPageSize = PdfPageSize.auto,
    this.defaultQuality = ExportQuality.standard,
    this.shutterSound = true,
    this.autoRotate = true,
    this.magneticEdges = true,
    this.exportFooter = true,
    this.storageBytes,
    this.version = '',
    this.clearing = false,
  });

  final FilterType defaultFilter;
  final ExportFormat defaultFormat;
  final PdfPageSize defaultPageSize;
  final ExportQuality defaultQuality;
  final bool shutterSound;

  /// v1.4 B21-1: "Auto-rotate pages".
  final bool autoRotate;
  final bool magneticEdges;

  /// "Add Flash Dox footer to pages" (round 10, P1-6).
  final bool exportFooter;
  final int? storageBytes;
  final String version;
  final bool clearing;

  SettingsState copyWith({
    FilterType? defaultFilter,
    ExportFormat? defaultFormat,
    PdfPageSize? defaultPageSize,
    ExportQuality? defaultQuality,
    bool? shutterSound,
    bool? autoRotate,
    bool? magneticEdges,
    bool? exportFooter,
    int? storageBytes,
    String? version,
    bool? clearing,
  }) =>
      SettingsState(
        defaultFilter: defaultFilter ?? this.defaultFilter,
        defaultFormat: defaultFormat ?? this.defaultFormat,
        defaultPageSize: defaultPageSize ?? this.defaultPageSize,
        defaultQuality: defaultQuality ?? this.defaultQuality,
        shutterSound: shutterSound ?? this.shutterSound,
        autoRotate: autoRotate ?? this.autoRotate,
        magneticEdges: magneticEdges ?? this.magneticEdges,
        exportFooter: exportFooter ?? this.exportFooter,
        storageBytes: storageBytes ?? this.storageBytes,
        version: version ?? this.version,
        clearing: clearing ?? this.clearing,
      );

  @override
  List<Object?> get props =>
      [defaultFilter, defaultFormat, defaultPageSize, defaultQuality, shutterSound, autoRotate, magneticEdges, exportFooter, storageBytes, version, clearing];
}

@injectable
class SettingsCubit extends Cubit<SettingsState> {
  SettingsCubit(this._prefs, this._files, this._storage) : super(_read(_prefs)) {
    unawaited(refreshStorage());
    unawaited(_loadVersion());
  }

  final PrefsService _prefs;
  final FileStore _files;
  final GetStorageUsed _storage;

  static T _enum<T extends Enum>(List<T> values, String? name, T fallback) =>
      values.where((v) => v.name == name).firstOrNull ?? fallback;

  static SettingsState _read(PrefsService p) => SettingsState(
        defaultFilter: _enum(FilterType.values, p.defaultFilter, FilterType.auto),
        defaultFormat: _enum(ExportFormat.values, p.defaultExportFormat, ExportFormat.pdf),
        defaultPageSize: _enum(PdfPageSize.values, p.defaultPageSize, PdfPageSize.auto),
        defaultQuality: _enum(ExportQuality.values, p.defaultQuality, ExportQuality.standard),
        shutterSound: p.shutterSound,
        autoRotate: p.autoRotatePages,
        exportFooter: p.exportFooter,
        magneticEdges: p.magneticEdges,
      );

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final label = AppInfo.buildLabel.isEmpty ? '' : ' · ${AppInfo.buildLabel}';
      emit(state.copyWith(version: '${info.version} (${info.buildNumber}$label)'));
    } catch (_) {}
  }

  Future<void> refreshStorage() async {
    final r = await _storage();
    emit(state.copyWith(storageBytes: r.getOrElse((_) => 0)));
  }

  Future<void> setDefaultFilter(FilterType f) async {
    emit(state.copyWith(defaultFilter: f));
    await _prefs.setDefaultFilter(f.name);
  }

  Future<void> setDefaultFormat(ExportFormat f) async {
    emit(state.copyWith(defaultFormat: f));
    await _prefs.setDefaultExportFormat(f.name);
  }

  Future<void> setDefaultPageSize(PdfPageSize s) async {
    emit(state.copyWith(defaultPageSize: s));
    await _prefs.setDefaultPageSize(s.name);
  }

  Future<void> setDefaultQuality(ExportQuality q) async {
    emit(state.copyWith(defaultQuality: q));
    await _prefs.setDefaultQuality(q.name);
  }

  Future<void> setExportFooter(bool on) async {
    emit(state.copyWith(exportFooter: on));
    await _prefs.setExportFooter(on);
  }

  Future<void> setAutoRotate(bool on) async {
    emit(state.copyWith(autoRotate: on));
    await _prefs.setAutoRotatePages(on);
  }

  Future<void> setShutterSound(bool on) async {
    emit(state.copyWith(shutterSound: on));
    await _prefs.setShutterSound(on);
  }

  Future<void> setMagneticEdges(bool on) async {
    emit(state.copyWith(magneticEdges: on));
    await _prefs.setMagneticEdges(on);
  }

  Future<void> clearTemp() async {
    emit(state.copyWith(clearing: true));
    try {
      await _files.clearCaches();
    } finally {
      emit(state.copyWith(clearing: false));
      await refreshStorage();
    }
  }
}
