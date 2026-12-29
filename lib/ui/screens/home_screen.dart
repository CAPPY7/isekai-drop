import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../engine/platform_engine.dart';
import '../../engine/transfer_engine.dart';
import '../app_scope.dart';
import '../pairing_flow.dart';
import '../shell_nav.dart';
import '../theme/design_tokens.dart';
import '../widgets/cant_see_device_sheet.dart';
import '../widgets/common.dart';
import '../widgets/device_widgets.dart';
import '../widgets/discovery_hint.dart';
import '../widgets/transfer_parts.dart';
import '../widgets/wifi_band.dart';
import 'transfer_screen.dart';

/// LocalSend-simple Send home screen:
/// - Quick Pick Row: Files, Photos, Folder, Text, Paste
/// - Compact Selected Items Tray with removable chips
/// - Nearby Devices grid/list with 1-tap send
/// - Inline active transfer progress card (with Pause / Resume / Cancel)
/// - Calm "Can't see your device?" fallback button (QR + Share via Link)
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.networkLoad,
    this.pickFiles = pickFilesToSend,
    this.pickFolder = pickFolderToSend,
    this.sharedInbox,
  });

  final Future<ConnectionInfo> Function()? networkLoad;
  final Future<PickResult> Function() pickFiles;
  final Future<PickResult> Function() pickFolder;
  final ValueNotifier<PickResult?>? sharedInbox;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final List<SendSource> _files = [];
  String? _pendingText;
  bool _dragging = false;
  bool _picking = false;
  String? _sendingDeviceId;
  String? _error;

  ValueNotifier<PickResult?> get _inbox =>
      widget.sharedInbox ?? sharedFilesInbox;

  int get _totalBytes => _files.fold(0, (a, f) => a + f.size);

  @override
  void initState() {
    super.initState();
    _inbox.addListener(_takeShared);
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeShared());
  }

  @override
  void dispose() {
    _inbox.removeListener(_takeShared);
    super.dispose();
  }

  void _takeShared() {
    final r = _inbox.value;
    if (r == null || !mounted) return;
    _inbox.value = null;
    setState(() {
      _pendingText = null;
      _files.addAll(r.files);
      _error = r.skipped.total == 0 ? null : r.skipped.messages.join('\n');
    });
  }

  Future<List<SendSource>> _pickFiles() async {
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final picked = await widget.pickFiles();
      if (!mounted) return const [];
      setState(() {
        _pendingText = null;
        _files.addAll(picked.files);
        _error = picked.skipped.total == 0
            ? null
            : picked.skipped.messages.join('\n');
      });
      return picked.files;
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not open the file picker.');
      }
      return const [];
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _pickFolder() async {
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final picked = await widget.pickFolder();
      if (!mounted) return;
      setState(() {
        _pendingText = null;
        _files.addAll(picked.files);
        _error = picked.skipped.total == 0
            ? null
            : picked.skipped.messages.join('\n');
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not open that folder here.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _composeText() async {
    final res = await showTextInputDialog(
      context,
      title: 'Send text',
      initialValue: _pendingText ?? '',
      hintText: 'Type or paste a message or link',
      primaryLabel: 'Ready',
      minLines: 3,
      maxLines: 7,
    );
    if (res == null || !mounted) return;
    if (res.isEmpty) return;
    final problem = textBodyProblem(res);
    if (problem != null) {
      setState(() => _error = explainTextError(problem));
      return;
    }
    setState(() {
      _files.clear();
      _pendingText = res;
      _error = null;
    });
  }

  Future<void> _pasteClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Nothing to paste from clipboard.')),
      );
      return;
    }
    final problem = textBodyProblem(text);
    if (problem != null) {
      setState(() => _error = explainTextError(problem));
      return;
    }
    setState(() {
      _files.clear();
      _pendingText = text;
      _error = null;
    });
  }

  Future<void> _onDrop(DropDoneDetails details) async {
    final added = <SendSource>[];
    var skipped = const SkippedFiles();
    for (final f in details.files) {
      try {
        final r = await sendSourcesFromPath(f.path);
        added.addAll(r.files);
        skipped = skipped + r.skipped;
      } catch (_) {
        skipped = skipped + const SkippedFiles(unreadable: 1);
      }
    }
    if (!mounted) return;
    setState(() {
      _dragging = false;
      _pendingText = null;
      _files.addAll(added);
      _error = skipped.total == 0 ? null : skipped.messages.join('\n');
    });
  }

  Future<void> _sendToDevice(NearbyDevice d) async {
    final trust = trustOfNearby(d);
    if (trust == DisplayTrust.identityChanged ||
        trust == DisplayTrust.revoked) {
      await startPairingFlow(context, d.host, d.port, peerName: d.name);
      return;
    }

    final engine = AppScope.of(context).engine;
    final messenger = ScaffoldMessenger.of(context);

    // Pending text flow
    final text = _pendingText;
    if (text != null) {
      final trusted = d.trusted;
      if (trusted == null || !trusted.isTrusted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              'Send a file once or connect to ${d.name} before sending text.',
            ),
          ),
        );
        return;
      }
      setState(() => _sendingDeviceId = d.deviceId);
      try {
        await engine.sendText(trusted, text, host: d.host, port: d.port);
        if (!mounted) return;
        setState(() => _pendingText = null);
        messenger.showSnackBar(
          SnackBar(content: Text('Text sent to ${d.name}.')),
        );
      } on TextSendException catch (e) {
        if (mounted) setState(() => _error = explainTextError(e.reason));
      } catch (e) {
        engine.recordException('text_send', e);
        if (mounted) setState(() => _error = explainTextError('failed'));
      } finally {
        if (mounted) setState(() => _sendingDeviceId = null);
      }
      return;
    }

    // 1-tap send: if nothing is staged yet, pick files first then send right away.
    List<SendSource> toSend = List.of(_files);
    if (toSend.isEmpty) {
      final picked = await _pickFiles();
      if (picked.isEmpty || !mounted) return;
      toSend = List.of(_files);
    }

    HapticFeedback.lightImpact();
    setState(() => _sendingDeviceId = d.deviceId);
    try {
      final job = await sendToNearbyFlow(context, d, toSend);
      if (job == null || !mounted) return;
      setState(_files.clear);
      if (job.queued) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Added to queue. Starts when the current send finishes.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sendingDeviceId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = AppScope.of(context).engine;
    final theme = Theme.of(context);
    final b = theme.brightness;
    final isDesktop =
        MediaQuery.sizeOf(context).width >= IdLayout.desktopBreakpoint;
    final accent = b == Brightness.dark
        ? IdColors.accentBlue
        : IdColors.linkLight;

    final body = ListenableBuilder(
      listenable: engine,
      builder: (context, _) {
        final activeJobs = engine.jobs.where((j) => j.isActive).toList();
        final recentJobs = engine.jobs
            .where((j) => !j.isActive)
            .take(3)
            .toList();
        final hasSelection = _files.isNotEmpty || _pendingText != null;

        return SafeArea(
          bottom: false,
          child: PageBody(
            maxWidth: isDesktop ? 820 : IdLayout.maxContentWidth,
            children: [
              // Clean header row
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: IdSpacing.sm,
                runSpacing: IdSpacing.xs,
                children: [
                  Text(
                    isDesktop ? 'Send' : 'Isekai Drop',
                    style: theme.textTheme.headlineSmall,
                  ),
                  NetworkStatusLine(load: widget.networkLoad),
                ],
              ),
              const SizedBox(height: IdSpacing.md),

              // Quick Pick Row: 5 equal tiles on normal phones; wrap cleanly on narrow/large-text
              if (isDesktop ||
                  MediaQuery.sizeOf(context).width < 360 ||
                  MediaQuery.textScalerOf(context).scale(1) > 1.15)
                Wrap(
                  spacing: IdSpacing.sm,
                  runSpacing: IdSpacing.sm,
                  children: [
                    _QuickPickButton(
                      key: const ValueKey('pick-files'),
                      icon: Icons.insert_drive_file_outlined,
                      label: 'Files',
                      onTap: _picking ? null : () => unawaited(_pickFiles()),
                    ),
                    _QuickPickButton(
                      key: const ValueKey('pick-photos'),
                      icon: Icons.photo_library_outlined,
                      label: 'Photos',
                      onTap: _picking ? null : () => unawaited(_pickFiles()),
                    ),
                    if (canPickFolder)
                      _QuickPickButton(
                        key: const ValueKey('pick-folder'),
                        icon: Icons.folder_outlined,
                        label: 'Folder',
                        onTap: _picking ? null : () => unawaited(_pickFolder()),
                      ),
                    _QuickPickButton(
                      key: const ValueKey('pick-text'),
                      icon: Icons.short_text_rounded,
                      label: 'Text',
                      onTap: () => unawaited(_composeText()),
                    ),
                    _QuickPickButton(
                      key: const ValueKey('pick-paste'),
                      icon: Icons.content_paste_rounded,
                      label: 'Paste',
                      onTap: () => unawaited(_pasteClipboard()),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: _QuickPickTile(
                        key: const ValueKey('pick-files'),
                        icon: Icons.insert_drive_file_outlined,
                        label: 'Files',
                        onTap: _picking ? null : () => unawaited(_pickFiles()),
                      ),
                    ),
                    const SizedBox(width: IdSpacing.sm),
                    Expanded(
                      child: _QuickPickTile(
                        key: const ValueKey('pick-photos'),
                        icon: Icons.photo_library_outlined,
                        label: 'Photos',
                        onTap: _picking ? null : () => unawaited(_pickFiles()),
                      ),
                    ),
                    if (canPickFolder) ...[
                      const SizedBox(width: IdSpacing.sm),
                      Expanded(
                        child: _QuickPickTile(
                          key: const ValueKey('pick-folder'),
                          icon: Icons.folder_outlined,
                          label: 'Folder',
                          onTap: _picking
                              ? null
                              : () => unawaited(_pickFolder()),
                        ),
                      ),
                    ],
                    const SizedBox(width: IdSpacing.sm),
                    Expanded(
                      child: _QuickPickTile(
                        key: const ValueKey('pick-text'),
                        icon: Icons.short_text_rounded,
                        label: 'Text',
                        onTap: () => unawaited(_composeText()),
                      ),
                    ),
                    const SizedBox(width: IdSpacing.sm),
                    Expanded(
                      child: _QuickPickTile(
                        key: const ValueKey('pick-paste'),
                        icon: Icons.content_paste_rounded,
                        label: 'Paste',
                        onTap: () => unawaited(_pasteClipboard()),
                      ),
                    ),
                  ],
                ),

              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: IdSpacing.sm),
                  child: Text(
                    _error!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: idStatus(context).danger,
                    ),
                  ),
                ),

              // Selected Items Tray (compact removable chips)
              if (hasSelection) ...[
                const SizedBox(height: IdSpacing.md),
                Container(
                  key: const ValueKey('selected-tray'),
                  padding: const EdgeInsets.all(IdSpacing.md),
                  decoration: BoxDecoration(
                    color: IdGlass.fill(b),
                    borderRadius: BorderRadius.circular(IdRadii.card),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _pendingText != null
                                  ? 'Text ready to send'
                                  : '${formatCount(_files.length, 'file')} · ${formatBytes(_totalBytes)}',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            onPressed: () => setState(() {
                              _files.clear();
                              _pendingText = null;
                            }),
                            child: const Text('Clear'),
                          ),
                        ],
                      ),
                      const SizedBox(height: IdSpacing.xs),
                      if (_pendingText != null)
                        InputChip(
                          label: Text(
                            _pendingText!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onDeleted: () => setState(() => _pendingText = null),
                        )
                      else
                        Wrap(
                          spacing: IdSpacing.xs,
                          runSpacing: IdSpacing.xs,
                          children: [
                            for (var i = 0; i < _files.length && i < 12; i++)
                              InputChip(
                                label: Text(
                                  _files[i].name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onDeleted: () =>
                                    setState(() => _files.removeAt(i)),
                              ),
                            if (_files.length > 12)
                              Chip(label: Text('+${_files.length - 12} more')),
                          ],
                        ),
                      const SizedBox(height: IdSpacing.xs),
                      Text(
                        'Tap a nearby device below to send right away.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],

              // Active transfer progress cards (1 clean card each)
              for (final job in activeJobs) ...[
                const SizedBox(height: IdSpacing.md),
                _InlineTransferCard(job: job),
              ],

              const SizedBox(height: IdSpacing.lg),

              // Nearby devices section
              const IdSectionHeader('Nearby devices'),

              if (engine.nearby.isEmpty)
                Container(
                  padding: const EdgeInsets.all(IdSpacing.md),
                  decoration: BoxDecoration(
                    color: IdGlass.fill(b),
                    borderRadius: BorderRadius.circular(IdRadii.card),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DiscoveryHint(engine: engine),
                      if (isDesktop &&
                          !(Platform.isAndroid || Platform.isIOS))
                        Padding(
                          padding: const EdgeInsets.only(top: IdSpacing.sm),
                          child: Text(
                            'Tip: drag and drop files anywhere in this window to stage them.',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                    ],
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.all(IdSpacing.sm),
                  decoration: BoxDecoration(
                    color: IdGlass.fill(b),
                    borderRadius: BorderRadius.circular(IdRadii.card),
                  ),
                  child: NearbyDevicesView(
                    devices: engine.nearby,
                    onTap: (d) {
                      if (_sendingDeviceId != null) return;
                      unawaited(_sendToDevice(d));
                    },
                  ),
                ),

              // Rejected-key security banner (ONLY shown when a known device's key changed)
              if (engine.rejectedPeer case final r?) ...[
                const SizedBox(height: IdSpacing.md),
                SectionCard(
                  key: const ValueKey('rejected-peer'),
                  title: 'Device key changed',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '"${r.name}" tried to connect with a different key than '
                        'before. Accept again only if you reinstalled or reset Isekai Drop on it.',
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
                                unawaited(
                                  startPairingFlow(
                                    context,
                                    n.host,
                                    n.port,
                                    peerName: n.name,
                                  ),
                                );
                              }
                            },
                            child: const Text('Pair again'),
                          ),
                          TextButton(
                            onPressed: engine.dismissRejectedPeer,
                            child: const Text('Dismiss'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],

              // Interrupted sends resume strip
              if (engine.interruptedSends.isNotEmpty) ...[
                const SizedBox(height: IdSpacing.md),
                SectionCard(
                  title: 'Resume interrupted sends',
                  child: Column(
                    children: [
                      for (final s in engine.interruptedSends)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          minTileHeight: IdLayout.minTouchTarget,
                          leading: const Icon(Icons.restore_rounded),
                          title: Text('To ${s.peerName}'),
                          subtitle: Text(
                            '${formatCount(s.fileCount, 'file')} · ${formatBytes(s.totalBytes)}',
                          ),
                          trailing: TextButton(
                            onPressed: () => unawaited(engine.retrySaved(s.id)),
                            child: const Text('Resume'),
                          ),
                        ),
                    ],
                  ),
                ),
              ],

              // Subtle recent finished jobs (session)
              if (recentJobs.isNotEmpty && activeJobs.isEmpty) ...[
                const SizedBox(height: IdSpacing.md),
                IdSectionHeader(
                  'Recent',
                  trailing: TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: engine.clearFinishedJobs,
                    child: const Text('Clear'),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: IdSpacing.md,
                    vertical: IdSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: IdGlass.fill(b),
                    borderRadius: BorderRadius.circular(IdRadii.card),
                  ),
                  child: Column(
                    children: [
                      for (final j in recentJobs)
                        ListenableBuilder(
                          listenable: j,
                          builder: (context, _) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            minTileHeight: IdLayout.minTouchTarget,
                            leading: Icon(
                              j.state == JobState.completed
                                  ? Icons.check_circle_rounded
                                  : Icons.error_outline_rounded,
                              color: j.state == JobState.completed
                                  ? idStatus(context).success
                                  : idStatus(context).danger,
                              size: 20,
                            ),
                            title: Text(
                              '${j.direction == JobDirection.sending ? 'To' : 'From'} ${j.peerName}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${jobStatusLabel(j)} · ${formatBytes(j.totalBytes)}',
                            ),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => TransferScreen(job: j),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: IdSpacing.lg),

              // Calm fallback button at bottom: QR + Share via Link
              Center(
                child: TextButton.icon(
                  key: const ValueKey('cant-see-device'),
                  onPressed: () => showCantSeeDeviceSheet(
                    context,
                    stagedFiles: List.of(_files),
                    onPickFilesFirst: _pickFiles,
                  ),
                  icon: Icon(
                    Icons.help_outline_rounded,
                    size: 18,
                    color: accent,
                  ),
                  label: Text(
                    'Can\'t see your device?',
                    style: TextStyle(
                      color: accent,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),

              if (Platform.isIOS)
                Padding(
                  padding: const EdgeInsets.only(top: IdSpacing.xs),
                  child: Text(
                    'Keep Isekai Drop open while sending or receiving on iPhone.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                ),

              const SizedBox(height: IdSpacing.lg),
            ],
          ),
        );
      },
    );

    if (!isDesktop) return body;

    // Desktop drag-and-drop anywhere onto the Send window immediately stages files.
    return DropTarget(
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: _onDrop,
      child: Stack(
        children: [
          body,
          if (_dragging)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  margin: const EdgeInsets.all(IdSpacing.md),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(IdRadii.panel),
                    border: Border.all(color: accent, width: 2),
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.file_download_rounded,
                        size: 40,
                        color: accent,
                      ),
                      const SizedBox(height: IdSpacing.sm),
                      Text(
                        'Drop to send',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _QuickPickTile extends StatelessWidget {
  const _QuickPickTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final b = theme.brightness;
    final accent = IdColors.accentFor(b);
    return Material(
      color: IdGlass.fill(b),
      borderRadius: BorderRadius.circular(IdRadii.sm),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 62),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: accent),
                const SizedBox(height: IdSpacing.xs),
                Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickPickButton extends StatelessWidget {
  const _QuickPickButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final accent = b == Brightness.dark
        ? IdColors.accentBlue
        : IdColors.linkLight;
    return Material(
      color: IdGlass.fill(b),
      borderRadius: BorderRadius.circular(IdRadii.sm),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: accent),
              const SizedBox(width: 6),
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InlineTransferCard extends StatelessWidget {
  const _InlineTransferCard({required this.job});

  final TransferJob job;

  String _fmtLeft(Duration d) {
    if (d.inHours > 0) return '${d.inHours}h ${d.inMinutes % 60}m left';
    if (d.inMinutes > 0) return '${d.inMinutes}m ${d.inSeconds % 60}s left';
    return '${d.inSeconds}s left';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final b = theme.brightness;
    final accent = b == Brightness.dark
        ? IdColors.accentBlue
        : IdColors.linkLight;
    final danger = idStatus(context).danger;

    return ListenableBuilder(
      listenable: job,
      builder: (context, _) {
        final speed = job.currentSpeed;
        final left = job.timeLeft;
        final statusLine = [
          if (job.paused)
            'Paused'
          else if (job.pausedByPeer)
            'Paused by ${job.peerName}'
          else if (job.state == JobState.waiting)
            (job.direction == JobDirection.sending
                ? 'Waiting for ${job.peerName}'
                : 'Starting...')
          else if (speed != null)
            formatSpeed(speed)
          else
            'Starting...',
          if (left != null && !job.paused && !job.pausedByPeer) _fmtLeft(left),
        ].join(' · ');

        return Material(
          key: ValueKey('inline-transfer-${job.id}'),
          color: IdGlass.fill(b),
          borderRadius: BorderRadius.circular(IdRadii.card),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => TransferScreen(job: job)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(IdSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          jobTitle(job.fileNames, job.fileCount),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: IdSpacing.sm),
                      Text(
                        '${(job.progress * 100).floor()}%',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: accent,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: IdSpacing.sm),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: job.state == JobState.waiting
                          ? null
                          : job.progress,
                      minHeight: 6,
                    ),
                  ),
                  const SizedBox(height: IdSpacing.sm),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          statusLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      if (job.canPause)
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          onPressed: job.paused ? job.resume : job.pause,
                          child: Text(job.paused ? 'Resume' : 'Pause'),
                        ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: danger,
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: job.cancel,
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
