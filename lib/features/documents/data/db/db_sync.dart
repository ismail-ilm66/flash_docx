import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:drift/drift.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/features/documents/data/db/app_database.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

/// v1.4 B11-1: a PDF opened from WhatsApp ("Open with") runs in a second
/// copy of the app (its own MainActivity and FlutterEngine) with its own
/// connection to the same database file, and drift's `watch()` only hears
/// writes made through its own connection. Each copy registers a port with
/// the process-wide [IsolateNameServer]; every write is announced to the
/// other copies, which re-run their queries ([AppDatabase.notifyUpdates]).
///
/// One connection shared by every engine (drift's `shareAcrossIsolates`)
/// was not used: drift says it doesn't work across engines, and the shared
/// database isolate would belong to whichever copy opened it first, so
/// closing WhatsApp's copy could take the main app's database with it.
@lazySingleton
class DbSync {
  DbSync(this._db);

  final AppDatabase _db;

  static const _slots = 8;
  static String _slot(int i) => 'fd_db_$i';

  final _inbox = ReceivePort();
  int? _mine;
  StreamSubscription<Set<TableUpdate>>? _local;

  /// Refreshes made for another copy, as drift will report them (its
  /// update rules applied), so they aren't announced back.
  final List<Set<String>> _echoes = [];

  /// Joins the other copies running now. [engine] is `main` or `openwith`.
  Future<void> start({required String engine}) async {
    if (_mine != null) return;
    _inbox.listen(_onMessage);
    final peers = await _sweep();
    for (var i = 0; i < _slots; i++) {
      if (IsolateNameServer.registerPortWithName(_inbox.sendPort, _slot(i))) {
        _mine = i;
        break;
      }
    }
    _local = _db.tableUpdates().listen(_announce);
    PerfLog.tagged('DB', {'engine': engine, 'connect': 'own', 'synced_with': peers, 'slot': _mine ?? 'none'});
  }

  /// Drops the slots of copies that are gone (an engine closed without
  /// unregistering); returns how many copies answered.
  Future<int> _sweep() async {
    final alive = await Future.wait([
      for (var i = 0; i < _slots; i++)
        if (IsolateNameServer.lookupPortByName(_slot(i)) case final port?)
          _ping(port).then((ok) {
            if (!ok) IsolateNameServer.removePortNameMapping(_slot(i));
            return ok;
          }),
    ]);
    return alive.where((ok) => ok).length;
  }

  static Future<bool> _ping(SendPort port) async {
    final reply = ReceivePort();
    try {
      port.send(['ping', reply.sendPort]);
      await reply.first.timeout(const Duration(milliseconds: 500));
      return true;
    } on TimeoutException {
      return false;
    } finally {
      reply.close();
    }
  }

  void _onMessage(Object? m) {
    if (m case ['ping', final SendPort reply]) {
      reply.send('pong');
    } else if (m case ['tables', final List<Object?> names]) {
      final updates = {for (final t in names.whereType<String>()) TableUpdate(t)};
      _echoes.add(_names(_db.streamUpdateRules.apply(updates)));
      _db.notifyUpdates(updates);
    }
  }

  static Set<String> _names(Iterable<TableUpdate> updates) => {for (final u in updates) u.table};

  void _announce(Set<TableUpdate> updates) {
    final tables = _names(updates);
    final echo = _echoes.indexWhere((e) => setEquals(e, tables));
    if (echo >= 0) {
      _echoes.removeAt(echo);
      return;
    }
    final message = ['tables', tables.toList()];
    for (var i = 0; i < _slots; i++) {
      if (i == _mine) continue;
      IsolateNameServer.lookupPortByName(_slot(i))?.send(message);
    }
  }

  @visibleForTesting
  Future<void> stop() async {
    await _local?.cancel();
    if (_mine case final i?) IsolateNameServer.removePortNameMapping(_slot(i));
    _mine = null;
    _inbox.close();
  }
}
