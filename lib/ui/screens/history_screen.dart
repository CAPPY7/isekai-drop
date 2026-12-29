import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import '../../engine/transfer_engine.dart';
import '../app_scope.dart';
import '../file_actions.dart';
import '../shell_nav.dart';
import '../theme/design_tokens.dart';
import '../widgets/common.dart';

/// OS-aware label for revealing a received file in the system file manager.
String historyRevealFolderLabel([String? os]) =>
    switch (os ?? Platform.operatingSystem) {
      'macos' => 'Reveal in Finder',
      'windows' => 'Show in File Explorer',
      _ => 'Show in Folder',
    };

/// Real, saved transfer history (this device only). No file contents.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  Future<bool> _ask(BuildContext context, String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: idDangerButton(Theme.of(context).colorScheme),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final history = scope.engine.history;
    if (history == null) {
      return const PageBody(
        children: [
          StateMessage(
            icon: Icons.history,
            title: 'History is not available',
            message: 'This device could not open its history file.',
          ),
        ],
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge([history, scope.settings]),
      builder: (context, _) {
        final list = history.entries;
        final showNames = scope.settings.historyFileNames;
        final isDesktop =
            MediaQuery.sizeOf(context).width >= IdLayout.desktopBreakpoint;
        final subtitle =
            'Saved on this device only. File contents are never stored.';
        return PageBody(
          maxWidth: isDesktop ? 960 : null,
          title: 'History',
          subtitle: subtitle,
          headerTrailing: list.isNotEmpty
              ? OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: idStatus(context).danger,
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  onPressed: () async {
                    if (await _ask(
                      context,
                      'Clear history?',
                      'All entries will be removed. Your files are not deleted.',
                    )) {
                      await history.clear();
                    }
                  },
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Clear history'),
                )
              : null,
          children: [
            if (!isDesktop) ...[
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: IdSpacing.md),
            ],
            if (list.isEmpty)
              SectionCard(
                child: StateMessage(
                  icon: Icons.history_rounded,
                  title: 'No transfers yet',
                  message: 'Files you send or receive will appear here.',
                  action: OutlinedButton.icon(
                    onPressed: () => shellTabRequest.value = ShellTab.send,
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: const Text('Send a file'),
                  ),
                ),
              ),
            for (final t in list)
              GestureDetector(
                onSecondaryTapDown: isDesktop
                    ? (details) => _showHistoryMenu(
                        context,
                        details.globalPosition,
                        t,
                        history,
                      )
                    : null,
                child: Card(
                  child: ExpansionTile(
                    minTileHeight: IdLayout.minTouchTarget,
                    leading: Icon(
                      t.direction == HistoryDirection.sent
                          ? Icons.north_east
                          : Icons.south_west,
                    ),
                    title: isDesktop
                        ? Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${t.direction == HistoryDirection.sent ? 'Sent to' : 'Received from'} ${t.peerName}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: IdSpacing.sm),
                              Text(
                                formatTime(t.createdAt.toLocal()),
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                              ),
                            ],
                          )
                        : Text(
                            '${t.direction == HistoryDirection.sent ? 'Sent to' : 'Received from'} ${t.peerName}',
                          ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              _outcomeIcon(t.outcome),
                              size: 16,
                              color: _outcomeColor(context, t.outcome),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                '${_outcome(t.outcome)} · ${formatCount(t.fileCount, 'file')} · ${formatBytes(t.totalBytes)}',
                                style: const TextStyle(
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (!isDesktop) Text(formatTime(t.createdAt.toLocal())),
                      ],
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(
                      IdSpacing.md,
                      0,
                      IdSpacing.md,
                      IdSpacing.md,
                    ),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (t.message != null) Text(t.message!),
                      Text('Moved: ${formatBytes(t.bytesDone)}'),
                      if (t.resumedBytes > 0)
                        Text(
                          'Continued an earlier attempt: ${formatBytes(t.resumedBytes)} were already there.',
                        ),
                      if (t.destination != null)
                        Text('Saved to: ${t.destination}'),
                      if (showNames && t.fileNames.isNotEmpty) ...[
                        const SizedBox(height: IdSpacing.xs),
                        for (final n in t.fileNames.take(20))
                          Text('- $n', overflow: TextOverflow.ellipsis),
                        if (t.fileNames.length > 20)
                          Text('...and ${t.fileNames.length - 20} more'),
                      ],
                      // D4: the folder received files went to.
                      if (t.direction == HistoryDirection.received &&
                          t.destination != null &&
                          savedFileActions.canOpen)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(
                                0,
                                IdLayout.minTouchTarget,
                              ),
                            ),
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              if (!await savedFileActions.openFolder(
                                t.destination!,
                              )) {
                                messenger.showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'The folder could not be opened.',
                                    ),
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.folder_open),
                            label: const Text('Show folder'),
                          ),
                        ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: idStatus(context).danger,
                          ),
                          onPressed: () async {
                            if (await _ask(
                              context,
                              'Delete this entry?',
                              'Only the history entry is removed. Your files are not deleted.',
                            )) {
                              await history.remove(t.id);
                            }
                          },
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Delete entry'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (list.isNotEmpty && !isDesktop) ...[
              const SizedBox(height: IdSpacing.xs),
              Center(
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: idStatus(context).danger,
                  ),
                  onPressed: () async {
                    if (await _ask(
                      context,
                      'Clear history?',
                      'All entries will be removed. Your files are not deleted.',
                    )) {
                      await history.clear();
                    }
                  },
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('Clear history'),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Future<void> _showHistoryMenu(
    BuildContext context,
    Offset position,
    HistoryEntry t,
    HistoryStore history,
  ) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final canOpen =
        t.direction == HistoryDirection.received &&
        t.destination != null &&
        savedFileActions.canOpen;
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(position.dx, position.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: [
        if (canOpen)
          const PopupMenuItem(value: 'open', child: Text('Open file')),
        if (canOpen)
          PopupMenuItem(
            value: 'folder',
            child: Text(historyRevealFolderLabel()),
          ),
        const PopupMenuItem(value: 'remove', child: Text('Remove')),
      ],
    );
    if (!context.mounted || action == null) return;
    if (action == 'open' && t.destination != null) {
      await savedFileActions.open(t.destination!);
    } else if (action == 'folder' && t.destination != null) {
      await savedFileActions.openFolder(t.destination!);
    } else if (action == 'remove') {
      await history.remove(t.id);
    }
  }

  static String _outcome(HistoryOutcome o) => switch (o) {
    HistoryOutcome.completed => 'Completed',
    HistoryOutcome.failed => 'Failed',
    HistoryOutcome.cancelled => 'Cancelled',
  };

  static IconData _outcomeIcon(HistoryOutcome o) => switch (o) {
    HistoryOutcome.completed => Icons.check_circle_outline,
    HistoryOutcome.failed => Icons.error_outline,
    HistoryOutcome.cancelled => Icons.cancel_outlined,
  };

  static Color _outcomeColor(BuildContext context, HistoryOutcome o) =>
      switch (o) {
        HistoryOutcome.completed => idStatus(context).success,
        HistoryOutcome.failed => idStatus(context).danger,
        HistoryOutcome.cancelled => Theme.of(
          context,
        ).colorScheme.onSurfaceVariant,
      };
}
