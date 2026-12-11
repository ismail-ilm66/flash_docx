import 'package:flash_dox/features/rewards/domain/reward_gate.dart';

class UnlockAllRewardGate implements RewardGate {
  @override
  Future<void> initialize() async {}

  @override
  Future<void> privacyOptions() async {}

  @override
  bool get hasVideo => false;

  @override
  void preload() {}

  @override
  Future<RewardResult> unlock(PremiumFeature feature) async => RewardResult.granted;
}
