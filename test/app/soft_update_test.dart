import 'package:flash_dox/app/soft_update.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_update/in_app_update.dart';

void main() {
  final now = DateTime(2026, 12, 20, 12);

  bool due({
    bool enabled = true,
    UpdateAvailability availability = UpdateAvailability.updateAvailable,
    bool flexible = true,
    int? available = 14,
    int? laterCode,
    DateTime? laterAt,
  }) =>
      softUpdateDue(
        enabled: enabled,
        availability: availability,
        flexibleAllowed: flexible,
        availableCode: available,
        laterCode: laterCode,
        laterAt: laterAt,
        now: now,
      );

  test('offered when Play has a flexible update and it was never put off', () {
    expect(due(), isTrue);
  });

  test('not offered: switched off, no update, or no flexible update', () {
    expect(due(enabled: false), isFalse);
    expect(due(availability: UpdateAvailability.updateNotAvailable), isFalse);
    expect(due(availability: UpdateAvailability.developerTriggeredUpdateInProgress), isFalse);
    expect(due(flexible: false), isFalse);
  });

  test('Later hides it for 3 days for the same version; a newer version comes at once', () {
    expect(due(laterCode: 14, laterAt: now.subtract(const Duration(days: 1))), isFalse);
    expect(due(laterCode: 14, laterAt: now.subtract(const Duration(days: 3))), isTrue);
    expect(due(available: 15, laterCode: 14, laterAt: now.subtract(const Duration(hours: 1))), isTrue);
  });
}
