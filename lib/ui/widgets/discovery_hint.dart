import 'dart:async';

import 'package:flutter/material.dart';

import '../../engine/transfer_engine.dart';
import '../theme/design_tokens.dart';
import '../ui_env.dart';
import 'common.dart';

/// Calm single-surface empty state while searching for nearby devices.
/// After [hintAfter], offers a quiet refresh action — no nested boxes and
/// no duplicate QR buttons (those live in "Can't see your device?").
class DiscoveryHint extends StatefulWidget {
  const DiscoveryHint({
    super.key,
    required this.engine,
    this.hintAfter = const Duration(seconds: 8),
  });

  final TransferEngine engine;
  final Duration hintAfter;

  @override
  State<DiscoveryHint> createState() => _DiscoveryHintState();
}

class _DiscoveryHintState extends State<DiscoveryHint> {
  Timer? _t;
  bool _showHint = false;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  void _arm() {
    _t?.cancel();
    _t = Timer(widget.hintAfter, () {
      if (mounted) setState(() => _showHint = true);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  void _searchAgain() {
    setState(() => _showHint = false);
    _arm();
    unawaited(widget.engine.scanNetwork());
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.engine;
    final theme = Theme.of(context);
    final animate =
        UiEnv.of(context).animations &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    final line = EmptyLine(
      leading: animate && (!_showHint || e.scanning)
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(
              Icons.devices_rounded,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
      text: e.scanning
          ? 'Searching this network...'
          : (e.discoveryError ??
                (_showHint
                    ? 'No nearby devices found yet'
                    : 'Looking for nearby devices...')),
    );
    if (!_showHint || e.scanning) return line;
    return Column(
      key: const ValueKey('discovery-hint'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        line,
        Padding(
          padding: const EdgeInsets.only(left: 26, top: IdSpacing.xs),
          child: Text(
            'Make sure both devices are on the same Wi-Fi and have Isekai Drop open.',
            style: theme.textTheme.bodySmall,
          ),
        ),
        const SizedBox(height: IdSpacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(
                horizontal: IdSpacing.md,
                vertical: IdSpacing.sm,
              ),
            ),
            onPressed: _searchAgain,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Search again'),
          ),
        ),
      ],
    );
  }
}
