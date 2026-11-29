// F3 (0.12.2): PROTOCOL.md lists what is built, and documents text
// messages (E1), the confirm-before-send step (C2) and the pairing
// cooldown / blocked devices (A3).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isekaidrop/engine/core/engine.dart';
import 'package:isekaidrop/engine/core/text_message.dart';

void main() {
  final doc = File('docs/PROTOCOL.md').readAsStringSync();
  test('F3: no "Not yet (later phases)" list and no outdated limits', () {
    expect(doc, isNot(contains('Not yet (later phases)')));
    expect(doc, isNot(contains('idle timeout is 6 hours')));
    expect(doc, isNot(contains('there is no resume after closing')));
    expect(doc, isNot(contains('waits up to 2 minutes')));
  });
  test('F3: the three sections exist', () {
    expect(doc, contains('## Text messages'));
    expect(doc, contains('## Confirm before send'));
    expect(doc, contains('## Pairing limits: cooldown and blocked devices'));
  });
  test('F3: numbers in the doc match the code', () {
    expect(doc, contains('${kPairHelloWait.inSeconds} s'));
    expect(doc, contains('${kPairCooldown.inSeconds} s'));
    expect(doc, contains('$kMaxPairHelloWaits'));
    expect(doc, contains('$kMaxTextBytes bytes'));
    for (final w in [
      '"cooldown"',
      '"busy"',
      '"declined"',
      'blocked_devices.json',
      'text_ok',
      'unknown_message',
      'Same code, send',
    ]) {
      expect(doc, contains(w));
    }
  });
}
