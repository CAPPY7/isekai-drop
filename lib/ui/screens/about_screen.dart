import 'package:flutter/material.dart';

import '../../engine/platform_engine.dart' show currentBuildNumber;
import '../diag_report.dart';
import '../theme/design_tokens.dart';
import '../widgets/common.dart';

/// Clean About screen: version and open-source licences only.
/// Contains no external repository links or raw key dumps.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key, this.buildNumber = currentBuildNumber});

  final Future<String?> Function() buildNumber;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: PageBody(
        children: [
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(IdRadii.sm),
                      child: Image.asset(
                        'assets/icon/icon.png',
                        width: 44,
                        height: 44,
                        errorBuilder: (_, _, _) => Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: IdColors.primaryFill,
                            borderRadius: BorderRadius.circular(IdRadii.sm),
                          ),
                          child: const Icon(
                            Icons.swap_horiz_rounded,
                            color: IdColors.primaryOnFill,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: IdSpacing.gap),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Isekai Drop',
                            style: theme.textTheme.titleMedium,
                          ),
                          Text(
                            'Version $kAppVersion',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: IdSpacing.md),
                FutureBuilder<String?>(
                  future: buildNumber(),
                  builder: (context, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return const SizedBox.shrink();
                    }
                    final b = snap.data;
                    return Text(
                      b == null || b.isEmpty ? 'Local build' : 'Build $b',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    );
                  },
                ),
                const SizedBox(height: IdSpacing.xs),
                Text(
                  'Private, encrypted file sharing directly between your devices.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: IdSpacing.sm),
                const IdRowDivider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: IdLayout.minTouchTarget,
                  leading: const Icon(Icons.gavel_outlined, size: 22),
                  title: const Text('View licences'),
                  subtitle: const Text('Third-party packages used in this app'),
                  trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: 'Isekai Drop',
                    applicationVersion: kAppVersion,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
