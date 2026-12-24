import 'dart:io';

import 'package:drift/native.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/features/documents/data/db/app_database.dart';
import 'package:flash_dox/features/documents/data/db/db_sync.dart';
import 'package:flash_dox/features/documents/data/repositories/document_repository_impl.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/document_usecases.dart';
import 'package:flash_dox/features/documents/domain/usecases/watch_documents.dart';
import 'package:flash_dox/features/documents/presentation/cubit/home_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Files extends Mock implements FileStore {}

class _Delete extends Mock implements DeleteDocument {}

class _Rename extends Mock implements RenameDocument {}

class _Folder extends Mock implements SetDocumentFolder {}

/// v1.4 B11-1: a second copy of the app ("Open with" from WhatsApp) has its
/// own connection to the same database file.
void main() {
  late Directory tmp;
  late AppDatabase main;
  late AppDatabase openWith;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('db_sync');
    final file = File('${tmp.path}/flashdox.sqlite');
    main = AppDatabase.test(NativeDatabase(file));
    openWith = AppDatabase.test(NativeDatabase(file));
    await main.customSelect('SELECT 1').get();
  });

  tearDown(() async {
    await main.close();
    await openWith.close();
    await tmp.delete(recursive: true);
  });

  Future<void> saveElsewhere(String id) => openWith.into(openWith.documents).insert(
        DocumentsCompanion.insert(
          id: id,
          title: id,
          mode: ScanMode.document,
          createdAt: DateTime(2026, 12, 24),
          updatedAt: DateTime(2026, 12, 24, 10, int.parse(id.substring(3))),
        ),
      );

  test('refresh shows a document saved through another connection', () async {
    final cubit = HomeCubit(WatchDocuments(DocumentRepositoryImpl(main, _Files())), _Delete(), _Rename(), _Folder());
    await pumpEventQueue();
    expect(cubit.state.all, isEmpty);
    await saveElsewhere('pdf1');
    await pumpEventQueue();
    cubit.refresh();
    await pumpEventQueue();
    expect(cubit.state.all.map((d) => d.id), ['pdf1']);
    await cubit.close();
  });

  test('linked copies: a save in the "Open with" copy reaches Home at once, five in a row, newest first', () async {
    final a = DbSync(main);
    final b = DbSync(openWith);
    addTearDown(a.stop);
    addTearDown(b.stop);
    await a.start(engine: 'main');
    await b.start(engine: 'openwith');
    final cubit = HomeCubit(WatchDocuments(DocumentRepositoryImpl(main, _Files())), _Delete(), _Rename(), _Folder());
    await pumpEventQueue();
    for (var i = 1; i <= 5; i++) {
      await saveElsewhere('pdf$i');
      // A message hop between the copies, then drift's query.
      for (var n = 0; n < 5 && cubit.state.all.length < i; n++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(cubit.state.all.length, i, reason: 'save $i shows without a refresh');
    }
    expect(cubit.state.all.map((d) => d.id), ['pdf5', 'pdf4', 'pdf3', 'pdf2', 'pdf1']);
    await cubit.close();
  });

  test('a copy that is gone frees its slot', () async {
    final gone = DbSync(openWith);
    await gone.start(engine: 'openwith');
    await gone.stop();
    final a = DbSync(main);
    addTearDown(a.stop);
    await a.start(engine: 'main');
  });
}
