import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../theme/design_tokens.dart';
import '../widgets/common.dart';
import '../widgets/device_widgets.dart';

/// Phone tab: pair a device, and the devices this phone already trusts.
class DevicesScreen extends StatelessWidget {
  const DevicesScreen({
    super.key,
    required this.onConnect,
    required this.onTrusted,
  });

  final VoidCallback onConnect;
  final VoidCallback onTrusted;

  @override
  Widget build(BuildContext context) {
    final engine = AppScope.of(context).engine;
    return ListenableBuilder(
      listenable: engine,
      builder: (context, _) {
        final saved = engine.trustedDevices;
        return PageBody(
          children: [
            Text(
              'PAIR',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                letterSpacing: 1.2,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: IdSpacing.sm),
            ListTile(
              contentPadding: EdgeInsets.zero,
              minTileHeight: IdLayout.minTouchTarget,
              leading: const Icon(Icons.qr_code_2_outlined),
              title: const Text('Pair with a QR code'),
              trailing: const Icon(Icons.chevron_right),
              onTap: onConnect,
            ),
            const SizedBox(height: IdSpacing.lg),
            Text(
              'TRUSTED',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                letterSpacing: 1.2,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: IdSpacing.sm),
            if (saved.isEmpty)
              const EmptyLine(
                icon: Icons.phone_android,
                text: 'No trusted devices yet',
              )
            else
              SectionCard(
                title: 'Saved trusted devices',
                trailing: TextButton(
                  onPressed: onTrusted,
                  child: const Text('Manage'),
                ),
                child: Column(
                  children: [
                    for (final d in saved)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        minTileHeight: IdLayout.minTouchTarget,
                        leading: Icon(platformIcon(d.platform)),
                        title: Text(d.name),
                        subtitle: TrustBadge(trust: trustOf(d)),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
