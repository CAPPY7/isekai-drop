import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../engine/platform_engine.dart'
    show askNotificationPermission, setKeepScreenOn, takeSharedFiles;
import '../engine/pick_result.dart';

import '../engine/transfer_engine.dart';
import '../engine/core/safe_files.dart';
import 'app_scope.dart';
import 'notification_ask.dart';
import 'received_text.dart';
import 'ui_env.dart';
import 'shell_nav.dart';
import 'screens/connect_screen.dart';
import 'screens/devices_screen.dart';
import 'screens/transfer_screen.dart';
import 'screens/files_screen.dart';
import 'screens/history_screen.dart';
import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/trusted_screen.dart';
import 'theme/design_tokens.dart';
import 'widgets/wifi_band.dart';

class _Dest {
  const _Dest(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const _dests = [
  _Dest('Nearby', Icons.radar_outlined, Icons.radar),
  _Dest('History', Icons.schedule_outlined, Icons.schedule),
  _Dest('Devices', Icons.smartphone_outlined, Icons.smartphone),
  _Dest('Settings', Icons.menu_outlined, Icons.menu),
];

/// Main frame. Phone/tablet: bottom bar. Desktop: side rail (separate layout).
class AppShell extends StatefulWidget {
  const AppShell({super.key, this.takeShared = takeSharedFiles});

  /// D1: files shared from another app (Android; tests pass a fake).
  final Future<PickResult> Function() takeShared;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int _index = 0;
  bool _desktop = false;
  TransferEngine? _engine;
  PendingRequest? _showing;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final e = AppScope.of(context).engine;
    if (e != _engine) {
      _engine?.removeListener(_onEngine);
      _engine = e..addListener(_onEngine);
      WidgetsBinding.instance.addPostFrameCallback((_) => _onEngine());
    }
  }

  @override
  void initState() {
    super.initState();
    shellTabRequest.addListener(_onTabRequest);
    WidgetsBinding.instance.addObserver(this);
    _checkShared();
  }

  /// D1: Android hands over shared files when the app starts or comes
  /// back (Share > Isekai Drop while it was open).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkShared();
  }

  void _checkShared() {
    widget.takeShared().then((r) {
      if (mounted) deliverShared(r);
    }, onError: (Object e) => _engine?.recordException('take_shared', e));
  }

  void _onTabRequest() {
    final i = shellTabRequest.value;
    if (i == null || !mounted) return;
    shellTabRequest.value = null;
    if (i == ShellTab.send && _desktop) {
      _go(ShellTab.home);
    } else {
      _go(i);
    }
  }

  @override
  void dispose() {
    shellTabRequest.removeListener(_onTabRequest);
    WidgetsBinding.instance.removeObserver(this);
    _engine?.removeListener(_onEngine);
    super.dispose();
  }

  /// Shows approval dialogs for incoming pairing and transfer requests.
  bool _screenOn = false;

  void _onEngine() {
    if (!mounted) return;
    final active = _engine!.jobs.any((j) => j.isActive);
    if (active != _screenOn) {
      _screenOn = active;
      unawaited(setKeepScreenOn(active));
      if (active) _askNotifications();
    }
    if (_showing != null) return;
    PendingRequest? next;
    for (final r in _engine!.pending) {
      if (!r.decided) {
        next = r;
        break;
      }
    }
    if (next == null) return;
    _showing = next;
    final req = next;
    unawaited(
      _ask(req).whenComplete(() {
        _showing = null;
        if (mounted) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _onEngine());
        }
      }),
    );
  }

  /// One-tap "pair and send": the files arrive right after the pairing
  /// was accepted, without a second question. Open their progress screen.
  Future<void> _openIncoming(Set<String> before, PendingRequest r) async {
    final nav = Navigator.of(context);
    for (var i = 0; i < 40 && mounted; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      for (final j in _engine?.jobs ?? const <TransferJob>[]) {
        if (!before.contains(j.id) &&
            j.direction == JobDirection.receiving &&
            j.peerName == r.peerName) {
          if (mounted) {
            unawaited(
              nav.push(
                MaterialPageRoute<void>(builder: (_) => TransferScreen(job: j)),
              ),
            );
          }
          return;
        }
      }
    }
  }

  Future<void> _ask(PendingRequest r) async {
    final pairing = r.kind == RequestKind.pairing;
    final isText = r.kind == RequestKind.text;
    final nav = Navigator.of(context);
    BuildContext? dialogCtx;
    var open = true;
    // Audit #7: close the dialog when the request ends without an answer
    // here (timeout, or the other device gave up).
    unawaited(
      r.decision.then((_) {
        final c = dialogCtx;
        if (open && c != null && c.mounted) Navigator.of(c).pop();
      }),
    );
    final answer = await showDialog<Object>(
      context: context,
      barrierDismissible: false,
      builder: (c) {
        dialogCtx = c;
        var codesMatch = r.qrVerified;
        return StatefulBuilder(
          builder: (c, set) {
            final risky = r.fileNames.where(isRiskyFileName).toList();
            final canAccept = !pairing || r.qrVerified || codesMatch;
            return AlertDialog(
              title: Text(
                pairing
                    ? 'Accept ${r.peerName}?'
                    : isText
                    ? '${r.peerName} wants to send you a text'
                    : '${r.peerName} wants to send you files',
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: isText
                      ? [
                          Text(
                            'A short text (${r.textBody?.characters.length ?? 0} '
                            'characters) from ${platformLabel(r.peerPlatform)} '
                            'device "${r.peerName}". It is shown after you accept.',
                          ),
                        ]
                      : pairing
                      ? [
                          const Text(
                            'INCOMING',
                            style: TextStyle(
                              letterSpacing: 1.4,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            r.offerCount > 0
                                ? '${platformLabel(r.peerPlatform)} device "${r.peerName}" wants to send you '
                                      '${r.offerCount} file(s), ${formatBytes(r.totalBytes)}.'
                                : '${platformLabel(r.peerPlatform)} device "${r.peerName}" wants to connect.',
                          ),
                          for (final n in r.fileNames.take(3))
                            Text('- $n', overflow: TextOverflow.ellipsis),
                          const SizedBox(height: IdSpacing.sm),
                          const Text(
                            'Accept to pair: both devices remember each other, so '
                            'next time files go straight to the usual question. '
                            'If you did not start this, tap Decline.',
                          ),
                          if (r.replacesName != null) ...[
                            const SizedBox(height: IdSpacing.sm),
                            Text(
                              'You paired a device named "${r.replacesName}" before, '
                              'with a different key. This is probably that device after '
                              'Isekai Drop was reinstalled or reset on it. Accept only '
                              'if that is true; accepting replaces the old pairing.',
                              key: const ValueKey('pair-replaces'),
                              style: TextStyle(
                                color: idStatus(context).warning,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                          if (r.keyChanged) ...[
                            const SizedBox(height: IdSpacing.sm),
                            Text(
                              'WARNING: a device with this id was paired before with a DIFFERENT key. '
                              'Accept only if you reinstalled or reset Isekai Drop on it. '
                              'Accepting replaces the old key.',
                              style: TextStyle(
                                color: idStatus(context).danger,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                          const SizedBox(height: IdSpacing.md),
                          if (r.qrVerified)
                            const Text(
                              'This device scanned your QR code, so the keys already match.',
                            )
                          else ...[
                            Text(
                              'Required: the other screen must show this same code',
                              style: Theme.of(c).textTheme.bodySmall,
                            ),
                            SelectableText(
                              r.code ?? '',
                              style: const TextStyle(
                                fontFamily: IdFonts.display,
                                fontWeight: FontWeight.w700,
                                fontSize: 22,
                                letterSpacing: 2,
                              ),
                            ),
                            CheckboxListTile(
                              key: const ValueKey('pair-codes-match'),
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              value: codesMatch,
                              onChanged: (v) =>
                                  set(() => codesMatch = v ?? false),
                              title: const Text(
                                'The other screen shows this same code',
                              ),
                            ),
                          ],
                          if (risky.isNotEmpty) ...[
                            const SizedBox(height: IdSpacing.sm),
                            Text(
                              riskyFileWarning(risky),
                              key: const ValueKey('risky-files'),
                              style: TextStyle(
                                color: idStatus(context).danger,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ]
                      : [
                          const Text(
                            'INCOMING',
                            style: TextStyle(
                              letterSpacing: 1.4,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            '${r.fileNames.length} file(s) · ${formatBytes(r.totalBytes)}',
                            style: Theme.of(c).textTheme.titleMedium,
                          ),
                          Text(
                            'From trusted ${platformLabel(r.peerPlatform)} device "${r.peerName}".',
                          ),
                          const SizedBox(height: IdSpacing.sm),
                          if (r.resumeBytes > 0)
                            Text(
                              'Continues an interrupted transfer: ${formatBytes(r.resumeBytes)} are already here.',
                            ),
                          for (final n in r.fileNames.take(5))
                            Text('- $n', overflow: TextOverflow.ellipsis),
                          if (r.fileNames.length > 5)
                            Text('...and ${r.fileNames.length - 5} more'),
                          if (risky.isNotEmpty) ...[
                            const SizedBox(height: IdSpacing.sm),
                            Text(
                              riskyFileWarning(risky),
                              key: const ValueKey('risky-files'),
                              style: TextStyle(
                                color: idStatus(context).danger,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                          if (r.peerVerified)
                            StatefulBuilder(
                              builder: (c2, set) => CheckboxListTile(
                                key: const ValueKey('request-always'),
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                minTileHeight: IdLayout.minTouchTarget,
                                value: r.alwaysAllow,
                                onChanged: (v) =>
                                    set(() => r.alwaysAllow = v ?? false),
                                title: const Text('Always allow this device'),
                                subtitle: const Text(
                                  'Files from it are received without this '
                                  'question. Turn off in Settings > Trusted devices.',
                                ),
                              ),
                            ),
                        ],
                ),
              ),
              actionsPadding: const EdgeInsets.fromLTRB(
                IdSpacing.lg,
                0,
                IdSpacing.lg,
                IdSpacing.lg,
              ),
              actions: [
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('request-decline'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 56),
                        ),
                        onPressed: () => Navigator.pop(c, false),
                        icon: const Icon(Icons.close),
                        label: const Text('Decline'),
                      ),
                    ),
                    const SizedBox(width: IdSpacing.md),
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey('request-accept'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 56),
                        ),
                        onPressed: canAccept
                            ? () {
                                if (pairing && codesMatch && !r.qrVerified) {
                                  r.codeWasChecked = true;
                                }
                                Navigator.pop(c, true);
                              }
                            : null,
                        icon: const Icon(Icons.check),
                        label: Text(
                          risky.isNotEmpty ? 'Accept anyway' : 'Accept',
                        ),
                      ),
                    ),
                  ],
                ),
                if (pairing)
                  Align(
                    alignment: Alignment.center,
                    child: TextButton.icon(
                      key: const ValueKey('request-block'),
                      style: TextButton.styleFrom(
                        foregroundColor: idStatus(context).danger,
                        minimumSize: const Size(0, IdLayout.minTouchTarget),
                      ),
                      onPressed: () => Navigator.pop(c, 'block'),
                      icon: const Icon(Icons.block),
                      label: const Text('Block this device'),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
    open = false;
    final ok = answer == true;
    if (r.decided) {
      if (r.expired && mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('Request expired - nobody answered in time.'),
          ),
        );
      }
      return;
    }
    if (ok == true && isText) {
      r.approve();
      if (mounted) {
        await showReceivedText(context, from: r.peerName, body: r.textBody!);
      }
    } else if (ok == true) {
      final before = {for (final j in _engine!.jobs) j.id};
      r.approve();
      if (pairing && r.offerCount > 0) unawaited(_openIncoming(before, r));
      final job = r.job;
      if (job != null && mounted) {
        unawaited(
          nav.push(
            MaterialPageRoute<void>(builder: (_) => TransferScreen(job: job)),
          ),
        );
      }
    } else if (answer == 'block') {
      r.block();
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('Blocked. Unblock it in Settings > Trusted devices.'),
          ),
        );
      }
    } else {
      r.decline();
    }
  }

  /// D2: Android 13+ needs permission for the progress notification.
  /// Asked once, at the first transfer, after our own explanation.
  void _askNotifications() {
    if (!Platform.isAndroid || !UiEnv.of(context).readPlatform) return;
    final settings = AppScope.of(context).settings;
    unawaited(
      maybeAskNotifications(
        context,
        alreadyAsked: () => settings.notificationsAsked,
        markAsked: settings.markNotificationsAsked,
        askSystem: askNotificationPermission,
      ),
    );
  }

  void _go(int i) => setState(() => _index = i);

  Widget _navPill({required Widget child}) {
    final b = Theme.of(context).brightness;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: IdGlass.navFill(b),
        borderRadius: BorderRadius.circular(IdRadii.navPhone),
        border: Border.all(color: IdGlass.border(b)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(IdRadii.navPhone),
        child: child,
      ),
    );
  }

  void _openTrusted() => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const TrustedDevicesScreen()));

  Widget _desktopHome(double width) {
    final engine = _engine;
    if (engine == null) return const SizedBox.shrink();
    final showActivity = width >= 1180;
    return ListenableBuilder(
      listenable: engine,
      builder: (context, _) {
        final n = engine.nearby.length;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Send',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: IdSpacing.xs),
                        Text(
                          n == 0
                              ? 'No devices nearby yet. Drop files, then pick a device.'
                              : '$n ${n == 1 ? 'device' : 'devices'} nearby on this network.',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                        const SizedBox(height: IdSpacing.sm),
                        const NetworkStatusLine(),
                      ],
                    ),
                  ),
                  const Expanded(
                    child: FilesScreen(isDesktop: true, maxWidth: 880),
                  ),
                ],
              ),
            ),
            if (showActivity) SizedBox(width: 300, child: _Activity(engine: engine)),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final desktop = c.maxWidth >= IdLayout.desktopBreakpoint;
        _desktop = desktop;
        final pages = <Widget>[
          desktop
              ? _desktopHome(c.maxWidth)
              : HomeScreen(
                  onSend: () => _go(ShellTab.send),
                  onConnect: () => _go(ShellTab.connect),
                ),
          const HistoryScreen(),
          DevicesScreen(
            onConnect: () => _go(ShellTab.connect),
            onTrusted: _openTrusted,
          ),
          SettingsScreen(onTrusted: _openTrusted),
          desktop
              ? const SizedBox.shrink()
              : const FilesScreen(isDesktop: false),
          const ConnectScreen(),
        ];
        final body = IndexedStack(index: _index, children: pages);
        final title = switch (_index) {
          ShellTab.history => 'History',
          ShellTab.devices => 'Devices',
          ShellTab.settings => 'Settings',
          ShellTab.send => 'Send',
          ShellTab.connect => 'Connect',
          _ => null,
        };
        final barIndex = switch (_index) {
          ShellTab.history => ShellTab.history,
          ShellTab.devices || ShellTab.connect => ShellTab.devices,
          ShellTab.settings => ShellTab.settings,
          _ => ShellTab.home,
        };

        // Back on any screen except Nearby goes to Nearby first.
        return PopScope(
          canPop: _index == 0,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _go(0);
          },
          child: desktop
              ? Scaffold(
                  backgroundColor: Colors.transparent,
                  body: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 0, 16),
                        child: Center(
                          child: _navPill(
                            child: NavigationRail(
                              backgroundColor: Colors.transparent,
                              selectedIndex: barIndex,
                              onDestinationSelected: _go,
                              labelType: NavigationRailLabelType.none,
                              minWidth: 72,
                              groupAlignment: 0,
                              useIndicator: false,
                              destinations: [
                                for (final d in _dests)
                                  NavigationRailDestination(
                                    icon: Icon(d.icon),
                                    selectedIcon: Icon(d.selectedIcon),
                                    label: Text(d.label),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Scaffold(
                          backgroundColor: Colors.transparent,
                          appBar: title == null
                              ? null
                              : AppBar(title: Text(title)),
                          body: body,
                        ),
                      ),
                    ],
                  ),
                )
              : Scaffold(
                  backgroundColor: Colors.transparent,
                  appBar: title == null ? null : AppBar(title: Text(title)),
                  body: body,
                  bottomNavigationBar: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: _navPill(
                        child: NavigationBar(
                          selectedIndex: barIndex,
                          onDestinationSelected: _go,
                          height: MediaQuery.textScalerOf(context).scale(1) > 1.3
                              ? null
                              : 68,
                          destinations: [
                            for (final d in _dests)
                              NavigationDestination(
                                icon: Icon(d.icon),
                                selectedIcon: Icon(d.selectedIcon),
                                label: d.label,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}

class _Activity extends StatelessWidget {
  const _Activity({required this.engine});

  final TransferEngine engine;

  @override
  Widget build(BuildContext context) {
    final jobs = engine.jobs.take(8).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 20, 20, 20),
      children: [
        Text('Activity', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: IdSpacing.sm),
        if (jobs.isEmpty)
          Text(
            'Nothing sending right now.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          )
        else
          for (final j in jobs)
            ListenableBuilder(
              listenable: j,
              builder: (context, _) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${j.direction == JobDirection.sending ? 'Sending to' : 'Receiving from'} ${j.peerName}',
                ),
                subtitle: Text('${(j.progress * 100).round()}%'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => TransferScreen(job: j),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}
