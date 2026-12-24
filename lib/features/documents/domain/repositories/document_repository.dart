import 'package:flash_dox/core/error/failures.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:fpdart/fpdart.dart';

abstract interface class DocumentRepository {
  Stream<List<ScanDocument>> watchAll({String? search});
  Stream<ScanDocument?> watch(String id);

  /// v1.4 B11-1: every open list reads the database again (a write made
  /// through another connection, or a refresh the user asked for).
  void refreshAll();
  Future<Either<Failure, ScanDocument>> get(String id);
  Future<Either<Failure, ScanDocument>> create({
    required ScanMode mode,
    required List<ScanPage> pages,
    String? title,
    bool magic = false,
  });
  /// Update 2, U2-02: [filePath] (a PDF) into the library as a new
  /// document titled [title] (" (2)" etc. when taken); the file is copied
  /// (or moved, [move]) into the document's folder. R2-09: [onTimings]
  /// gets how long the file and the row took.
  Future<Either<Failure, ScanDocument>> createPdf({
    required String filePath,
    required String title,
    required PdfFileInfo info,
    DocFolder? folder,
    bool move = false,
    void Function(int moveMs, int dbMs)? onTimings,
  });

  Future<Either<Failure, Unit>> rename(String id, String title);

  /// Moves a document to a Home folder (feature 3).
  Future<Either<Failure, Unit>> setFolder(String id, DocFolder folder);

  /// v1.4 B2-2: the document's Flash Magic mark (cleared when it is edited).
  Future<Either<Failure, Unit>> setMagic(String id, {required bool magic});

  /// Stores (or clears) the smart-name suggestion. Doesn't touch updatedAt:
  /// a background suggestion mustn't reorder Home.
  Future<Either<Failure, Unit>> setSuggestion(String id, NameSuggestion? suggestion);
  Future<Either<Failure, Unit>> addPages(String id, List<ScanPage> pages);
  Future<Either<Failure, Unit>> reorder(String id, List<String> pageIds);

  /// Round 11, P0-13: moves pages (in this order) to the end of another
  /// document, or of a new one of the same kind when [toDocumentId] is
  /// null. A document left without pages is deleted. Returns the target's
  /// id.
  Future<Either<Failure, String>> movePages(List<String> pageIds, {String? toDocumentId});
  Future<Either<Failure, Unit>> updatePage(ScanPage page);

  /// Round 11h, P0-34: only the viewer caches of [page] (display image and
  /// thumbnail), and only while the stored page still has [page]'s
  /// original and edits; a newer edit is never overwritten. The document's
  /// "updated" time is left alone. Right(false) when nothing was written.
  Future<Either<Failure, bool>> setPageCaches(ScanPage page);
  Future<Either<Failure, Unit>> updatePages(List<ScanPage> pages);
  Future<Either<Failure, Unit>> deletePage(String pageId);
  Future<Either<Failure, Unit>> delete(String id);
  Future<Either<Failure, Unit>> logActivity(String id, ActivityType type);
  Future<Either<Failure, int>> storageUsedBytes();
}
