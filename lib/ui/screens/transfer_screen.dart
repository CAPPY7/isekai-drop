import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../engine/core/safe_files.dart';
import '../../engine/platform_engine.dart' show canShareFiles, shareFiles;
import '../../engine/transfer_engine.dart';
import '../app_scope.dart';
import '../file_actions.dart';
import '../pairing_flow.dart' show runCodeCheckedSend;
import '../shell_nav.dart';
import '../theme/design_tokens.dart';
import '../widgets/common.dart';
import '../widgets/transfer_parts.dart';
import '../widgets/wifi_band.dart';

String _fmtDuration(Duration d) {
  if (d.inHours > 0) return '${d.inHours} h ${d.inMinutes % 60} min';
  if (d.inMinutes > 0) return '${d.inMinutes} min ${d.inSeconds % 60} s';
  return '${d.inSeconds} s';
}

/// Live view of a REAL transfer. Speed and time left come only from
/// measured bytes over time; nothing is estimated in advance.
///
/// 0.11.0 (spec C11/C13/C14): file name, big percent, live speed with a
/// small chart, time left, a route chip ("Router · 5 GHz"), large
/// Pause / Cancel; a finished view (check, names, average speed, Open /
/// Show in folder / Send more); errors as problem + fix + Retry + Details.
class TransferScreen extends StatefulWidget {
  const TransferScreen({super.key, required this.job, this.localLink});

  final TransferJob job;

  /// This device's link for the route chip ("5 GHz", "Ethernet"). Null:
  /// read it from the platform (Android, Windows).
  final Future<String?> Function()? localLink;

  @override
  State<TransferScreen> createState() => _TransferScreenState();
}

class _TransferScreenState extends State<TransferScreen> {
  final List<double> _speeds = [];
  Timer? _sampler;
  String? _link;
  JobState? _lastState;

  TransferJob get job => widget.job;

  @override
  void initState() {
    super.initState();
    _lastState = job.state;
    job.addListener(_onJob);
    if (job.isActive) {
      _sampler = Timer.periodic(const Duration(seconds: 1), (_) => _sample());
    }
    (widget.localLink ?? localLinkLabel)().then((v) {
      if (mounted && v != null) setState(() => _link = v);
    });
  }

  void _sample() {
    if (!mounted) return;
    if (!job.isActive) {
      _sampler?.cancel();
      return;
    }
    if (job.state != JobState.running || job.paused || job.pausedByPeer) {
      return;
    }
    final s = job.currentSpeed;
    if (s == null) return;
    setState(() {
      _speeds.add(s);
      if (_speeds.length > 30) _speeds.removeAt(0);
    });
  }

  void _onJob() {
    final s = job.state;
    if (s == _lastState) return;
    _lastState = s;
    // Spec D22: a short buzz when it ends.
    if (s == JobState.completed) {
      HapticFeedback.mediumImpact();
    } else if (s == JobState.failed) {
      HapticFeedback.heavyImpact();
    }
    if (!job.isActive) _sampler?.cancel();
  }

  @override
  void dispose() {
    job.removeListener(_onJob);
    _sampler?.cancel();
    super.dispose();
  }

  Future<void> _cancel(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Cancel this transfer?'),
        content: const Text(
          'Files not yet finished and verified will be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep going'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Cancel transfer'),
          ),
        ],
      ),
    );
    if (ok == true) job.cancel();
  }

  Future<void> _retry(BuildContext context) async {
    final nav = Navigator.of(context);
    final next = await AppScope.of(context).engine.retry(job);
    if (next != null) {
      nav.pushReplacement(
        MaterialPageRoute<void>(builder: (_) => TransferScreen(job: next)),
      );
    }
  }

  /// 0.11.2: forget the broken pairing, ask the other device once (pair +
  /// these files), then send. Never re-trusts a key without its Accept.
  Future<void> _repair(BuildContext context) async {
    final engine = AppScope.of(context).engine;
    final nav = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Forget and pair again?'),
        content: Text(
          'The old pairing with ${job.peerName} is removed. Then '
          '${job.peerName} shows ONE question: accept to pair again and get '
          'these files. Accept there only if you just reinstalled or reset '
          'Isekai Drop on one of the two devices. Both screens then show a '
          'code: send only if it is the same.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('repair-confirm'),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Pair again'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final next = await runCodeCheckedSend(
      context,
      who: job.peerName,
      problemTitle: 'Not paired',
      unreachable: 'Could not reach ${job.peerName}.',
      requireCode: AppScope.of(context).settings.requireCodeCheck,
      start: (confirmCode) =>
          engine.forgetAndPairAgain(job, confirmCode: confirmCode),
    );
    if (next == null) return;
    nav.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => TransferScreen(job: next)),
    );
  }

  void _sendMore(BuildContext context) {
    Navigator.of(context).popUntil((r) => r.isFirst);
    shellTabRequest.value = ShellTab.send;
  }

  @override
  Widget build(BuildContext context) {
    final sending = job.direction == JobDirection.sending;
    return Scaffold(
      appBar: AppBar(title: Text(sending ? 'Sending' : 'Receiving')),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: job,
          builder: (context, _) {
            final body = switch (job.state) {
              JobState.completed => _finished(context),
              JobState.failed when job.message != 'Cancelled' => _failed(
                context,
              ),
              JobState.failed || JobState.cancelled => _cancelled(context),
              _ => _active(context),
            };
            return PageBody(children: body);
          },
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    final sending = job.direction == JobDirection.sending;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          jobTitle(job.fileNames, job.fileCount),
          key: const ValueKey('transfer-title'),
          style: theme.textTheme.titleLarge,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: IdSpacing.xs),
        Text(
          '${sending ? 'To' : 'From'} ${job.peerName} · '
          '${formatBytes(job.totalBytes)}',
          style: theme.textTheme.bodyMedium,
        ),
      ],
    );
  }

  Widget? _chip() {
    final text = routeChipText(job.route, job.routeDetail, _link);
    if (text == null) return null;
    return RouteChip(
      text: text,
      direct: job.route != null && job.route != LinkRoute.router,
    );
  }

  List<Widget> _active(BuildContext context) {
    final theme = Theme.of(context);
    final status = idStatus(context);
    final sending = job.direction == JobDirection.sending;
    final pct = (job.progress * 100).floor();
    final left = job.timeLeft;
    final speed = job.currentSpeed;
    final still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    final (
      String statusText,
      Color? color,
      IconData? icon,
    ) = switch (job.state) {
      JobState.waiting => (
        job.queued
            ? 'In the queue - waits for the current send to finish'
            : job.direction == JobDirection.sending
            ? 'Waiting for the other device to accept...'
            : 'Starting...',
        null,
        Icons.hourglass_empty,
      ),
      _ when job.paused => ('Paused', status.warning, Icons.pause_circle),
      _ when job.pausedByPeer => (
        'Paused by the other device',
        status.warning,
        Icons.pause_circle,
      ),
      _ when job.stalled => (
        'Waiting - no data for a few seconds',
        status.warning,
        Icons.hourglass_bottom,
      ),
      _ => ('', null, null),
    };
    final chip = _chip();
    final speedText = speed == null ? 'measuring...' : formatSpeed(speed);
    final leftText = left == null ? null : _fmtDuration(left);
    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            sending ? 'Sending to' : 'Receiving from',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            job.peerName,
            style: theme.textTheme.headlineSmall,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: IdSpacing.sm),
          Wrap(
            spacing: IdSpacing.sm,
            runSpacing: IdSpacing.sm,
            children: [
              ?chip,
              _InfoChip(
                icon: Icons.lock_outline,
                text: 'Encrypted',
                accent: status.success,
              ),
            ],
          ),
        ],
      ),
      if (job.route != null && job.routeNote != null)
        Text(job.routeNote!, style: theme.textTheme.bodySmall),
      const SizedBox(height: IdSpacing.md),
      Center(
        child: Semantics(
          container: true,
          label: 'Progress $pct percent',
          excludeSemantics: true,
          child: _ProgressRing(
            progress: job.state == JobState.waiting ? null : job.progress,
            still: still,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$pct%',
                  key: const ValueKey('transfer-percent'),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  speedText,
                  key: const ValueKey('transfer-speed'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: IdSpacing.md),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(IdSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                jobTitle(job.fileNames, job.fileCount),
                key: const ValueKey('transfer-title'),
                style: theme.textTheme.titleMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: IdSpacing.xs),
              Text(
                '${formatBytes(job.bytesDone)} of ${formatBytes(job.totalBytes)}'
                '${leftText == null ? '' : ' · about $leftText left'}'
                ' · ${job.filesDone} of ${job.fileCount} files verified',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
      if (statusText.isNotEmpty)
        Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: IdSpacing.sm),
            Expanded(
              child: Text(
                statusText,
                style: theme.textTheme.titleSmall?.copyWith(color: color),
              ),
            ),
          ],
        ),
      if (_speeds.length >= 2) SpeedSparkline(values: List.of(_speeds)),
      if (job.route == null || job.route == LinkRoute.router)
        const WifiBandLine(),
      if (job.resumedBytes > 0)
        Text(
          'Continued an earlier attempt: ${formatBytes(job.resumedBytes)} '
          'were already on the receiver (not counted in speed).',
          style: theme.textTheme.bodySmall,
        ),
      const SizedBox(height: IdSpacing.lg),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('transfer-pause'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, IdLayout.minTouchTarget),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: !job.canPause
                  ? null
                  : job.paused
                  ? job.resume
                  : job.pause,
              child: Text(
                job.paused ? 'Resume' : 'Pause',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: IdSpacing.gap),
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('transfer-cancel'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, IdLayout.minTouchTarget),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                foregroundColor: status.danger,
              ),
              onPressed: () => _cancel(context),
              child: const Text(
                'Cancel',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: IdSpacing.md),
      Text(
        'Keep Isekai Drop open on both devices until it finishes. '
        'Pause keeps the connection; closing the app stops the transfer.',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall,
      ),
    ];
  }

  List<Widget> _finished(BuildContext context) {
    final theme = Theme.of(context);
    final sending = job.direction == JobDirection.sending;
    final avg = job.averageSpeed;
    final names = job.fileNames.isNotEmpty
        ? job.fileNames
        : [for (final s in job.savedTo) s.split(RegExp(r'[\\/]')).last];
    // D4: desktops and Android (iPhone: the share sheet below).
    final openable = !sending && canOpenSavedFiles && job.savedTo.isNotEmpty;
    final chip = _chip();
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(IdSpacing.lg),
          child: Column(
            children: [
              const SuccessCheck(),
              const SizedBox(height: IdSpacing.sm),
              Text(
                sending ? 'Sent' : 'Received',
                style: theme.textTheme.headlineSmall,
              ),
              Text(
                '${job.fileCount} file${job.fileCount == 1 ? '' : 's'} · '
                '${formatBytes(job.totalBytes)} · '
                '${sending ? 'to' : 'from'} ${job.peerName}',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: IdSpacing.md),
              Align(
                alignment: Alignment.centerLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final n in names.take(5))
                      Text(
                        n,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                    if (names.length > 5)
                      Text(
                        '+ ${names.length - 5} more',
                        style: theme.textTheme.bodySmall,
                      ),
                    const SizedBox(height: IdSpacing.sm),
                    Text(
                      'Average speed: ${avg == null ? '-' : formatSpeed(avg)}'
                      ' · ${_fmtDuration(job.elapsed)}',
                      key: const ValueKey('transfer-average'),
                    ),
                    if (chip != null) ...[
                      const SizedBox(height: IdSpacing.sm),
                      chip,
                    ],
                    if (!sending && job.savedTo.isNotEmpty) ...[
                      const SizedBox(height: IdSpacing.sm),
                      Text(
                        'Saved to: ${job.savedTo.first}'
                        '${job.savedTo.length > 1 ? ' (+${job.savedTo.length - 1})' : ''}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: IdSpacing.lg),
              Wrap(
                spacing: IdSpacing.sm,
                runSpacing: IdSpacing.sm,
                alignment: WrapAlignment.center,
                children: [
                  if (openable && job.savedTo.length == 1)
                    _btn(
                      'Open',
                      Icons.open_in_new,
                      () => unawaited(_openReceived(context, job)),
                    ),
                  if (openable)
                    _btn(
                      'Show in folder',
                      Icons.folder_open,
                      () =>
                          _tell(context, showSavedInFolder(job.savedTo.first)),
                    ),
                  if (canShareFiles && job.savedTo.isNotEmpty)
                    _btn(
                      'Share / Save to Files',
                      Icons.ios_share,
                      () => shareFiles(job.savedTo),
                    ),
                  FilledButton.icon(
                    key: const ValueKey('transfer-send-more'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(140, IdLayout.minTouchTarget),
                    ),
                    onPressed: () => _sendMore(context),
                    icon: const Icon(Icons.send),
                    label: const Text('Send more'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      if (job.resumedBytes > 0)
        Text(
          'Continued an earlier attempt: ${formatBytes(job.resumedBytes)} '
          'were already on the receiver (not counted in speed).',
          style: theme.textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
    ];
  }

  /// D4: a plain message when the file or folder could not be opened.
  /// Android shows its own warning for installers inside openReceived, so
  /// this screen does not ask a second time there.
  static Future<void> _openReceived(
    BuildContext context,
    TransferJob job,
  ) async {
    final path = job.savedTo.first;
    final risky = job.fileNames.where(isRiskyFileName).toList();
    if (risky.isEmpty && isRiskyFileName(path)) risky.add(path);
    if (risky.isNotEmpty && !Platform.isAndroid) {
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('This file can install a program'),
          content: SingleChildScrollView(
            child: Text(
              riskyFileWarning(risky),
              key: const ValueKey('risky-open'),
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(
            IdSpacing.md,
            0,
            IdSpacing.md,
            IdSpacing.md,
          ),
          actions: [
            DialogActionRow(
              secondaryLabel: "Don't open",
              onSecondary: () => Navigator.pop(c, false),
              primaryLabel: 'Open anyway',
              onPrimary: () => Navigator.pop(c, true),
              minHeight: IdLayout.minTouchTarget,
              danger: true,
            ),
          ],
        ),
      );
      if (go != true || !context.mounted) return;
    }
    if (!context.mounted) return;
    await _tell(context, openSavedFile(path));
  }

  /// D4: a plain message when the file or folder could not be opened.
  static Future<void> _tell(BuildContext context, Future<bool> f) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!await f) {
      messenger?.showSnackBar(
        const SnackBar(
          content: Text(
            'It could not be opened. It is saved at the place shown above.',
          ),
        ),
      );
    }
  }

  Widget _btn(String label, IconData icon, VoidCallback onTap, {Key? key}) =>
      OutlinedButton.icon(
        key: key,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(140, IdLayout.minTouchTarget),
        ),
        onPressed: onTap,
        icon: Icon(icon),
        label: Text(label),
      );

  List<Widget> _failed(BuildContext context) {
    final theme = Theme.of(context);
    final (problem, fix) = splitProblem(job.message ?? 'The transfer failed.');
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(IdSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.error_outline,
                    color: idStatus(context).danger,
                    size: 32,
                  ),
                  const SizedBox(width: IdSpacing.sm),
                  Expanded(
                    child: Text(
                      job.direction == JobDirection.sending
                          ? 'Not sent'
                          : 'Not received',
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: IdSpacing.sm),
              _header(context),
              const SizedBox(height: IdSpacing.md),
              Text(
                problem,
                key: const ValueKey('error-problem'),
                style: theme.textTheme.titleMedium,
              ),
              if (fix != null) ...[
                const SizedBox(height: IdSpacing.xs),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.lightbulb_outline, size: 20),
                    const SizedBox(width: IdSpacing.sm),
                    Expanded(
                      child: Text(fix, key: const ValueKey('error-fix')),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: IdSpacing.lg),
              Wrap(
                spacing: IdSpacing.sm,
                runSpacing: IdSpacing.sm,
                children: [
                  if (job.canRetry)
                    FilledButton.icon(
                      key: const ValueKey('transfer-retry'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(140, IdLayout.minTouchTarget),
                      ),
                      onPressed: () => _retry(context),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  if (job.needsRepair &&
                      job.direction == JobDirection.sending &&
                      job.sources.isNotEmpty)
                    _btn(
                      'Forget and pair again',
                      Icons.sync_lock,
                      () => _repair(context),
                      key: const ValueKey('transfer-repair'),
                    ),
                  _btn('Close', Icons.close, () => Navigator.of(context).pop()),
                ],
              ),
              const SizedBox(height: IdSpacing.sm),
              ExpansionTile(
                key: const ValueKey('error-details'),
                tilePadding: EdgeInsets.zero,
                title: const Text('Details'),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SelectableText(
                      [
                        'Message: ${job.message ?? '-'}',
                        'Moved: ${formatBytes(job.bytesDone)} of '
                            '${formatBytes(job.totalBytes)}, '
                            '${job.filesDone} of ${job.fileCount} files verified',
                        'Time: ${_fmtDuration(job.elapsed)}',
                      ].join('\n'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _cancelled(BuildContext context) {
    final theme = Theme.of(context);
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(IdSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.cancel_outlined, color: idStatus(context).warning),
                  const SizedBox(width: IdSpacing.sm),
                  Text('Cancelled', style: theme.textTheme.headlineSmall),
                ],
              ),
              const SizedBox(height: IdSpacing.sm),
              _header(context),
              const SizedBox(height: IdSpacing.sm),
              const Text('Unfinished files were not kept.'),
              const SizedBox(height: IdSpacing.lg),
              Wrap(
                spacing: IdSpacing.sm,
                runSpacing: IdSpacing.sm,
                children: [
                  if (job.canRetry)
                    FilledButton.icon(
                      key: const ValueKey('transfer-retry'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(140, IdLayout.minTouchTarget),
                      ),
                      onPressed: () => _retry(context),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Send again'),
                    ),
                  _btn('Close', Icons.close, () => Navigator.of(context).pop()),
                ],
              ),
            ],
          ),
        ),
      ),
    ];
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.text, this.accent});

  final IconData icon;
  final String text;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = accent ?? scheme.onSurface;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: IdSpacing.md,
          vertical: IdSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: (accent ?? scheme.onSurface).withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(IdRadii.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: tint),
            const SizedBox(width: IdSpacing.xs),
            Text(
              text,
              style: TextStyle(
                color: accent ?? scheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgressRing extends StatelessWidget {
  const _ProgressRing({
    required this.progress,
    required this.still,
    required this.child,
  });

  /// Null while waiting (no measured progress yet).
  final double? progress;
  final bool still;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = dark ? IdColors.accentBlue : IdColors.linkLight;
    final track = Theme.of(context).colorScheme.outline;
    final value = progress;
    Widget ring(double v, double size) => SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _RingPainter(progress: v, color: color, track: track),
          ),
          Padding(
            padding: EdgeInsets.all(size * 0.18),
            child: FittedBox(fit: BoxFit.scaleDown, child: child),
          ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.maxWidth.clamp(140.0, 220.0).toDouble();
        if (value == null || still) return ring(value ?? 0, size);
        return TweenAnimationBuilder<double>(
          tween: Tween(end: value),
          duration: const Duration(milliseconds: 400),
          builder: (_, v, _) => ring(v, size),
        );
      },
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.color,
    required this.track,
  });

  final double progress;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 8;
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawCircle(c, r, base);
    final sweep = (progress.clamp(0.0, 1.0)) * 6.283185307179586;
    if (sweep <= 0) return;
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      -1.5707963267948966,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color || old.track != track;
}
