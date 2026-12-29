import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../diag_report.dart' show kAppVersion;
import '../guides/guides.dart';
import '../theme/design_tokens.dart';
import '../widgets/common.dart';
import 'about_screen.dart';
import 'fast_direct_screen.dart';

/// Tidy grouped Settings following `DESIGN.md`: General, Transfers, Help & About.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.onTrusted});

  final VoidCallback? onTrusted;

  Future<void> _editName(BuildContext context) async {
    final settings = AppScope.of(context).settings;
    final res = await showTextInputDialog(
      context,
      title: 'Device name',
      initialValue: settings.deviceName,
      hintText: 'Name shown to nearby devices',
      primaryLabel: 'Save',
      maxLength: 40,
    );
    if (res != null && res.isNotEmpty) await settings.setDeviceName(res);
  }

  Future<void> _setAuto(BuildContext context, bool on) async {
    final settings = AppScope.of(context).settings;
    if (!on) return settings.setAutoReceiveVerified(false);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Turn on auto-accept?'),
        content: const Text(
          'Trusted devices will be able to send files without asking first. '
          'You can turn this off anytime.',
        ),
        actions: [
          DialogActionRow(
            secondaryLabel: 'Cancel',
            onSecondary: () => Navigator.pop(c, false),
            primaryLabel: 'Turn on',
            onPrimary: () => Navigator.pop(c, true),
            minHeight: IdLayout.minTouchTarget,
          ),
        ],
      ),
    );
    if (ok == true) await settings.setAutoReceiveVerified(true);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final settings = scope.settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final theme = Theme.of(context);

        final generalSection = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const IdSectionHeader('General'),
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: IdLayout.minTouchTarget,
                    title: const Text('Device name'),
                    subtitle: Text(settings.deviceName),
                    trailing: const Icon(
                      Icons.edit_outlined,
                      size: 20,
                      semanticLabel: 'Rename',
                    ),
                    onTap: () => _editName(context),
                  ),
                  const IdRowDivider(),
                  SettingSwitch(
                    value: settings.visibleOnNetwork,
                    onChanged: (v) => settings.setVisibleOnNetwork(v),
                    title: 'Visible to nearby devices',
                    summary: 'Others on this Wi-Fi can find you',
                  ),
                  const IdRowDivider(),
                  Padding(
                    padding: const EdgeInsets.only(
                      top: IdSpacing.xs,
                      bottom: IdSpacing.sm,
                    ),
                    child: Text(
                      'Appearance',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ThemeMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'System',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Dark',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Light',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                        ),
                      ],
                      selected: {settings.themeMode},
                      onSelectionChanged: (s) => settings.setThemeMode(s.first),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        final transfersSection = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const IdSectionHeader('Transfers'),
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SettingSwitch(
                    value: settings.autoReceiveVerified,
                    onChanged: (v) => _setAuto(context, v),
                    title: 'Auto-accept from trusted devices',
                    summary: 'Skip the prompt for trusted devices',
                  ),
                  const IdRowDivider(),
                  SettingSwitch(
                    value: settings.requireCodeCheck,
                    onChanged: (v) => settings.setRequireCodeCheck(v),
                    title: 'Require code check for new devices',
                    summary: 'Compare a 16-digit code first',
                  ),
                  if (onTrusted != null) ...[
                    const IdRowDivider(),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      minTileHeight: IdLayout.minTouchTarget,
                      leading: const Icon(Icons.devices_rounded, size: 22),
                      title: const Text('Trusted devices'),
                      subtitle: ListenableBuilder(
                        listenable: scope.engine,
                        builder: (context, _) {
                          final count = scope.engine.trustedDevices
                              .where((d) => d.isTrusted)
                              .length;
                          return Text(
                            count == 0
                                ? 'None yet'
                                : formatCount(count, 'device'),
                            style: const TextStyle(
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          );
                        },
                      ),
                      trailing: const Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                      ),
                      onTap: onTrusted,
                    ),
                  ],
                  if (scope.engine.canHostDirect) ...[
                    const IdRowDivider(),
                    const FastDirectSetting(),
                  ],
                  const IdRowDivider(),
                  ListenableBuilder(
                    listenable: scope.engine,
                    builder: (context, _) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      minTileHeight: IdLayout.minTouchTarget,
                      leading: const Icon(Icons.folder_outlined, size: 22),
                      title: const Text('Save location'),
                      subtitle: Text(scope.engine.receiveLocationNote),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        final helpSection = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const IdSectionHeader('Help & about'),
            SectionCard(
              child: Column(
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: IdLayout.minTouchTarget,
                    leading: const Icon(Icons.help_outline_rounded, size: 22),
                    title: const Text('Help & guides'),
                    subtitle: const Text('Hotspot and permissions'),
                    trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const GuidesScreen(),
                      ),
                    ),
                  ),
                  const IdRowDivider(),
                  ListTile(
                    key: const Key('settings-version'),
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: IdLayout.minTouchTarget,
                    leading: const Icon(Icons.info_outline_rounded, size: 22),
                    title: const Text('About Isekai Drop'),
                    subtitle: const Text('Version $kAppVersion'),
                    trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const AboutScreen(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        final wideGrid = MediaQuery.sizeOf(context).width >= 960;
        return PageBody(
          title: 'Settings',
          children: wideGrid
              ? [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            generalSection,
                            const SizedBox(height: IdSpacing.sm),
                            helpSection,
                          ],
                        ),
                      ),
                      const SizedBox(width: IdSpacing.lg),
                      Expanded(child: transfersSection),
                    ],
                  ),
                ]
              : [
                  generalSection,
                  const SizedBox(height: IdSpacing.xs),
                  transfersSection,
                  const SizedBox(height: IdSpacing.xs),
                  helpSection,
                ],
        );
      },
    );
  }
}
