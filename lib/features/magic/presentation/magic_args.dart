import 'package:flash_dox/features/documents/domain/entities/entities.dart';

/// v1.4 B2-2: what the camera hands the magic screen at "Magic ›".
class MagicArgs {
  const MagicArgs({
    required this.pages,
    required this.pending,
    required this.mode,
    this.documentId,
    this.readyAtTap = 0,
  });

  /// Pages already prepared (models, crop, Auto look), in scan order.
  final List<ScanPage> pages;

  /// Pages still being prepared (null: the picture couldn't be read).
  final List<({int order, Future<ScanPage?> page})> pending;

  final ScanMode mode;

  /// Pages added to this document ("+" on a Magic document's viewer).
  final String? documentId;

  /// Pictures already prepared when "Magic ›" was tapped (`[FD-PERF]`).
  final int readyAtTap;
}
