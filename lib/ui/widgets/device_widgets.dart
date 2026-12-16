import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../engine/transfer_engine.dart';
import '../theme/design_tokens.dart';
import 'common.dart';

DisplayTrust trustOfNearby(NearbyDevice d) {
  final t = d.trusted;
  // 0.11.2: same name as a paired device, other key: label only.
  if (t == null) {
    return d.looksLikePaired != null
        ? DisplayTrust.identityChanged
        : DisplayTrust.unknown;
  }
  if (d.fingerprintMismatch) return DisplayTrust.identityChanged;
  return trustOf(t);
}

DisplayTrust trustOf(TrustedDevice d) => switch (d.status) {
  TrustStatus.verified => DisplayTrust.verified,
  TrustStatus.trusted => DisplayTrust.trusted,
  TrustStatus.identityChanged => DisplayTrust.identityChanged,
  TrustStatus.revoked => DisplayTrust.revoked,
};

/// This device's address and key, so the other device can connect by hand.
class ThisDeviceCard extends StatefulWidget {
  const ThisDeviceCard({super.key, required this.engine});

  final TransferEngine engine;

  @override
  State<ThisDeviceCard> createState() => _ThisDeviceCardState();
}

class _ThisDeviceCardState extends State<ThisDeviceCard> {
  late Future<List<String>> _addrs = widget.engine.localAddresses();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final engine = widget.engine;
    return SectionCard(
      title: 'This device: ${engine.myName}',
      trailing: IconButton(
        tooltip: 'Refresh address',
        onPressed: () => setState(() {
          _addrs = engine.localAddresses();
        }),
        icon: const Icon(Icons.refresh),
      ),
      child: FutureBuilder<List<String>>(
        future: _addrs,
        builder: (context, snap) {
          final port = engine.listeningPort;
          final addrs = snap.data ?? const <String>[];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (engine.startError != null)
                Text(
                  engine.startError!,
                  style: TextStyle(color: idStatus(context).danger),
                )
              else if (port == null)
                const Text('Starting...')
              else if (snap.connectionState != ConnectionState.done)
                const Text('Finding this device\'s address...')
              else if (addrs.isEmpty)
                Text(
                  'No network found. Connect to Wi-Fi or a hotspot.',
                  style: TextStyle(color: idStatus(context).warning),
                )
              else ...[
                const Text('Address the other device can type:'),
                for (final a in addrs)
                  SelectableText(
                    '$a   port $port',
                    style: const TextStyle(
                      fontSize: IdTypeSizes.title,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
              const SizedBox(height: IdSpacing.xs),
              Text(
                'Key fingerprint: ${shortFingerprint(engine.myFingerprint)}',
                style: theme.textTheme.bodySmall,
              ),
            ],
          );
        },
      ),
    );
  }
}

class NearbyTile extends StatelessWidget {
  const NearbyTile({super.key, required this.device, required this.onTap});

  final NearbyDevice device;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final trust = trustOfNearby(device);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minTileHeight: IdLayout.minTouchTarget,
      leading: Icon(platformIcon(device.platform)),
      title: Text(device.name),
      subtitle: TrustBadge(trust: trust),
      trailing: Text(switch (trust) {
        DisplayTrust.verified || DisplayTrust.trusted => 'Send',
        DisplayTrust.unknown => 'Pair',
        // Blocked: the only way back is pairing again and comparing the code.
        DisplayTrust.identityChanged || DisplayTrust.revoked => 'Pair again',
      }, style: const TextStyle(fontWeight: FontWeight.w700)),
      onTap: onTap,
    );
  }
}

/// Portal rings when they fit; otherwise the same list as before.
class NearbyDevicesView extends StatelessWidget {
  const NearbyDevicesView({
    super.key,
    required this.devices,
    required this.onTap,
    required this.onSend,
  });

  final List<NearbyDevice> devices;
  final void Function(NearbyDevice device) onTap;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    if (devices.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final portal = _portalSize(box.maxWidth, devices.length, scale);
        if (portal == null) {
          return Column(
            children: [
              for (final d in devices)
                NearbyTile(device: d, onTap: () => onTap(d)),
            ],
          );
        }
        return _Portal(
          size: portal,
          devices: devices,
          onTap: onTap,
          onSend: onSend,
        );
      },
    );
  }

  /// Null when circles would clip (narrow, large text, or many devices).
  static double? _portalSize(double width, int count, double scale) {
    if (count == 0 || count > 4 || scale > 1.2 || width < 360) return null;
    const box = 124.0;
    final side = width.clamp(360.0, 440.0);
    final maxR = side / 2 - box / 2 - 4;
    if (maxR < 100) return null;
    return side;
  }
}

class _Portal extends StatelessWidget {
  const _Portal({
    required this.size,
    required this.devices,
    required this.onTap,
    required this.onSend,
  });

  final double size;
  final List<NearbyDevice> devices;
  final void Function(NearbyDevice device) onTap;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final n = devices.length;
    const box = 124.0;
    final radius = size / 2 - box / 2 - 6;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _RingPainter(
              ring: IdColors.ring(b),
              border: IdColors.glassBorder(b),
            ),
          ),
          Semantics(
            button: true,
            label: 'Drop to send',
            child: Material(
              color: IdColors.portalFill(b),
              shape: CircleBorder(
                side: BorderSide(color: IdColors.accentPurple, width: 3),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onSend,
                child: SizedBox(
                  width: 116,
                  height: 116,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      ShaderMask(
                        shaderCallback: (r) =>
                            IdColors.gradient(b).createShader(r),
                        child: const Icon(
                          Icons.upload_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Drop to send',
                        style: TextStyle(
                          fontFamily: IdFonts.display,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          for (var i = 0; i < n; i++)
            _placed(
              i,
              n,
              radius,
              box,
              _DeviceBubble(device: devices[i], onTap: () => onTap(devices[i])),
            ),
        ],
      ),
    );
  }

  Widget _placed(int i, int n, double radius, double box, Widget child) {
    final angle = -math.pi / 2 + (2 * math.pi * i / n);
    final dx = math.cos(angle) * radius;
    final dy = math.sin(angle) * radius;
    return Transform.translate(
      offset: Offset(dx, dy),
      child: SizedBox(width: box, height: box, child: child),
    );
  }
}

class _DeviceBubble extends StatelessWidget {
  const _DeviceBubble({required this.device, required this.onTap});

  final NearbyDevice device;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final trust = trustOfNearby(device);
    final b = Theme.of(context).brightness;
    final initial = device.name.trim().isEmpty
        ? '?'
        : device.name.trim()[0].toUpperCase();
    final linked = trust.canSend;
    return Semantics(
      button: true,
      label: '${device.name}, ${trust.label}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: IdColors.deviceFill(b),
                border: Border.all(
                  color: linked ? IdColors.accentPurple : IdColors.ring(b),
                  width: 2,
                ),
              ),
              child: Text(
                initial,
                style: TextStyle(
                  fontFamily: IdFonts.display,
                  fontWeight: FontWeight.w700,
                  fontSize: 18,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              device.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: IdFonts.body,
                fontWeight: FontWeight.w500,
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            TrustBadge(trust: trust),
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.ring, required this.border});

  final Color ring;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(
      c,
      size.width * 0.46,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = border,
    );
    canvas.drawCircle(
      c,
      size.width * 0.34,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = ring,
    );
    final glow = Rect.fromCircle(center: c, radius: size.width * 0.28);
    canvas.drawCircle(
      c,
      size.width * 0.28,
      Paint()
        ..shader = RadialGradient(
          colors: [
            IdColors.accentPurple.withValues(alpha: 0.35),
            IdColors.accentCyan.withValues(alpha: 0),
          ],
        ).createShader(glow),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.ring != ring || old.border != border;
}
