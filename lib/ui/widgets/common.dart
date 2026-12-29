import 'package:flutter/material.dart';

import '../theme/design_tokens.dart';

/// Rounded card with a title.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    this.title,
    required this.child,
    this.trailing,
  });

  /// Null hides the header (a screen can put its own label above the card).
  final String? title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    return Padding(
      padding: const EdgeInsets.only(bottom: IdSpacing.cardGap),
      child: Material(
        color: IdGlass.fill(b),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(IdRadii.card),
        ),
        child: Padding(
          padding: const EdgeInsets.all(IdSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title != null) ...[
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          title!,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ),
                    ?trailing,
                  ],
                ),
                const SizedBox(height: IdSpacing.sm),
              ],
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// Empty / loading / error helpers.
class StateMessage extends StatelessWidget {
  const StateMessage({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(IdSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: IdSpacing.sm),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            if (message != null) ...[
              const SizedBox(height: IdSpacing.xs),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: IdSpacing.md),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Calm sentence-case heading placed above a grouped card.
class IdSectionHeader extends StatelessWidget {
  const IdSectionHeader(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(fontWeight: FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        IdSpacing.xs,
        IdSpacing.sm,
        IdSpacing.xs,
        IdSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(header: true, child: Text(text, style: style)),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Thin hairline separating rows inside a single grouped card.
class IdRowDivider extends StatelessWidget {
  const IdRowDivider({super.key, this.indent = 0});

  final double indent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: indent),
    child: const Divider(height: IdSpacing.gap, thickness: 0.6),
  );
}

enum DisplayTrust { verified, trusted, unknown, identityChanged, revoked }

extension DisplayTrustLabel on DisplayTrust {
  String get label => switch (this) {
    DisplayTrust.verified => 'Verified (code compared)',
    DisplayTrust.trusted => 'Paired (code not checked)',
    DisplayTrust.unknown => 'New device',
    DisplayTrust.identityChanged => 'Needs pairing again (new key)',
    DisplayTrust.revoked => 'Revoked - blocked',
  };

  bool get canSend =>
      this == DisplayTrust.verified || this == DisplayTrust.trusted;
}

IconData platformIcon(String p) => switch (p) {
  'android' => Icons.phone_android,
  'ios' => Icons.phone_iphone,
  'windows' => Icons.desktop_windows,
  'macos' => Icons.laptop_mac,
  _ => Icons.computer,
};

/// Standard page body: scrolls, max width, aligned padding.
/// On desktop layouts, pass [title] and optional [subtitle] so the page header
/// ALWAYS lines up cleanly with the left edge of the cards below it.
class PageBody extends StatelessWidget {
  const PageBody({
    super.key,
    required this.children,
    this.maxWidth,
    this.title,
    this.subtitle,
    this.headerTrailing,
  });

  final List<Widget> children;

  /// Null uses [IdLayout.maxContentWidth]. Pass [double.infinity] for no cap.
  final double? maxWidth;
  final String? title;
  final String? subtitle;
  final Widget? headerTrailing;

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final isDesktop = screenW >= IdLayout.desktopBreakpoint;
    final cap =
        maxWidth ??
        (isDesktop ? IdLayout.desktopMaxWidth : IdLayout.maxContentWidth);
    final pad = screenW < 600
        ? const EdgeInsets.all(IdSpacing.md)
        : isDesktop
        ? const EdgeInsets.symmetric(horizontal: IdSpacing.xl, vertical: 28)
        : const EdgeInsets.all(IdSpacing.lg);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: cap),
        child: ListView(
          padding: pad,
          children: [
            if (isDesktop && title != null) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title!,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            subtitle!,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  ?headerTrailing,
                ],
              ),
              const SizedBox(height: IdSpacing.lg),
            ],
            ...children,
          ],
        ),
      ),
    );
  }
}

/// A "not built yet" disabled button with the reason written on it.
class NotYetButton extends StatelessWidget {
  const NotYetButton({super.key, required this.label, required this.reason});

  final String label;
  final String reason;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label. Disabled. $reason',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton(onPressed: null, child: Text(label)),
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: IdSpacing.sm),
            child: Text(
              reason,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

String formatTime(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// 0.11.0: a one-line empty state (icon + short text), so the actions
/// below it stay high on the screen. [leading] replaces the icon (for
/// example the searching radar).
class EmptyLine extends StatelessWidget {
  const EmptyLine({
    super.key,
    required this.text,
    this.icon,
    this.leading,
    this.info,
  });

  final String text;
  final IconData? icon;
  final Widget? leading;

  /// Longer explanation behind an info icon (tap to read).
  final String? info;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: IdSpacing.xs),
      child: Row(
        children: [
          leading ??
              Icon(
                icon ?? Icons.info_outline,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
          const SizedBox(width: IdSpacing.sm),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ),
          if (info != null) InfoTip(title: text, text: info!),
        ],
      ),
    );
  }
}

/// 0.11.0: small info icon; tap opens a bottom sheet with the full text.
class InfoTip extends StatelessWidget {
  const InfoTip({super.key, required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'More about: $title',
      constraints: const BoxConstraints(
        minWidth: IdLayout.minTouchTarget,
        minHeight: IdLayout.minTouchTarget,
      ),
      icon: const Icon(Icons.info_outline, size: 20),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              IdSpacing.lg,
              0,
              IdSpacing.lg,
              IdSpacing.lg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: Theme.of(c).textTheme.titleMedium),
                const SizedBox(height: IdSpacing.sm),
                Text(text, style: Theme.of(c).textTheme.bodyMedium),
                const SizedBox(height: IdSpacing.md),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(IdLayout.minTouchTarget),
                  ),
                  onPressed: () => Navigator.pop(c),
                  child: const Text('OK'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 0.11.0: a setting with a title, ONE short line, an info icon for the
/// long text, and [control] (a Switch, a dropdown...). [extra] sits right
/// before the control (e.g. an "Allow" button).
class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.title,
    required this.summary,
    this.info,
    required this.control,
    this.extra,
    this.onTap,
    this.wideControl = false,
  });

  final String title;
  final String summary;

  /// Optional longer explanation behind a subtle info button.
  final String? info;
  final Widget control;
  final Widget? extra;

  /// Tapping the text toggles the setting (switch rows).
  final VoidCallback? onTap;

  /// A wide control (dropdown): moves under the text when space is short
  /// (narrow phones, big font sizes) instead of squeezing the title.
  final bool wideControl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.bodyLarge),
        Text(summary, style: theme.textTheme.bodySmall),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
        final stack = wideControl && (box.maxWidth < 420 || scale > 1.3);
        final head = Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(IdRadii.sm),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: IdLayout.minTouchTarget,
                  ),
                  child: Align(alignment: Alignment.centerLeft, child: text),
                ),
              ),
            ),
            if (info != null) InfoTip(title: title, text: info!),
            if (!stack) ...[
              if (extra != null) ...[
                extra!,
                const SizedBox(width: IdSpacing.sm),
              ],
              control,
            ],
          ],
        );
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: IdSpacing.xs),
          child: stack
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    head,
                    Wrap(
                      spacing: IdSpacing.sm,
                      runSpacing: IdSpacing.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [control, ?extra],
                    ),
                  ],
                )
              : head,
        );
      },
    );
  }
}

/// A [SettingRow] with a switch (labelled for TalkBack).
class SettingSwitch extends StatelessWidget {
  const SettingSwitch({
    super.key,
    required this.title,
    required this.summary,
    this.info,
    required this.value,
    required this.onChanged,
    this.extra,
  });

  final String title;
  final String summary;
  final String? info;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? extra;

  @override
  Widget build(BuildContext context) => SettingRow(
    title: title,
    summary: summary,
    info: info,
    extra: extra,
    onTap: onChanged == null ? null : () => onChanged!(!value),
    control: Semantics(
      label: title,
      child: Switch(value: value, onChanged: onChanged),
    ),
  );
}

/// Safe single/multi-line text dialog whose [TextEditingController] is
/// disposed automatically by Flutter *after* the closing route animation ends.
Future<String?> showTextInputDialog(
  BuildContext context, {
  required String title,
  String initialValue = '',
  String? hintText,
  String primaryLabel = 'Save',
  int? maxLength,
  int minLines = 1,
  int maxLines = 1,
  bool trim = true,
}) => showDialog<String>(
  context: context,
  builder: (_) => _TextInputDialog(
    title: title,
    initialValue: initialValue,
    hintText: hintText,
    primaryLabel: primaryLabel,
    maxLength: maxLength,
    minLines: minLines,
    maxLines: maxLines,
    trim: trim,
  ),
);

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.initialValue,
    required this.hintText,
    required this.primaryLabel,
    required this.maxLength,
    required this.minLines,
    required this.maxLines,
    required this.trim,
  });

  final String title;
  final String initialValue;
  final String? hintText;
  final String primaryLabel;
  final int? maxLength;
  final int minLines;
  final int maxLines;
  final bool trim;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final _ctrl = TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final text = widget.trim ? _ctrl.text.trim() : _ctrl.text;
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final singleLine = widget.maxLines == 1;
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        maxLength: widget.maxLength,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        textInputAction: singleLine
            ? TextInputAction.done
            : TextInputAction.newline,
        onSubmitted: singleLine ? (_) => _submit() : null,
        decoration: InputDecoration(hintText: widget.hintText),
      ),
      actions: [
        DialogActionRow(
          secondaryLabel: 'Cancel',
          onSecondary: () => Navigator.pop(context),
          primaryLabel: widget.primaryLabel,
          onPrimary: _submit,
          minHeight: IdLayout.minTouchTarget,
        ),
      ],
    );
  }
}

/// Natural plural wording: "1 file", "2 files", etc.
String formatCount(int n, String singular, [String? plural]) =>
    '$n ${n == 1 ? singular : (plural ?? '${singular}s')}';

/// Single-line label widget for dialog buttons so labels never break mid-word.
Widget _singleLineLabel(String text) =>
    Text(text, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis);

/// Responsive two-button dialog action row.
/// Side-by-side on wide dialogs; stacked full-width vertically on narrow
/// phones (< 320dp available width) or large text scales (> 1.25x) so words
/// like "Decline" and "Accept" never wrap mid-word.
class DialogActionRow extends StatelessWidget {
  const DialogActionRow({
    super.key,
    required this.secondaryLabel,
    required this.onSecondary,
    required this.primaryLabel,
    required this.onPrimary,
    this.secondaryKey,
    this.primaryKey,
    this.secondaryIcon,
    this.primaryIcon,
    this.minHeight = 52,
    this.danger = false,
  });

  final String secondaryLabel;
  final VoidCallback? onSecondary;
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final Key? secondaryKey;
  final Key? primaryKey;
  final IconData? secondaryIcon;
  final IconData? primaryIcon;
  final double minHeight;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final pad = const EdgeInsets.symmetric(horizontal: 14, vertical: 10);
    final outStyle = OutlinedButton.styleFrom(
      minimumSize: Size(0, minHeight),
      padding: pad,
    );
    final fillBase = danger
        ? idDangerButton(Theme.of(context).colorScheme)
        : FilledButton.styleFrom(minimumSize: Size(0, minHeight), padding: pad);
    final fillStyle = fillBase.copyWith(
      minimumSize: WidgetStatePropertyAll(Size(0, minHeight)),
      padding: WidgetStatePropertyAll(pad),
    );
    final secondary = secondaryIcon != null
        ? OutlinedButton.icon(
            key: secondaryKey,
            style: outStyle,
            onPressed: onSecondary,
            icon: Icon(secondaryIcon, size: 18),
            label: _singleLineLabel(secondaryLabel),
          )
        : OutlinedButton(
            key: secondaryKey,
            style: outStyle,
            onPressed: onSecondary,
            child: _singleLineLabel(secondaryLabel),
          );
    final primary = primaryIcon != null
        ? FilledButton.icon(
            key: primaryKey,
            style: fillStyle,
            onPressed: onPrimary,
            icon: Icon(primaryIcon, size: 18),
            label: _singleLineLabel(primaryLabel),
          )
        : FilledButton(
            key: primaryKey,
            style: fillStyle,
            onPressed: onPrimary,
            child: _singleLineLabel(primaryLabel),
          );

    final screenW = MediaQuery.sizeOf(context).width;
    final dialogW = (screenW - 40).clamp(0.0, 440.0);
    final innerW = dialogW - 32;
    final longLabels = (secondaryLabel.length + primaryLabel.length) > 16;
    final stack = innerW < 310 || (longLabels && innerW < 380) || scale > 1.25;
    if (stack) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          primary,
          const SizedBox(height: IdSpacing.sm),
          secondary,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: secondary),
        const SizedBox(width: IdSpacing.sm),
        Expanded(child: primary),
      ],
    );
  }
}
