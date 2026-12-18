import 'package:flutter/foundation.dart';

import '../engine/pick_result.dart';

/// Bottom-bar tabs, in order. Send and Connect are screens, not tabs:
/// Nearby opens Send, Devices opens Connect.
abstract final class ShellTab {
  static const home = 0;
  static const nearby = 0;
  static const history = 1;
  static const devices = 2;
  static const settings = 3;

  /// Opens the send screen (not a bottom-bar slot).
  static const send = 4;

  /// Opens pairing / QR (not a bottom-bar slot).
  static const connect = 5;
}

/// A screen pushed over the shell (e.g. "Send more" after a transfer)
/// sets this; the shell switches to that tab and clears it.
final ValueNotifier<int?> shellTabRequest = ValueNotifier<int?>(null);

/// Set just before opening Send, so that screen picks this device.
final ValueNotifier<String?> pendingSendTarget = ValueNotifier<String?>(null);

/// D1: files shared from another app, waiting for the Send screen.
final ValueNotifier<PickResult?> sharedFilesInbox = ValueNotifier<PickResult?>(
  null,
);

/// D1: hands shared files to the Send screen and opens the Send tab.
void deliverShared(PickResult r, {ValueNotifier<PickResult?>? inbox}) {
  if (r.files.isEmpty && r.skipped.total == 0) return;
  (inbox ?? sharedFilesInbox).value = r;
  shellTabRequest.value = ShellTab.send;
}
