import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/core/services/review_prompt.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v1.4 R3, V14-J: when Play's rating dialog is asked for.
void main() {
  late PrefsService prefs;
  final now = DateTime(2027, 1, 10);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = PrefsService(await SharedPreferences.getInstance());
    ReviewPrompt.request = () async {};
  });

  bool due({bool error = false, DateTime? at}) => ReviewPrompt.due(prefs, afterShares: 2, now: at ?? now, sessionError: error);

  test('after the 2nd successful share, never on the first app open', () async {
    await prefs.addAppOpen();
    await prefs.addShareSuccess();
    await prefs.addShareSuccess();
    expect(due(), isFalse, reason: 'first app open');
    await prefs.addAppOpen();
    expect(due(), isTrue);
    expect(due(error: true), isFalse, reason: 'a session with an error');
  });

  test('one share is not enough', () async {
    await prefs.addAppOpen();
    await prefs.addAppOpen();
    await prefs.addShareSuccess();
    expect(due(), isFalse);
  });

  test('then 30 days and a new share; never more than 3 times', () async {
    await prefs.addAppOpen();
    await prefs.addAppOpen();
    await prefs.addShareSuccess();
    await prefs.addShareSuccess();
    await ReviewPrompt.ask(prefs);
    expect(prefs.reviewAskedCount, 1);
    final asked = prefs.reviewLastAsked!;
    expect(due(at: asked.add(const Duration(days: 31))), isFalse, reason: 'no share since');
    await prefs.addShareSuccess();
    expect(due(at: asked.add(const Duration(days: 29))), isFalse, reason: 'within 30 days');
    expect(due(at: asked.add(const Duration(days: 31))), isTrue);
    await ReviewPrompt.ask(prefs);
    await prefs.addShareSuccess();
    await ReviewPrompt.ask(prefs);
    await prefs.addShareSuccess();
    expect(prefs.reviewAskedCount, 3);
    expect(due(at: DateTime.now().add(const Duration(days: 400))), isFalse, reason: 'stops for good after 3');
  });
}
