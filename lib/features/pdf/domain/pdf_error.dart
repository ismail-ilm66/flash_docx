/// Update 2, U2-03: why a PDF job failed. The messages are plain words
/// (`pdfErrorMessage`); the codes come from the Kotlin engine.
enum PdfError {
  damaged,
  password,
  notPdf,
  noSpace,
  tooLarge,

  /// Remove password on a file that opens without one.
  notLocked,
  cancelled;

  static PdfError fromCode(String? code) => PdfError.values.where((e) => e.name == code).firstOrNull ?? PdfError.damaged;
}

/// A PDF job's failure, carried by the engine's futures.
class PdfException implements Exception {
  const PdfException(this.error, [this.detail]);

  final PdfError error;
  final String? detail;

  @override
  String toString() => 'PdfException(${error.name}${detail == null ? '' : ': $detail'})';
}
