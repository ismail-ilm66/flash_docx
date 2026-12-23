import 'dart:async';

import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/document_usecases.dart';
import 'package:flash_dox/features/documents/domain/usecases/watch_documents.dart';
import 'package:flash_dox/features/documents/presentation/cubit/home_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Watch extends Mock implements WatchDocuments {}

class _Delete extends Mock implements DeleteDocument {}

class _Rename extends Mock implements RenameDocument {}

class _Folder extends Mock implements SetDocumentFolder {}

/// v1.4 R3, V14-K: Home's list never stays stale.
void main() {
  ScanDocument doc(String id) => ScanDocument(
        id: id,
        title: id,
        mode: ScanMode.document,
        pages: const [],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

  test('refresh subscribes again and sees a row saved elsewhere', () async {
    final watch = _Watch();
    var rows = [doc('a')];
    when(() => watch(search: any(named: 'search'))).thenAnswer((_) => Stream.value(rows));
    final cubit = HomeCubit(watch, _Delete(), _Rename(), _Folder());
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.all.map((d) => d.id), ['a']);

    rows = [doc('a'), doc('pdf')];
    cubit.refresh();
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.all.map((d) => d.id), containsAll(['a', 'pdf']));
    await cubit.close();
  });

  test('a stream error subscribes again instead of ending the list', () async {
    final watch = _Watch();
    var calls = 0;
    when(() => watch(search: any(named: 'search'))).thenAnswer((_) {
      calls++;
      return calls == 1 ? Stream.error(StateError('file moving')) : Stream.value([doc('pdf')]);
    });
    final cubit = HomeCubit(watch, _Delete(), _Rename(), _Folder());
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.failure, isNotNull);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(calls, 2);
    expect(cubit.state.failure, isNull);
    expect(cubit.state.all.single.id, 'pdf');
    await cubit.close();
  });
}
