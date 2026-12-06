import 'package:flutter/widgets.dart';

import 'settings_store.dart';

/// Makes the [SettingsStore] reachable from any screen; dependents rebuild
/// when a setting changes.
class SettingsScope extends InheritedNotifier<SettingsStore> {
  const SettingsScope({
    super.key,
    required SettingsStore store,
    required super.child,
  }) : super(notifier: store);

  static SettingsStore? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<SettingsScope>()
      ?.notifier;
}
