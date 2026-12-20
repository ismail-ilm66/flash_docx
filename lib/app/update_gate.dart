import 'dart:async';

import 'package:flash_dox/app/router/app_router.dart';
import 'package:flash_dox/app/router/routes.dart';
import 'package:flash_dox/app/soft_update.dart';
import 'package:flash_dox/core/constants/app_info.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:url_launcher/url_launcher.dart';

/// Keep the navigation tree mounted while Google Play or the store is open.
class UpdateGate extends StatefulWidget {
  const UpdateGate({required this.router, required this.child, super.key});
  final GoRouter router;
  final Widget child;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> with WidgetsBindingObserver {
  final FirebaseServices services = FirebaseServices.instance;
  bool _blocked = false;
  bool _working = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    services.addListener(_schedule);
    widget.router.routerDelegate.addListener(_schedule);
    _schedule();
  }

  void _schedule() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final path = widget.router.routerDelegate.currentConfiguration.uri.path;
      final safe =
          path == Routes.splash ||
          (path == Routes.home &&
              !(rootNavigatorKey.currentState?.canPop() ?? false));
      final blocked = services.updateRequired && (_blocked || safe);
      if (blocked != _blocked) setState(() => _blocked = blocked);
      // The optional update: on Home, a few seconds after it settles.
      if (!blocked && path == Routes.home && safe) {
        Future<void>.delayed(const Duration(seconds: 4), () => SoftUpdate.offerOnce(_onHome)).ignore();
      }
      if (blocked && services.updateInProgress && !_working && !_failed) {
        unawaited(_update());
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Home is on screen with nothing over it.
  bool _onHome() {
    if (!mounted || _blocked) return false;
    final path = widget.router.routerDelegate.currentConfiguration.uri.path;
    return path == Routes.home && !(rootNavigatorKey.currentState?.canPop() ?? true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) services.refresh().ignore();
  }

  Future<void> _update() async {
    if (_working) return;
    setState(() {
      _working = true;
      _failed = false;
    });
    try {
      await services.refresh();
      if (!services.updateRequired) return;
      if (services.immediateAllowed) {
        final result = await InAppUpdate.performImmediateUpdate();
        if (result != AppUpdateResult.success && mounted) {
          setState(() => _failed = true);
        }
      } else {
        await _store();
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _store() async {
    try {
      if (await launchUrl(
        Uri.parse(AppInfo.playStoreUrl),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {}
    if (mounted) setState(() => _failed = true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    services.removeListener(_schedule);
    widget.router.routerDelegate.removeListener(_schedule);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Offstage(
        offstage: _blocked,
        child: ExcludeFocus(excluding: _blocked, child: widget.child),
      ),
      if (_blocked)
        Positioned.fill(
          child: Scaffold(
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Update Flash Dox',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Install the available update to continue using your scanner.',
                      ),
                      if (_failed)
                        const Text(
                          'Update incomplete. Try again or open Google Play.',
                        ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _working ? null : _update,
                        child: const Text('Update now'),
                      ),
                      TextButton(
                        onPressed: _working ? null : services.refresh,
                        child: const Text('Check again'),
                      ),
                      TextButton(
                        onPressed: _working ? null : _store,
                        child: const Text('Open Google Play'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
