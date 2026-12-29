import 'package:flutter/material.dart';

import '../../engine/platform_engine.dart' show ConnectionInfo;
import '../theme/design_tokens.dart';
import '../ui_env.dart';
import 'wifi_band.dart';

class DesktopNavItem {
  const DesktopNavItem(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// Solid docked left sidebar for macOS, Windows, and Linux desktop layouts.
class DesktopSidebar extends StatefulWidget {
  const DesktopSidebar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.networkLoad,
  });

  final List<DesktopNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Future<ConnectionInfo> Function()? networkLoad;

  @override
  State<DesktopSidebar> createState() => _DesktopSidebarState();
}

class _DesktopSidebarState extends State<DesktopSidebar> {
  ConnectionInfo? _info;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final load =
        widget.networkLoad ??
        (UiEnv.of(context).readPlatform ? readConnectionInfoSafe : null);
    load?.call().then((i) {
      if (mounted) setState(() => _info = i);
    }, onError: (_) {});
  }

  static Future<ConnectionInfo> readConnectionInfoSafe() async {
    return NetworkStatusLine.defaultLoad();
  }

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final sidebarBg = IdColors.sidebarFor(b);
    final border = IdGlass.border(b);

    final (statusLabel, isOffline) = _compactStatus(_info);
    final statusDot = isOffline ? idStatus(context).warning : IdColors.ready(b);

    return Container(
      key: const ValueKey('desktop-sidebar'),
      width: IdLayout.sidebarWidth,
      decoration: BoxDecoration(
        color: sidebarBg,
        border: Border(right: BorderSide(color: border, width: 0.6)),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                IdSpacing.md,
                IdSpacing.lg,
                IdSpacing.md,
                IdSpacing.md,
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(IdRadii.sm),
                    child: Image.asset(
                      'assets/icon/icon.png',
                      width: 32,
                      height: 32,
                      errorBuilder: (_, _, _) => Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: IdColors.primaryFill,
                          borderRadius: BorderRadius.circular(IdRadii.sm),
                        ),
                        child: const Icon(
                          Icons.swap_horiz_rounded,
                          size: 18,
                          color: IdColors.primaryOnFill,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: IdSpacing.gap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Isekai Drop',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: statusDot,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  statusLabel,
                                  maxLines: 1,
                                  softWrap: false,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Divider(color: border, height: 1, thickness: 0.6),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                IdSpacing.sm,
                IdSpacing.gap,
                IdSpacing.sm,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < widget.items.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: IdSpacing.xs),
                      child: _SidebarNavRow(
                        item: widget.items[i],
                        selected: i == widget.selectedIndex,
                        onTap: () => widget.onSelected(i),
                      ),
                    ),
                ],
              ),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }

  static (String, bool) _compactStatus(ConnectionInfo? i) {
    if (i == null) return ('Ready', false);
    final (text, problem, _) = networkStatus(i);
    if (i.method.startsWith('No network') ||
        i.method.startsWith('Mobile data')) {
      return ('Offline', true);
    }
    if (text.contains('Hotspot')) return ('Hotspot', false);
    if (i.ethernet) return ('Ethernet', false);
    final band = wifiBandLabel(i.frequencyMhz);
    if (band != null) return ('Wi-Fi · $band', problem);
    if (i.method.startsWith('Wi-Fi')) return ('Connected', false);
    return ('Connected', false);
  }
}

class _SidebarNavRow extends StatefulWidget {
  const _SidebarNavRow({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final DesktopNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SidebarNavRow> createState() => _SidebarNavRowState();
}

class _SidebarNavRowState extends State<_SidebarNavRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final scheme = Theme.of(context).colorScheme;
    final accent = IdColors.accentFor(b);
    final bg = widget.selected
        ? accent.withValues(alpha: b == Brightness.dark ? 0.18 : 0.12)
        : _hover
        ? IdColors.hoverFor(b)
        : Colors.transparent;
    final fg = widget.selected
        ? (b == Brightness.dark ? IdColors.darkOnSurface : accent)
        : (_hover ? scheme.onSurface : scheme.onSurfaceVariant);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(IdRadii.sm),
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: IdMotion.fast,
            curve: IdMotion.curve,
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: IdSpacing.gap),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(IdRadii.sm),
            ),
            child: Row(
              children: [
                Icon(
                  widget.selected ? widget.item.selectedIcon : widget.item.icon,
                  size: 20,
                  color: widget.selected ? accent : fg,
                ),
                const SizedBox(width: IdSpacing.gap),
                Expanded(
                  child: Text(
                    widget.item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: widget.selected
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: fg,
                    ),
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
