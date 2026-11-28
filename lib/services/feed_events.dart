import 'package:flutter/foundation.dart';

/// An in-process "the feed may have changed" signal.
///
/// It carries no data and talks to no network: a listener is expected to
/// re-read its own source and update only if something actually differs.
///
/// Three surfaces share it so they cannot drift apart:
/// * `HomePage` (the bell badge),
/// * `AssignmentsPage` (the list),
/// * the teacher upload screen, which knows a new assignment now exists.
///
/// Foreground push delivery and the app returning to the foreground bump it as
/// well, which is what makes the badge update without a pull-to-refresh.
class FeedEvents {
  FeedEvents._();

  /// Incremented once per event. Listeners read the notification, not the
  /// number; it exists so a plain [ValueNotifier] can carry the signal.
  static final ValueNotifier<int> assignmentsChanged = ValueNotifier<int>(0);

  /// Tell every listener that assignments and/or notifications may be stale.
  static void notifyChanged() => assignmentsChanged.value++;
}
