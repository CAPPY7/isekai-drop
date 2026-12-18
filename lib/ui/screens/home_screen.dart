import 'dart:io';

import 'package:flutter/material.dart';

import '../../engine/transfer_engine.dart';
import '../app_scope.dart';
import '../diag_report.dart' show kAppVersion;
import '../pairing_flow.dart';
import '../shell_nav.dart';
import '../theme/design_tokens.dart';
import '../widgets/common.dart';
import '../widgets/device_widgets.dart';
import '../widgets/discovery_hint.dart';
import '../widgets/radar.dart';
import '../widgets/wifi_band.dart';
import '../../engine/platform_engine.dart' show ConnectionInfo;
import 'transfer_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.onSend,
    required this.onConnect,
    this.networkLoad,
  });

  /// For tests (see [NetworkStatusLine]).
  final Future<ConnectionInfo> Function()? networkLoad;

  final VoidCallback onSend;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final engine = AppScope.of(context).engine;
    return ListenableBuilder(
      listenable: engine,
      builder: (context, _) {
        final ready = engine.startError == null && engine.listeningPort != null;
        final scheme = Theme.of(context).colorScheme;
        final session = engine.jobs.isNotEmpty
            ? SectionCard(
                title: 'Transfers this session',
                trailing: engine.jobs.any((j) => !j.isActive)
                    ? TextButton(
                        onPressed: engine.clearFinishedJobs,
                        child: const Text('Clear finished'),
                      )
                    : null,
                child: Column(
                  children: [
                    for (final j in engine.jobs.take(8))
                      ListenableBuilder(
                        listenable: j,
                        builder: (context, _) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          minTileHeight: IdLayout.minTouchTarget,
                          leading: Icon(
                            j.direction == JobDirection.sending
                                ? Icons.north_east
                                : Icons.south_west,
                          ),
                          title: Text(
                            '${j.direction == JobDirection.sending ? 'To' : 'From'} ${j.peerName}',
                          ),
                          subtitle: Text(
                            '${jobStatusLabel(j)} - ${(j.progress * 100).round()}% of ${formatBytes(j.totalBytes)}'
                            '${j.state == JobState.failed && j.message != null ? '\n${j.message}' : ''}',
                          ),
                          trailing: j.canRetry
                              ? TextButton(
                                  onPressed: () => engine.retry(j),
                                  child: const Text('Retry'),
                                )
                              : null,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => TransferScreen(job: j),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              )
            : null;
        final n = engine.nearby.length;
        final subtitle = n == 0
            ? 'Keep this app open. Nearby devices show up here.'
            : '$n ${n == 1 ? 'device' : 'devices'} nearby. Tap one to send.';
        void sendTo(NearbyDevice d) {
          final trusted = d.trusted;
          pendingSendTarget.value = trusted != null && trusted.isTrusted
              ? trusted.id
              : 'nearby:${d.deviceId}';
          onSend();
        }

        final children = <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    'Isekai Drop',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                Flexible(child: NetworkStatusLine(load: networkLoad)),
              ],
            ),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (!ready)
              Padding(
                padding: const EdgeInsets.only(top: IdSpacing.xs),
                child: Text(
                  engine.startError ?? 'Starting...',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (Platform.isIOS)
              Padding(
                padding: const EdgeInsets.only(top: IdSpacing.sm),
                child: Text(
                  'Keep the app open to receive. iPhone pauses transfers in the background.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: IdSpacing.sm),
            if (n == 0)
              LayoutBuilder(
                builder: (context, box) {
                  final s = box.maxWidth.clamp(160.0, 340.0).toDouble();
                  return Center(child: YouRadar(size: s));
                },
              )
            else
              NearbyDevicesView(
                devices: engine.nearby,
                onSend: onSend,
                onTap: (d) => trustOfNearby(d).canSend
                    ? sendTo(d)
                    : startPairingFlow(
                        context,
                        d.host,
                        d.port,
                        peerName: d.name,
                      ),
              ),
            if (n == 0) DiscoveryHint(engine: engine),
            const SizedBox(height: IdSpacing.md),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
              ),
              onPressed: onSend,
              child: const Text('Send files'),
            ),
            if (Platform.isIOS) ...[
              const SizedBox(height: IdSpacing.sm),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                ),
                onPressed: onConnect,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Scan QR'),
              ),
            ],
            const SizedBox(height: IdSpacing.gap),
            if (engine.interruptedSends.isNotEmpty)
              SectionCard(
                title: 'Interrupted sends',
                child: Column(
                  children: [
                    for (final s in engine.interruptedSends)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        minTileHeight: IdLayout.minTouchTarget,
                        leading: const Icon(Icons.restore),
                        title: Text('To ${s.peerName}'),
                        subtitle: Text(
                          '${s.fileCount} file(s), ${formatBytes(s.totalBytes)} - did not finish',
                        ),
                        trailing: Wrap(
                          children: [
                            TextButton(
                              onPressed: () async {
                                final messenger = ScaffoldMessenger.of(context);
                                final j = await engine.retrySaved(s.id);
                                if (j == null) {
                                  messenger.showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Cannot retry: the device or a file is no longer available.',
                                      ),
                                    ),
                                  );
                                }
                              },
                              child: const Text('Retry'),
                            ),
                            TextButton(
                              onPressed: () async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(
                                    title: const Text('Remove this send?'),
                                    content: const Text(
                                      'It will no longer be offered for retry. Your files are not deleted.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(c, false),
                                        child: const Text('Cancel'),
                                      ),
                                      FilledButton(
                                        onPressed: () => Navigator.pop(c, true),
                                        child: const Text('Remove'),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok == true) await engine.removeSaved(s.id);
                              },
                              child: const Text('Remove'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            if (session != null &&
                MediaQuery.sizeOf(context).width < 1040)
              session,
            if (engine.secureStorageNote?.contains('NEW key') ?? false)
              SectionCard(
                key: const ValueKey('own-key-new'),
                title: 'This device has a new key',
                child: Text(engine.secureStorageNote!),
              ),
            if (engine.rejectedPeer case final r?)
              SectionCard(
                key: const ValueKey('rejected-peer'),
                title: 'Needs pairing again',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '"${r.name}" tried to connect, but with a different key '
                      'than "${r.pairedName}" had when you paired. Most likely '
                      'Isekai Drop was reinstalled or reset on it. This device '
                      'refused it. Pair again only if that is true.',
                    ),
                    const SizedBox(height: IdSpacing.sm),
                    Wrap(
                      spacing: IdSpacing.sm,
                      children: [
                        FilledButton(
                          key: const ValueKey('rejected-peer-pair'),
                          onPressed: () {
                            final n = engine.nearby
                                .where((d) => d.deviceId == r.nearbyId)
                                .firstOrNull;
                            engine.dismissRejectedPeer();
                            if (n != null) {
                              startPairingFlow(
                                context,
                                n.host,
                                n.port,
                                peerName: n.name,
                              );
                            }
                          },
                          child: const Text('Pair again'),
                        ),
                        TextButton(
                          onPressed: engine.dismissRejectedPeer,
                          child: const Text('Not now'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            Text(
              'Files go directly between your devices, encrypted. Nothing is uploaded.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            // 0.11.2: the version, so a report or photo shows which build runs.
            Text(
              'Isekai Drop $kAppVersion',
              key: const Key('home-version'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ];
        final panel = session;
        if (panel != null && MediaQuery.sizeOf(context).width >= 1040) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, IdSpacing.lg, IdSpacing.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: PageBody(maxWidth: 720, children: children)),
                const SizedBox(width: IdSpacing.lg),
                SizedBox(width: 320, child: ListView(children: [panel])),
              ],
            ),
          );
        }
        return PageBody(children: children);
      },
    );
  }
}
