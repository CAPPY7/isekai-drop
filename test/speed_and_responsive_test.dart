import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isekaidrop/app.dart';
import 'package:isekaidrop/engine/core/engine.dart';
import 'package:isekaidrop/engine/core/identity.dart';
import 'package:isekaidrop/engine/core/trust_store.dart';
import 'package:isekaidrop/engine/transfer_engine.dart';
import 'package:isekaidrop/settings/settings_controller.dart';
import 'package:isekaidrop/ui/app_scope.dart';
import 'package:isekaidrop/ui/pairing_flow.dart' show showCodeCheckDialog;
import 'package:isekaidrop/ui/screens/transfer_screen.dart';
import 'package:isekaidrop/ui/theme/app_theme.dart';
import 'package:isekaidrop/ui/ui_env.dart';
import 'package:isekaidrop/ui/widgets/common.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

Future<IsekaiEngine> _makeEngine(Directory dir, String name) async {
  final trust = TrustStore(File(p.join(dir.path, '$name-trusted.json')));
  await trust.load();
  final history = HistoryStore(File(p.join(dir.path, '$name-history.json')));
  await history.load();
  final inbox = Directory(p.join(dir.path, '$name-inbox'));
  final e = IsekaiEngine(
    identity: Identity.generate(),
    trust: trust,
    deviceName: () => name,
    platformName: 'linux',
    tempDir: inbox,
    finalizer: directoryFinalizer(inbox),
    port: 0,
    bindAddress: InternetAddress.loopbackIPv4,
    enableDiscovery: false,
    history: history,
  );
  await e.start();
  return e;
}

void main() {
  group('Speed mode (Balanced vs Max Speed)', () {
    test('defaults to Balanced and persists Max Speed choice', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await SettingsController.migrate(prefs);
      final s = SettingsController(prefs);

      expect(s.speedMode, SettingsController.speedBalanced);
      expect(s.maxSpeed, isFalse);
      expect(TransferSpeedProfile.balanced.flowWindowBytes, 2 * 1024 * 1024);
      expect(
        TransferSpeedProfile.maxSpeed.flowWindowBytes,
        greaterThanOrEqualTo(16 * 1024 * 1024),
      );
      expect(
        TransferSpeedProfile.maxSpeed.laneStreams,
        greaterThan(TransferSpeedProfile.balanced.laneStreams),
      );

      await s.setSpeedMode(SettingsController.speedMax);
      expect(s.speedMode, SettingsController.speedMax);
      expect(s.maxSpeed, isTrue);

      final reloaded = SettingsController(prefs);
      expect(reloaded.speedMode, SettingsController.speedMax);
      expect(reloaded.maxSpeed, isTrue);
    });

    test(
      'Max Speed transfers a file over loopback with intact SHA-256',
      () async {
        final dir = await Directory.systemTemp.createTemp('isekai_maxspeed_');
        final a = await _makeEngine(dir, 'sender');
        final b = await _makeEngine(dir, 'receiver');
        addTearDown(() async {
          await a.stop();
          await b.stop();
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        });

        a.setMaxSpeedMode(true);
        b.setMaxSpeedMode(true);
        expect(a.maxSpeedMode, isTrue);
        expect(
          a.speedProfile.flowWindowBytes,
          TransferSpeedProfile.maxSpeed.flowWindowBytes,
        );

        b.debugAutoDecide = (_) async => true;
        final session = await a.beginPairing('127.0.0.1', b.listeningPort!);
        await session.confirm();

        final src = File(p.join(dir.path, 'fast.bin'));
        final rng = Random(42);
        final bytes = List<int>.generate(
          3 * 1024 * 1024 + 17,
          (_) => rng.nextInt(256),
        );
        await src.writeAsBytes(bytes);

        final job = await a.send(a.trustedDevices.single, [
          FileSendSource(src),
        ]);
        for (var i = 0; i < 1500 && job.isActive; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(job.state, JobState.completed, reason: job.message);
        final out = File(p.join(dir.path, 'receiver-inbox', 'fast.bin'));
        expect(out.existsSync(), isTrue);
        expect(
          sha256.convert(out.readAsBytesSync()).toString(),
          sha256.convert(bytes).toString(),
        );
      },
    );
  });

  group('Pluralization helper', () {
    test('formatCount uses singular for 1 and plural otherwise', () {
      expect(formatCount(0, 'file'), '0 files');
      expect(formatCount(1, 'file'), '1 file');
      expect(formatCount(2, 'file'), '2 files');
    });
  });

  group('Responsive layouts across 320, 390, 800, 1440', () {
    late Directory tmp;
    late IsekaiEngine engine;
    late SettingsController settings;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('isekai_resp_');
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await SettingsController.migrate(prefs);
      settings = SettingsController(prefs);
      engine = await _makeEngine(tmp, 'RespPhone');
    });

    tearDown(() async {
      await engine.stop();
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    for (final size in [
      const Size(320, 720),
      const Size(390, 844),
      const Size(800, 1024),
      const Size(900, 700),
      const Size(1440, 900),
    ]) {
      final label = '${size.width.toInt()}x${size.height.toInt()}';

      testWidgets('Send, History, Settings at $label', (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.reset);

        await t.pumpWidget(
          IsekaiDropApp(
            engine: engine,
            settings: settings,
            showOnboarding: false,
            animations: false,
            readPlatform: false,
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);

        if (size.width < 680) {
          expect(find.byType(NavigationBar), findsOneWidget);
          expect(find.byKey(const ValueKey('speed-mode-pill')), findsNothing);
        } else {
          expect(find.byType(NavigationBar), findsNothing);
          expect(find.byKey(const ValueKey('desktop-sidebar')), findsOneWidget);
        }

        await t.tap(find.text('History').last);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);

        await t.tap(find.text('Settings').last);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('Auto-accept from trusted devices'), findsOneWidget);
        expect(find.text('Require code check for new devices'), findsOneWidget);
        expect(find.text('Trusted devices'), findsOneWidget);
        expect(find.text('Transfer speed mode'), findsNothing);
      });

      testWidgets(
        'Incoming dialog Accept/Decline single-line & no overflow at $label',
        (t) async {
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1.0;
          addTearDown(t.view.reset);

          await t.pumpWidget(
            IsekaiDropApp(
              engine: engine,
              settings: settings,
              showOnboarding: false,
              animations: false,
              readPlatform: false,
            ),
          );
          await t.pumpAndSettle();

          final sentJob = await t.runAsync(() async {
            final sender = await _makeEngine(tmp, 'Pixel Phone');
            addTearDown(() async => sender.stop());
            engine.debugAutoDecide = (_) async => true;
            final pairS = await sender.beginPairing(
              '127.0.0.1',
              engine.listeningPort!,
            );
            await pairS.confirm();
            engine.debugAutoDecide = null;

            final f = File(p.join(tmp.path, 'vacation-photo.jpg'));
            await f.writeAsBytes(List<int>.filled(1024, 7));
            return sender.send(sender.trustedDevices.single, [
              FileSendSource(f),
            ]);
          });
          for (var i = 0; i < 100 && engine.pending.isEmpty; i++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await t.pump();
          }
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);

          expect(find.textContaining('1 file'), findsOneWidget);
          final decline = find.text('Decline');
          final accept = find.text('Accept');
          expect(decline, findsOneWidget);
          expect(accept, findsOneWidget);
          // Single-line check: text height must stay strictly below 2 lines.
          expect(t.getSize(decline).height, lessThan(30));
          expect(t.getSize(accept).height, lessThan(30));

          await t.tap(find.byKey(const ValueKey('request-decline')));
          await t.pumpAndSettle();
          for (var i = 0; i < 100 && sentJob!.isActive; i++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
          }
          expect(t.takeException(), isNull);
        },
      );

      testWidgets(
        'Pairing code dialog & Transfer screen no overflow at $label',
        (t) async {
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1.0;
          addTearDown(t.view.reset);

          final job = TransferJob(
            id: 'j1',
            direction: JobDirection.sending,
            peerName: 'Laptop',
            fileCount: 2,
            totalBytes: 10 * 1024 * 1024,
            fileNames: const ['one.pdf', 'two.pdf'],
          )..start();

          await t.pumpWidget(
            UiEnv(
              animations: false,
              readPlatform: false,
              child: AppScope(
                engine: engine,
                settings: settings,
                child: MaterialApp(
                  theme: AppTheme.dark(),
                  home: TransferScreen(job: job),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);

          final ctx = t.element(find.byType(TransferScreen));
          final fut = showCodeCheckDialog(ctx, 'Laptop', '1234 5678 9012 3456');
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          final cancelBtn = find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Cancel'),
          );
          final confirmBtn = find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Same code, send'),
          );
          expect(t.getSize(cancelBtn).height, lessThan(30));
          expect(t.getSize(confirmBtn).height, lessThan(30));
          await t.tap(cancelBtn);
          await t.pumpAndSettle();
          expect(await fut, isFalse);
        },
      );
    }
  });
}
