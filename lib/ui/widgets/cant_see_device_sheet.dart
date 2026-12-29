import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../engine/link_share_server.dart';
import '../../engine/transfer_engine.dart';
import '../app_scope.dart';
import '../qr_pairing.dart';
import '../theme/design_tokens.dart';
import 'common.dart';

/// Opens the calm "Can't see your device?" sheet with QR pairing, network
/// refresh, and "Share via link" (local Wi-Fi HTTP download link + QR code).
Future<void> showCantSeeDeviceSheet(
  BuildContext context, {
  required List<SendSource> stagedFiles,
  required Future<List<SendSource>> Function() onPickFilesFirst,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => _CantSeeDeviceSheet(
      stagedFiles: stagedFiles,
      onPickFilesFirst: onPickFilesFirst,
    ),
  );
}

class _CantSeeDeviceSheet extends StatelessWidget {
  const _CantSeeDeviceSheet({
    required this.stagedFiles,
    required this.onPickFilesFirst,
  });

  final List<SendSource> stagedFiles;
  final Future<List<SendSource>> Function() onPickFilesFirst;

  Future<void> _openLinkShare(BuildContext context) async {
    var files = stagedFiles;
    if (files.isEmpty) {
      files = await onPickFilesFirst();
      if (files.isEmpty || !context.mounted) return;
    }
    Navigator.pop(context);
    await showLinkShareDialog(context, files);
  }

  @override
  Widget build(BuildContext context) {
    final engine = AppScope.of(context).engine;
    final theme = Theme.of(context);
    final b = theme.brightness;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          IdSpacing.md,
          0,
          IdSpacing.md,
          IdSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: IdSpacing.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Can\'t see your device?',
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: IdSpacing.xs),
                  Text(
                    'Keep both devices on the same Wi-Fi, or connect another way.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: IdSpacing.md),
            Material(
              color: IdGlass.fill(b),
              borderRadius: BorderRadius.circular(IdRadii.card),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (canScanQr) ...[
                    _SheetActionTile(
                      icon: Icons.qr_code_scanner_rounded,
                      title: 'Scan QR code',
                      subtitle: 'Scan the code on the other device',
                      onTap: () {
                        Navigator.pop(context);
                        unawaited(scanQrAndPair(context));
                      },
                    ),
                    const IdRowDivider(indent: 52),
                  ],
                  _SheetActionTile(
                    icon: Icons.qr_code_2_rounded,
                    title: 'Show QR code',
                    subtitle: 'Let another device scan this one',
                    onTap: () {
                      Navigator.pop(context);
                      unawaited(showMyQr(context));
                    },
                  ),
                  const IdRowDivider(indent: 52),
                  _SheetActionTile(
                    key: const ValueKey('share-via-link-action'),
                    icon: Icons.link_rounded,
                    title: 'Share via link',
                    subtitle: stagedFiles.isEmpty
                        ? 'Send to any browser on this Wi-Fi'
                        : 'Share ${formatCount(stagedFiles.length, 'file')} to any browser',
                    onTap: () => unawaited(_openLinkShare(context)),
                  ),
                  const IdRowDivider(indent: 52),
                  _SheetActionTile(
                    icon: Icons.refresh_rounded,
                    title: 'Search this network',
                    subtitle: 'Look for nearby devices again',
                    onTap: () {
                      Navigator.pop(context);
                      unawaited(engine.scanNetwork());
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetActionTile extends StatelessWidget {
  const _SheetActionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = IdColors.accentFor(theme.brightness);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: IdLayout.minTouchTarget),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: IdSpacing.md,
            vertical: IdSpacing.gap,
          ),
          child: Row(
            children: [
              Icon(icon, color: accent, size: 22),
              const SizedBox(width: IdSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(subtitle, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Modal dialog hosting the live local Wi-Fi HTTP download server + QR code.
/// Stops the server automatically when dismissed.
Future<void> showLinkShareDialog(
  BuildContext context,
  List<SendSource> files,
) async {
  final engine = AppScope.of(context).engine;
  final addresses = await engine.localAddresses();
  if (!context.mounted) return;
  if (addresses.isEmpty) {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('No Wi-Fi connection'),
        content: const Text(
          'Connect to a Wi-Fi network or hotspot first to share a download link.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return;
  }

  final server = await LinkShareServer.start(
    files: files,
    host: addresses.first,
  );
  if (!context.mounted) {
    await server.stop();
    return;
  }

  try {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Share via link'),
        content: SizedBox(
          width: 300,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Open this link or scan the QR code on any device on the same Wi-Fi.',
                  textAlign: TextAlign.center,
                  style: Theme.of(c).textTheme.bodySmall,
                ),
                const SizedBox(height: IdSpacing.md),
                ClipRRect(
                  borderRadius: BorderRadius.circular(IdRadii.sm),
                  child: Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(IdSpacing.sm),
                    child: QrImageView(
                      data: server.url,
                      size: 200,
                      semanticsLabel: 'Download link QR code',
                    ),
                  ),
                ),
                const SizedBox(height: IdSpacing.md),
                SelectableText(
                  server.url,
                  textAlign: TextAlign.center,
                  style: Theme.of(c).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: IdSpacing.sm),
                Text(
                  'The link stops working when you close this dialog.',
                  textAlign: TextAlign.center,
                  style: Theme.of(c).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        actions: [
          DialogActionRow(
            secondaryLabel: 'Copy link',
            onSecondary: () async {
              await Clipboard.setData(ClipboardData(text: server.url));
              if (c.mounted) {
                ScaffoldMessenger.maybeOf(
                  c,
                )?.showSnackBar(const SnackBar(content: Text('Link copied')));
              }
            },
            primaryLabel: 'Stop sharing',
            onPrimary: () => Navigator.pop(c),
            minHeight: IdLayout.minTouchTarget,
          ),
        ],
      ),
    );
  } finally {
    await server.stop();
  }
}
