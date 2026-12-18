import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../transfer_engine.dart';
import 'bg_hasher.dart';
import 'blocked_store.dart';
import 'direct_save.dart';
import 'discovery.dart';
import 'names.dart';
import 'frames.dart';
import 'identity.dart';
import 'lane.dart';
import 'pending_send_store.dart';
import 'resume_store.dart';
import 'safe_files.dart';
import 'speed_test.dart';
import 'trust_store.dart';

export 'names.dart' show cleanDeviceName;

/// Moves a verified temp file to its final place. Returns where it went.
/// [safeRelPath] is already cleaned (see sanitizeRelativePath) and may contain
/// "/" for files inside a sent folder.
typedef ReceiveFinalizer = Future<String> Function(
  File temp,
  String safeRelPath,
  ReceiveBatch batch,
);

const int kDefaultPort = 47820;
const int kProtocolVersion = 1;
const Duration kApprovalTimeout = Duration(minutes: 2);

/// Audit #4: limits against connection floods from the local network.
/// A3: how long a pairing client may take to compare the code after
/// `pair_hello` (was 2 minutes).
const Duration kPairHelloWait = Duration(seconds: 45);

/// A3: at most this many `pair_hello` waits at the same time overall
/// (one per source address).
const int kMaxPairHelloWaits = 2;

/// A3: after a Decline or an unanswered question, the same key gets
/// `pair_denied` "cooldown" without a dialog for this long.
const Duration kPairCooldown = Duration(seconds: 60);
const int kMaxHandshakes = 8; // TLS handshakes + first message at once
const int kMaxSessions = 32; // all incoming connections at once
const Duration kHandshakeTimeout = Duration(seconds: 10);
const Duration kFirstMessageTimeout = Duration(seconds: 10);

/// Audit #18 / #68: flush (wait for the socket to drain) after this many
/// bytes, so unsent TLS data in memory stays small. 0.10.1 raised this to
/// 4 MiB for speed; #68 puts it back to 1 MiB.
const int kFlushEveryBytes = 1024 * 1024;

/// Audit #68: the sender may stay at most this far ahead of bytes the
/// receiver has actually read. A bigger gap lets TLS hold the whole file.
const int kFlowWindowBytes = 2 * 1024 * 1024;

/// Audit #68: the receiver reports progress to the sender about this often.
const int kFlowCreditBytes = 1024 * 1024;

/// 0.10.1: the receiver writes in-band file data in blocks of this size,
/// with one write running while the next block arrives.
const int kInBandWriteBlock = 1024 * 1024;

/// 0.10.1: the sender hands file data to its lane isolate in batches of
/// about this size (fewer messages between isolates).
const int kLaneBatchBytes = 1024 * 1024;

const int kFreeSpaceMargin = 64 * 1024 * 1024;

/// C5: largest file an offer may announce (8 TiB).
const int kMaxOfferFileBytes = 8 << 40;

/// C5: largest total an offer may announce (16 TiB).
const int kMaxOfferTotalBytes = 16 << 40;

/// C5: every size is 0..8 TiB and the total is at most 16 TiB. Adds with
/// overflow protection (never wraps around).
bool offerSizesOk(List<int> sizes) {
  var total = 0;
  for (final s in sizes) {
    if (s < 0 || s > kMaxOfferFileBytes) return false;
    if (s > kMaxOfferTotalBytes - total) return false;
    total += s;
  }
  return true;
}

String _mb(int b) => (b / (1024 * 1024)).ceil().toString();

/// Default finalizer for desktop: rename inside [dir] without overwriting.
ReceiveFinalizer directoryFinalizer(Directory dir) =>
    (temp, safeRelPath, batch) async {
      await dir.create(recursive: true);
      final target = await reserveRelativeTarget(dir, safeRelPath, batch);
      await temp.rename(target.path);
      return target.path;
    };

/// The real transfer engine: discovery, pairing, mutual-TLS sessions,
/// chunked streaming and SHA-256 verification.
class IsekaiEngine extends ChangeNotifier implements TransferEngine {
  IsekaiEngine({
    required this.identity,
    required this.trust,
    required this.deviceName,
    required this.platformName,
    required this.tempDir,
    required this.finalizer,
    this.fileDigest,
    this.port = kDefaultPort,
    this.bindAddress,
    this.enableDiscovery = true,
    this.secureStorageNote,
    this.receiveLocationNote = '',
    this.discoveryOffNote,
    this.history,
    this.benchmarks,
    this.resume,
    this.pendingSends,
    this.freeSpace,
    this.directSaver,
    this.finalizeCopies = false,
    this.releaseSourceGrants,
    this.sourceCodec = const SendSourceCodec(),
    bool Function()? acceptingFiles,
    bool Function(TrustedDevice device)? autoAccept,
    bool Function()? saveFileNames,
    bool Function()? visible,
    this.directLinks,
    bool Function()? fastDirect,
    this.routeMode,
    this.routeStats,
    Duration directIdle = const Duration(seconds: 30),
    this.directMinBytes = kDirectMinBytes,
    this.useLanes = true,
    this.laneStreams = kLaneStreams,
    this.speedProbes = const SpeedProbes(),
    BlockedStore? blocked,
    DiagLog? diagLog,
  }) : blocked = blocked ?? BlockedStore(),
       diagLog = diagLog ?? DiagLog(),
       acceptingFiles = acceptingFiles ?? _yes,
       fastDirect = fastDirect ?? _yes,
       autoAccept = autoAccept ?? _no,
       saveFileNames = saveFileNames ?? _yes,
       visible = visible ?? _yes {
    final d = directLinks;
    directHost = d != null && d.canHost
        ? DirectHostManager(d, idle: directIdle, onChange: notifyListeners)
        : null;
    // Lives as long as the engine (the platform stream is app-wide).
    d?.events.listen((e) {
      if (e == 'join_lost' && _joinedLink != null) {
        _joinedLink = null;
        _directPeer = null;
        _joinedInfo = null;
        this.diagLog.add(
          'direct_join_lost',
          'Fast direct: the joined link went away.',
        );
        notifyListeners();
      }
    });
  }

  /// 0.10.0 Fast direct: platform part (Android) or null (not available).
  final DirectLinkPlatform? directLinks;

  /// A3: keys the user blocked from pairing.
  final BlockedStore blocked;

  @override
  List<BlockedDevice> get blockedDevices => blocked.devices;

  @override
  Future<void> unblockDevice(String fingerprint) async {
    await blocked.unblock(fingerprint);
    _pairDeclinedAt.remove(fingerprint);
    notifyListeners();
  }

  /// Smallest transfer for which a Fast direct link is tried.
  final int directMinBytes;

  /// Settings: try a Fast direct link for big transfers.
  final bool Function() fastDirect;

  /// 0.11.0 Settings route: 'auto', 'router' or 'direct'. Null = old
  /// behaviour (try Fast direct whenever [fastDirect] is on).
  final String Function()? routeMode;

  /// 0.11.0 measured speeds per device and route, for 'auto'.
  final RouteStats? routeStats;

  /// Receiving side: the link this device hosts (null = cannot host).
  late final DirectHostManager? directHost;

  /// Sending side: a link this device joined from a Fast direct QR code.
  DirectLinkInfo? _joinedLink;
  DirectJoin? _joinedInfo;

  /// Why the last Fast direct attempt was not used (plain language), for
  /// the Fast direct card and Diagnostics. Null = last attempt worked.
  @override
  String? lastDirectProblem;

  static bool _yes() => true;
  static bool _no(TrustedDevice _) => false;

  /// Finished transfers are written here (no file contents).
  @override
  final HistoryStore? history;

  /// Benchmark runs (measured numbers + conditions only).
  @override
  final BenchmarkStore? benchmarks;

  /// Audit #16: free bytes where incoming files are written, or null if
  /// this platform cannot tell (then no check is made).
  final Future<int?> Function(Directory dir)? freeSpace;

  /// C1: Android 10+ writes received bytes straight into a hidden
  /// Downloads item (no second copy). Null or not available: old path.
  final DirectSaver? directSaver;

  /// C1: true when [finalizer] COPIES the finished file (Android): the
  /// free-space check then asks for 2x the bytes still to come.
  final bool finalizeCopies;

  /// C1: set after direct writing failed once; later files use the old
  /// path until the app restarts.
  bool _directBroken = false;
  bool get _directOn => directSaver?.available == true && !_directBroken;

  /// Audit #9: failed sends kept for retry after a restart. Null = off.
  final PendingSendStore? pendingSends;
  final SendSourceCodec sourceCodec;

  /// C4: gives back access to picked files (Android persistable URI
  /// permissions) that no saved or running send needs any more.
  /// [release] and [keep] are encoded sources ([sourceCodec]).
  final Future<void> Function(
    List<Map<String, dynamic>> release,
    List<Map<String, dynamic>> keep,
  )?
  releaseSourceGrants;

  /// C4: everything a saved send (other than [exceptId]) or a running send
  /// still needs.
  List<Map<String, dynamic>> _stillNeeded({String? exceptId}) => [
    for (final p in pendingSends?.items ?? const <PendingSend>[])
      if (p.id != exceptId) ...p.sources,
    for (final j in _jobs)
      if (j.isActive && j.direction == JobDirection.sending)
        for (final s in j.sources) ?sourceCodec.encode(s),
  ];

  Future<void> _releaseGrants(List<Map<String, dynamic>> sources) async {
    final f = releaseSourceGrants;
    if (f == null || sources.isEmpty) return;
    try {
      await f(sources, _stillNeeded());
    } catch (e) {
      recordException('release_grants', e);
    }
  }

  @override
  List<PendingSend> get interruptedSends => pendingSends?.items ?? const [];

  /// Retries a send saved by an earlier run of the app. Returns null if the
  /// device is gone or a file can no longer be opened (entry is kept).
  @override
  Future<TransferJob?> retrySaved(String id) async {
    final store = pendingSends;
    if (store == null) return null;
    final p = store.items.where((e) => e.id == id).firstOrNull;
    if (p == null) return null;
    final dev = trust.byId(p.trustedId);
    if (dev == null || dev.status == TrustStatus.revoked) return null;
    final files = <SendSource>[];
    for (final m in p.sources) {
      final s = sourceCodec.decode(m);
      if (s == null) return null;
      files.add(s);
    }
    return send(dev, files);
  }

  @override
  Future<void> removeSaved(String id) async {
    final p = pendingSends?.items.where((e) => e.id == id).firstOrNull;
    await pendingSends?.remove(id);
    if (p != null) await _releaseGrants(p.sources);
    notifyListeners();
  }

  void _trackPending(TransferJob job) {
    final store = pendingSends;
    if (store == null || job.direction != JobDirection.sending) return;
    final dev = trust.byId(job.trustedId ?? '');
    if (dev == null || job.sources.isEmpty) return;
    final id = transferIdFor(dev.fingerprint, job.sources);
    if (job.state != JobState.failed || job.refusedByPeer) {
      _keep(
        store
            .remove(id)
            .then(
              (_) => _releaseGrants([
                for (final s in job.sources) ?sourceCodec.encode(s),
              ]),
            ),
      );
      return;
    }
    final enc = <Map<String, dynamic>>[];
    for (final s in job.sources) {
      final m = sourceCodec.encode(s);
      if (m == null) return;
      enc.add(m);
    }
    _keep(
      store.put(
        PendingSend(
          id: id,
          trustedId: dev.id,
          peerName: dev.name,
          totalBytes: job.totalBytes,
          createdAt: DateTime.now().toUtc(),
          sources: enc,
        ),
      ),
    );
  }

  /// Receiver-side resume state. Null = interrupted transfers start over.
  final ResumeStore? resume;

  /// Settings: receive files at all (from trusted devices).
  final bool Function() acceptingFiles;

  /// Settings: accept without asking. The engine additionally requires the
  /// device to be VERIFIED; anything else is always asked.
  final bool Function(TrustedDevice device) autoAccept;

  /// Settings: keep file names in History (on this device only).
  final bool Function() saveFileNames;

  /// Settings: announce this device on the network.
  final bool Function() visible;

  /// Shown instead of a UDP discovery status when UDP discovery is off
  /// (iPhone/iPad: multicast needs an Apple entitlement; Bonjour is used).
  final String? discoveryOffNote;

  final Identity identity;
  final TrustStore trust;
  final String Function() deviceName;
  @override
  final String platformName;
  final Directory tempDir;
  final ReceiveFinalizer finalizer;

  /// 0.9.2: if set, received files are checked by hashing the finished
  /// temp file with this (Android: native SHA-256, far faster than the
  /// pure-Dart one) instead of hashing in Dart while receiving.
  final Future<String> Function(File file)? fileDigest;
  final int port;
  final InternetAddress? bindAddress;
  final bool enableDiscovery;
  @override
  final String? secureStorageNote;
  @override
  final String receiveLocationNote;

  /// 0.10.1: file bytes go over a "data lane" (a second TLS connection run
  /// by background isolates on both devices) when both sides support it.
  /// Off = everything in the main connection, like before.
  final bool useLanes;

  /// 0.10.2: TCP connections per data lane (both sides must support it;
  /// older apps use 1).
  final int laneStreams;

  /// 0.10.1: platform hooks for the Speed test.
  final SpeedProbes speedProbes;

  /// Test hook only: the receiver's lane cannot start (fallback test).
  @visibleForTesting
  bool debugFailLaneStart = false;

  /// Test hook only: the sender's lane connect fails (fallback test).
  @visibleForTesting
  bool debugFailLaneConnect = false;

  /// What the last transfers used ("lane" / "in-band"), for tests and
  /// Diagnostics.
  String? lastDataPath;

  /// Test hook only: changes outgoing bytes AFTER hashing (simulates tampering).
  @visibleForTesting
  List<int> Function(List<int> chunk)? debugTamper;

  /// Test hook only: decides requests without a UI.
  @visibleForTesting
  Future<bool> Function(PendingRequest request)? debugAutoDecide;

  /// Test hook only: the sender drops the connection after this many bytes
  /// of file data were sent in one attempt (simulates a network drop).
  @visibleForTesting
  int? debugDropAfterBytes;

  /// Audit #68: most bytes this send sat ahead of what the receiver had
  /// read (0 when the other side does not speak flow control).
  @visibleForTesting
  int debugMaxSendAhead = 0;

  /// Test hook: act like an older app that ignores flow control.
  @visibleForTesting
  bool debugIgnoreFlow = false;

  ServerSocket? _server;
  Discovery? _discovery;
  final Map<String, NearbyDevice> _nearby = {};
  final List<PendingRequest> _pending = [];
  final List<TransferJob> _jobs = [];
  String? _startError;
  Timer? _pruneTimer;
  Future<void> _sendChain = Future.value();
  String? _lastError;
  DateTime? _lastErrorAt;
  TransferJob? _lastFinished;

  /// Problems seen since start (newest first, max 20) and counters, for
  /// Diagnostics. Never contain file names, device names or peer addresses.
  @override
  final DiagLog diagLog;
  @override
  final DiagCounters diagCounters = DiagCounters();

  /// Records a problem for Diagnostics and makes it the "Last error".
  void recordProblem(String kind, String message) {
    final e = diagLog.add(kind, message);
    _lastError = message;
    _lastErrorAt = e.at;
    notifyListeners();
  }

  /// Like [recordProblem] for an exception: the class comes from
  /// [classifyError]; [what] says what was being done.
  @override
  /// C6: [quiet] only writes Diagnostics (no "last problem" on screen).
  void recordException(String what, Object e, {bool quiet = false}) {
    final kind = e is PairingException ? 'pair_refused' : classifyError(e);
    final words = e is PairingException ? e.message : explainErrorClass(kind);
    if (quiet) {
      diagLog.add('${what}_$kind', '$what: $words');
    } else {
      recordProblem('${what}_$kind', '$what: $words');
    }
  }

  /// Last problem, in plain words. Never contains file names,
  /// device names or addresses.
  @override
  String? get lastError => _lastError;
  @override
  DateTime? get lastErrorAt => _lastErrorAt;
  @override
  TransferJob? get lastFinishedJob => _lastFinished;

  final Set<String> _recorded = {};

  /// 0.11.0 Auto: remember how fast a big send to an Android phone was.
  void _recordRouteSpeed(TransferJob job) {
    final stats = routeStats;
    final id = job.peerDeviceId;
    final r = job.route;
    final v = job.averageSpeed;
    if (stats == null ||
        id == null ||
        r == null ||
        v == null ||
        job.direction != JobDirection.sending ||
        job.state != JobState.completed ||
        job.peerPlatform != 'android' ||
        job.totalBytes < directMinBytes) {
      return;
    }
    _keep(stats.record(id, r == LinkRoute.router ? 'router' : 'direct', v));
  }

  void _recordEnd(TransferJob job) {
    if (job.isActive) return;
    if (!_recorded.add(job.id)) return;
    _lastFinished = job;
    _trackPending(job);
    _recordRouteSpeed(job);
    final h = history;
    if (h != null) {
      final now = DateTime.now().toUtc();
      _keep(
        h.add(
          HistoryEntry(
            id: job.id,
            direction: job.direction == JobDirection.sending
                ? HistoryDirection.sent
                : HistoryDirection.received,
            outcome: switch (job.state) {
              JobState.completed => HistoryOutcome.completed,
              JobState.cancelled => HistoryOutcome.cancelled,
              _ => HistoryOutcome.failed,
            },
            peerName: job.peerName,
            peerDeviceId: job.peerDeviceId,
            fileCount: job.fileCount,
            totalBytes: job.totalBytes,
            bytesDone: job.bytesDone,
            createdAt: job.createdAt,
            updatedAt: now,
            fileNames: saveFileNames() ? job.fileNames : const [],
            destination: job.direction == JobDirection.receiving
                ? receiveLocationNote
                : null,
            message: job.message,
            resumedBytes: job.resumedBytes,
          ),
        ),
      );
    }
    if (job.state == JobState.failed && job.message != 'Cancelled') {
      recordProblem(
        job.direction == JobDirection.sending
            ? 'send_failed'
            : 'receive_failed',
        job.message ?? 'Transfer failed',
      );
    }
  }

  /// Next control message, handling pause/resume notices from the peer.
  /// While the peer is paused we wait much longer before giving up.
  Future<Map<String, dynamic>> _nextControl(
    FrameReader reader,
    TransferJob job, [
    Duration normal = const Duration(seconds: 60),
  ]) async {
    while (true) {
      final m = await _peerPauseAware(
        job,
        () => reader.nextJson(job.pausedByPeer ? _peerWait(job) : normal),
      );
      switch (m['t']) {
        case 'pause':
          job.setPeerPaused(true);
        case 'resume':
          job.setPeerPaused(false);
        case 'credit':
          break; // leftover progress note from the file that just finished
        default:
          return m;
      }
    }
  }

  /// C6: limit for [TransferJob.peerPauseLimit] of new jobs (tests).
  @visibleForTesting
  Duration peerPauseLimit = kMaxPeerPause;

  /// C6: how long to wait while the other device has paused: what is left
  /// of its total pause time (at most 6 hours, as before).
  Duration _peerWait(TransferJob job) {
    final left = job.peerPauseLeft + const Duration(milliseconds: 200);
    return left > const Duration(hours: 6) ? const Duration(hours: 6) : left;
  }

  /// C6: a wait that ran out while the other device was paused means its
  /// pause time is used up.
  Future<T> _peerPauseAware<T>(TransferJob job, Future<T> Function() f) async {
    try {
      return await f();
    } on TimeoutException {
      if (job.pausedByPeer && job.peerPauseLeft == Duration.zero) {
        throw const PeerPauseTooLong();
      }
      rethrow;
    }
  }

  static const String _peerPauseText =
      'The other device kept this transfer paused for more than 30 minutes '
      'in total, so it was stopped.';

  @override
  String get version => 'engine-v$kProtocolVersion';
  @override
  String get myName => deviceName();
  @override
  String get myFingerprint => identity.fingerprint;
  @override
  int? get listeningPort => _server?.port;
  @override
  String? get startError => _startError;
  @override
  String? get discoveryError =>
      _discovery?.error ?? (enableDiscovery ? null : discoveryOffNote);

  /// Adds a device found another way (Bonjour/mDNS). Still untrusted: the
  /// real identity is checked inside TLS.
  void addAnnouncement(Announcement a) {
    if (a.deviceId == identity.deviceId) return;
    _onFound(a);
  }

  @override
  List<NearbyDevice> get nearby {
    final list = _nearby.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  @override
  List<TrustedDevice> get trustedDevices => trust.devices;
  @override
  String? get trustLoadWarning => trust.loadWarning;
  @override
  List<PendingRequest> get pending => List.unmodifiable(_pending);
  @override
  List<TransferJob> get jobs => List.unmodifiable(_jobs);

  @override
  Future<List<String>> localAddresses() async => [
    for (final n in await localNets()) n.ip,
  ];

  /// Android: exact interface list from the system (prefix, Wi-Fi flag).
  /// Set by platform_engine; null elsewhere (Dart's list is used).
  Future<List<LocalNet>> Function()? nativeNets;

  /// THIS device's useful local addresses, best first: Wi-Fi/hotspot and
  /// Ethernet first; mobile data, VPN, tunnels and link-local left out
  /// (see rankLocalNets). Used by the QR code, "My addresses" and discovery.
  @override
  Future<List<LocalNet>> localNets() async {
    List<LocalNet> raw = const [];
    final native = nativeNets;
    if (native != null) {
      try {
        raw = await native();
      } catch (_) {
        raw = const [];
      }
    }
    if (raw.isEmpty) raw = await dartLocalNets();
    return rankLocalNets(raw);
  }

  @override
  Future<void> start() async {
    try {
      await resume?.cleanup();
    } catch (_) {}
    try {
      final addr = bindAddress ?? InternetAddress.anyIPv4;
      try {
        _server = await ServerSocket.bind(addr, port);
      } on SocketException catch (e) {
        _server = await ServerSocket.bind(addr, 0);
        recordProblem(
          'port_fallback_${classifyError(e)}',
          'Port $port was busy; receiving on port ${_server!.port} instead. '
              'Typed addresses must use this port.',
        );
      }
      _server!.listen(_onIncoming);
    } catch (e) {
      _startError = 'Could not start receiving on this device.';
      recordProblem('server_bind_${classifyError(e)}', _startError!);
    }
    if (enableDiscovery && _server != null) {
      _discovery = Discovery(
        ownDeviceId: identity.deviceId,
        onFound: _onFound,
        shouldAnnounce: visible,
        counters: diagCounters,
        interfaces: localNets,
      );
      await _discovery!.start(
        () => {
          'device_id': identity.deviceId,
          'name': deviceName(),
          'platform': platformName,
          'port': _server!.port,
          'fp': identity.fingerprint,
        },
      );
      if (_discovery!.error != null) {
        recordProblem('discovery_unavailable', _discovery!.error!);
      }
    }
    _pruneTimer ??= Timer.periodic(const Duration(seconds: 5), (_) {
      final before = _nearby.length;
      final now = DateTime.now();
      _nearby.removeWhere(
        (k, d) =>
            now.difference(d.seenAt).inSeconds > 30 &&
            !(_keepUntil[k]?.isAfter(now) ?? false),
      );
      if (_nearby.length != before) notifyListeners();
    });
    notifyListeners();
  }

  /// Saves started in the background (history, addresses, pending sends).
  /// [stop] waits for them, so nothing writes into a folder after stop.
  final Set<Future<void>> _bg = {};

  void _keep(Future<void> f) {
    final g = f.catchError((Object _) {});
    _bg.add(g);
    g.whenComplete(() => _bg.remove(g));
  }

  @override
  Future<void> stop() async {
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _nearbyNotifyTimer?.cancel();
    _nearbyNotifyTimer = null;
    // 0.10.0: never leave a Fast direct link on after the app stops.
    await directHost?.stop();
    await leaveDirectLink();
    _discovery?.stop();
    await _server?.close();
    _server = null;
    // Let sessions that are just ending finish their own saves (max 2 s).
    final until = DateTime.now().add(const Duration(seconds: 2));
    while (_sessions > 0 && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    while (_bg.isNotEmpty) {
      await Future.wait(_bg.toList())
          .timeout(const Duration(seconds: 5), onTimeout: () => const []);
      if (DateTime.now().isAfter(until.add(const Duration(seconds: 5)))) break;
    }
  }

  // ------------------------------------------------------- network search

  bool _scanning = false;
  int? _lastScanFound;
  final Map<String, DateTime> _keepUntil = {};

  @override
  bool get scanning => _scanning;
  @override
  int? get lastScanFound => _lastScanFound;

  /// Asks one address "are you Isekai Drop?" (TLS, no client key). Returns
  /// what it says about itself, or null. Untrusted, like an announcement:
  /// the fingerprint comes from the TLS certificate, not from the answer.
  Future<Announcement?> probe(
    String host,
    int port, {
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    SecureSocket? s;
    FrameReader? r;
    try {
      return await () async {
        s = await SecureSocket.connect(
          host,
          port,
          context: _ownContext(withCert: false),
          onBadCertificate: (_) => true,
          timeout: timeout,
        );
        final sock = s!;
        final cert = sock.peerCertificate;
        if (cert == null) return null;
        final fp = fingerprintOfDer(cert.der);
        if (fp == identity.fingerprint) return null;
        unawaited(sock.done.then((_) {}, onError: (_) {}));
        sock.add(jsonFrame({'t': 'info', 'v': kProtocolVersion}));
        r = FrameReader(sock);
        final m = await r!.nextJson(timeout);
        final id = m['device_id'];
        if (m['t'] != 'info' || id is! String || id.isEmpty) return null;
        return Announcement(
          deviceId: id,
          name: _cleanName(m['name']),
          platform: _cleanName(m['platform']),
          port: m['port'] is int ? m['port'] as int : port,
          fingerprint: fp,
          host: host,
          seenAt: DateTime.now(),
        );
      }().timeout(timeout * 2);
    } catch (_) {
      return null;
    } finally {
      s?.destroy();
      try {
        await r?.cancel();
      } catch (_) {}
    }
  }

  /// Searches this device's Wi-Fi/hotspot/cable networks address by
  /// address (max 254 per network). Works where the router or hotspot
  /// blocks discovery packets. Returns how many devices answered.
  @override
  Future<int> scanNetwork({int? port, int parallel = 64}) async {
    // Part of discovery: engines built without it (tests, embedded use)
    // never touch the real network.
    if (_scanning || !enableDiscovery) return 0;
    _scanning = true;
    notifyListeners();
    var found = 0;
    try {
      final nets = await localNets();
      final own = {for (final n in nets) n.ip};
      final targets = <String>{};
      for (final n in nets.take(3)) {
        targets.addAll(scanTargets(n));
      }
      targets.removeAll(own);
      final list = targets.toList();
      var next = 0;
      Future<void> worker() async {
        while (next < list.length && _server != null) {
          final h = list[next++];
          final a = await probe(h, port ?? kDefaultPort);
          if (a != null && a.deviceId != identity.deviceId) {
            found++;
            _keepUntil[a.deviceId] = DateTime.now().add(
              const Duration(minutes: 5),
            );
            _onFound(a);
          }
        }
      }

      await Future.wait([for (var k = 0; k < parallel; k++) worker()]);
    } catch (e) {
      recordException('network_search', e);
    } finally {
      _scanning = false;
      _lastScanFound = found;
      notifyListeners();
    }
    return found;
  }

  @visibleForTesting
  void debugFound(Announcement a) => _onFound(a);

  /// A2: new device ids seen per source address in the current window.
  final Map<String, ({DateTime start, int count})> _newIdsFrom = {};
  Timer? _nearbyNotifyTimer;
  DateTime? _lastNearbyNotify;

  void _onFound(Announcement a) {
    // A2: announcements are untrusted. Check the fields again here (Bonjour
    // and network search come this way too) and clean the names.
    if (!validAnnouncementFields(a.deviceId, a.fingerprint, a.port)) {
      diagCounters.discoveryDropped++;
      return;
    }
    final known = _nearby.containsKey(a.deviceId);
    final paired = trust.byDeviceId(a.deviceId) != null;
    if (!known && !paired) {
      // Never evict anyone; a full list ignores new unknown devices.
      if (_nearby.length >= kMaxNearby || !_allowNewIdFrom(a.host)) {
        diagCounters.discoveryDropped++;
        return;
      }
    }
    _nearby[a.deviceId] = _withTrustOf(
      NearbyDevice(
        deviceId: a.deviceId,
        name: cleanDeviceName(a.name),
        platform: cleanDeviceName(a.platform),
        host: a.host,
        port: a.port,
        seenAt: a.seenAt,
        fingerprint: a.fingerprint,
      ),
    );
    // Announcements are NOT authenticated, so they never change saved
    // trust data. The address is saved only after a TLS session succeeds.
    _notifyNearbySoon();
  }

  bool _allowNewIdFrom(String host) {
    final now = DateTime.now();
    final w = _newIdsFrom[host];
    if (w == null || now.difference(w.start) >= kNewIdsWindow) {
      if (_newIdsFrom.length > 256) _newIdsFrom.clear();
      _newIdsFrom[host] = (start: now, count: 1);
      return true;
    }
    if (w.count >= kMaxNewIdsPerSource) return false;
    _newIdsFrom[host] = (start: w.start, count: w.count + 1);
    return true;
  }

  /// A2: at most 4 list updates per second from discovery.
  static const _nearbyNotifyGap = Duration(milliseconds: 250);

  void _notifyNearbySoon() {
    if (_nearbyNotifyTimer != null) return;
    final now = DateTime.now();
    final last = _lastNearbyNotify;
    if (last == null || now.difference(last) >= _nearbyNotifyGap) {
      _lastNearbyNotify = now;
      notifyListeners();
      return;
    }
    _nearbyNotifyTimer = Timer(_nearbyNotifyGap - now.difference(last), () {
      _nearbyNotifyTimer = null;
      _lastNearbyNotify = DateTime.now();
      notifyListeners();
    });
  }

  /// 0.11.2: fills in what this device knows about [n]: its saved pairing
  /// (by device id), whether the key differs ("Needs pairing again"), and
  /// for an unknown device whether it has the same name and platform as a
  /// paired one with another key (most likely that device was reinstalled
  /// or reset). Only labels and prompts; never changes trust.
  NearbyDevice _withTrustOf(NearbyDevice n) {
    final t = trust.byDeviceId(n.deviceId);
    String? looksLike;
    if (t == null && n.fingerprint.isNotEmpty) {
      looksLike = sameNameOtherKey(
        trust.devices,
        n.name,
        n.platform,
        n.fingerprint,
      )?.name;
    }
    return n.withTrust(
      t,
      mismatch:
          t != null &&
          n.fingerprint.isNotEmpty &&
          t.fingerprint != n.fingerprint,
      looksLike: looksLike,
    );
  }

  // ---------------------------------------------------------------- approvals

  /// How long an approval dialog waits. Changeable only for tests.
  @visibleForTesting
  Duration approvalTimeout = kApprovalTimeout;

  /// E1 tests: behave like an app older than 0.12.1 (no text messages).
  @visibleForTesting
  bool debugTextUnknown = false;

  /// E1 tests: send a text without the sender-side size check.
  @visibleForTesting
  bool debugSkipTextCheck = false;

  // ------------------------------------------------------------ E1: text

  @override
  Future<void> sendText(
    TrustedDevice dev,
    String body, {
    String? host,
    int? port,
  }) async {
    final problem = textBodyProblem(body);
    if (problem != null && !(debugSkipTextCheck && problem == 'too_long')) {
      throw TextSendException(problem);
    }
    if (!dev.isTrusted) throw const TextSendException('not_trusted');
    final tries = _addressesFor(dev, host, port);
    if (tries.isEmpty) throw const TextSendException('no_address');
    SecureSocket? s;
    Object? err;
    for (final (h, pt) in tries) {
      try {
        s = await _connectTrusted(dev, h, pt);
        break;
      } on PairingException {
        rethrow;
      } catch (e) {
        err = e;
      }
    }
    final sock = s;
    if (sock == null) {
      recordException('text_connect', err ?? 'no_address', quiet: true);
      throw const TextSendException('no_address');
    }
    final reader = FrameReader(sock);
    try {
      sock.add(jsonFrame({'t': 'text', 'v': kProtocolVersion, 'body': body}));
      await _flushOrClosed(sock);
      // The other user answers a question: allow as long as files get.
      final r = await reader.nextJson(
        approvalTimeout + const Duration(seconds: 15),
      );
      if (r['t'] == 'text_ok') return;
      final reason = '${r['reason'] ?? 'refused'}';
      throw TextSendException(
        reason == 'unknown_message' ? 'old_peer' : reason,
      );
    } on TextSendException {
      rethrow;
    } catch (e) {
      recordException('text_send', e, quiet: true);
      throw const TextSendException('failed');
    } finally {
      sock.destroy();
      await reader.cancel();
    }
  }

  /// E1: a text from a trusted device. Always asked (never received
  /// silently); the content is never logged or stored.
  Future<void> _serverText(
    SecureSocket s,
    TrustedDevice dev,
    Map<String, dynamic> m,
  ) async {
    final body = m['body'];
    if (body is! String || textBodyProblem(body) != null) {
      s.add(
        jsonFrame({
          't': 'decline',
          'reason': body is String && body.trim().isEmpty
              ? 'empty'
              : 'too_long',
        }),
      );
      return;
    }
    final req = PendingRequest(
      id: randomHex(8),
      kind: RequestKind.text,
      peerName: dev.name,
      peerPlatform: dev.platform,
      deviceId: dev.deviceId,
      peerVerified: dev.isVerified,
      textBody: body,
    );
    if (!await _ask(req)) {
      s.add(
        jsonFrame({
          't': 'decline',
          'reason': req.expired ? 'expired' : 'declined',
        }),
      );
      return;
    }
    s.add(jsonFrame({'t': 'text_ok'}));
    final h = history;
    if (h != null) {
      final now = DateTime.now().toUtc();
      _keep(
        h.add(
          HistoryEntry(
            id: req.id,
            direction: HistoryDirection.received,
            outcome: HistoryOutcome.completed,
            peerName: dev.name,
            peerDeviceId: dev.deviceId,
            fileCount: 0,
            totalBytes: 0,
            bytesDone: 0,
            createdAt: now,
            updatedAt: now,
            message: 'Text received',
          ),
        ),
      );
    }
  }

  /// Time allowed for the first message after TLS. Changeable only for tests.
  @visibleForTesting
  Duration firstMessageTimeout = kFirstMessageTimeout;

  /// Time a pairing client (after `pair_hello`) has for its user to compare
  /// the code before sending `pair_req`. Changeable only for tests.
  @visibleForTesting
  Duration pairCompareTimeout = kPairHelloWait;

  /// A3: see [kPairCooldown]. Changeable only for tests.
  @visibleForTesting
  Duration pairCooldown = kPairCooldown;

  @visibleForTesting
  Future<bool> debugAsk(PendingRequest r) => _ask(r);

  Future<bool> _ask(PendingRequest r) async {
    if (debugAutoDecide != null) return debugAutoDecide!(r);
    _pending.add(r);
    notifyListeners();
    try {
      return await r.decision.timeout(
        approvalTimeout,
        onTimeout: () {
          r.expire();
          return false;
        },
      );
    } finally {
      _pending.remove(r);
      notifyListeners();
    }
  }

  // ------------------------------------------------------------ TLS contexts

  SecurityContext _ownContext({bool withCert = true}) {
    final c = SecurityContext(withTrustedRoots: false);
    if (withCert) {
      c
        ..useCertificateChainBytes(utf8.encode(identity.certPem))
        ..usePrivateKeyBytes(utf8.encode(identity.keyPem));
    }
    return c;
  }

  /// Server context trusts ONLY certificates of currently trusted devices,
  /// so TLS itself rejects unknown or revoked client certificates.
  SecurityContext _serverContext() {
    final c = _ownContext();
    for (final d in trust.devices.where((d) => d.isTrusted)) {
      c.setTrustedCertificatesBytes(utf8.encode(d.certPem));
    }
    return c;
  }

  // ------------------------------------------------------------------ server

  int _sessions = 0;
  int _handshaking = 0;

  @visibleForTesting
  int get debugOpenSessions => _sessions;

  Future<void> _onIncoming(Socket raw) async {
    if (_sessions >= kMaxSessions || _handshaking >= kMaxHandshakes) {
      raw.destroy(); // too many at once: refuse immediately
      return;
    }
    _sessions++;
    _handshaking++;
    diagCounters.incomingConnections++;
    var handshakeDone = false;
    void endHandshake() {
      if (!handshakeDone) {
        handshakeDone = true;
        _handshaking--;
      }
    }

    try {
      await _onIncomingSession(raw, endHandshake);
    } finally {
      endHandshake();
      _sessions--;
    }
  }

  Future<void> _onIncomingSession(
    Socket raw,
    void Function() endHandshake,
  ) async {
    SecureSocket s;
    String? fromAddr;
    try {
      fromAddr = raw.remoteAddress.address;
    } catch (_) {}
    try {
      // Small control messages must not wait ~40 ms (Nagle + delayed ACK).
      raw.setOption(SocketOption.tcpNoDelay, true);
      s = await SecureSocket.secureServer(
        raw,
        _serverContext(),
        requestClientCertificate: true,
      ).timeout(kHandshakeTimeout);
      // Write errors after the peer left (broken pipe) surface here; the
      // session code already handles the lost connection.
      unawaited(s.done.then((_) {}, onError: (_) {}));
    } catch (e) {
      // Unknown, revoked or broken client certificate: rejected by TLS.
      _noteRejected(fromAddr);
      diagCounters.incomingTlsRejected++;
      recordProblem(
        'incoming_${classifyError(e)}',
        'Incoming connection: secure setup failed (not paired with this '
            'device, revoked, or not Isekai Drop).',
      );
      raw.destroy();
      return;
    }
    final reader = FrameReader(s);
    var stage = 'incoming_first_message';
    try {
      var first = await reader.nextJson(firstMessageTimeout);
      endHandshake();
      stage = 'incoming_session';
      final peerCert = s.peerCertificate;
      // "Are you Isekai Drop?" from Search this network. Says only what
      // UDP announcements say anyway, and nothing when not visible.
      if (first['t'] == 'info') {
        if (visible()) {
          s.add(
            jsonFrame({
              't': 'info',
              'v': kProtocolVersion,
              'device_id': identity.deviceId,
              'name': deviceName(),
              'platform': platformName,
              'port': _server?.port,
            }),
          );
        }
        return;
      }
      // Pairing: the client says hello at once, then its user compares the
      // code (can take a while). A3: one such wait per source address and
      // at most kMaxPairHelloWaits overall, so one person on the network
      // cannot block pairing for everyone.
      if (peerCert == null && first['t'] == 'pair_hello') {
        final from = fromAddr ?? '';
        if (_pairHelloFrom.contains(from) ||
            _pairHelloFrom.length >= kMaxPairHelloWaits) {
          s.add(jsonFrame({'t': 'pair_denied', 'reason': 'busy'}));
          return;
        }
        _pairHelloFrom.add(from);
        stage = 'incoming_pair_wait';
        try {
          first = await reader.nextJson(pairCompareTimeout);
        } finally {
          _pairHelloFrom.remove(from);
        }
      }
      if (peerCert == null) {
        // No client certificate: the only thing allowed is a pairing request.
        if (first['t'] == 'pair_req') {
          stage = 'incoming_pairing';
          await _serverPairing(s, reader, first);
        } else {
          recordProblem(
            'incoming_not_paired',
            'A device that is not paired tried to connect. Pair first.',
          );
          s.add(jsonFrame({'t': 'error', 'reason': 'not_trusted'}));
        }
        return;
      }
      final peerFp = fingerprintOfDer(peerCert.der);
      final dev = trust.byFingerprint(peerFp);
      if (dev == null || !dev.isTrusted || blocked.isBlocked(peerFp)) {
        recordProblem(
          'incoming_not_trusted',
          'A device that is no longer trusted tried to connect.',
        );
        s.add(jsonFrame({'t': 'error', 'reason': 'not_trusted'}));
        return;
      }
      switch (first['t']) {
        case 'offer':
          // 0.10.0: an offer that arrives over our Fast direct link keeps
          // the link on until it is finished.
          // (Server sockets do not know their local address, so the
          // sender says which way it came.)
          final route = _routeOfOffer(first);
          final held =
              route != LinkRoute.router && (directHost?.hold() ?? false);
          try {
            await _serverReceive(s, reader, dev, first, route: route);
          } finally {
            if (held) directHost!.release();
          }
        case 'direct_req':
          await _serverDirect(s, reader, dev);
        case 'speed':
          final route = _routeOfOffer(first);
          final held =
              route != LinkRoute.router && (directHost?.hold() ?? false);
          try {
            await _serverSpeed(s, reader, dev, first);
          } finally {
            if (held) directHost!.release();
          }
        case 'ping':
          s.add(jsonFrame({'t': 'pong'}));
        case 'text' when !debugTextUnknown:
          await _serverText(s, dev, first);
        default:
          s.add(jsonFrame({'t': 'error', 'reason': 'unknown_message'}));
      }
    } catch (e) {
      // Connection problems end this session only.
      recordException(stage, e);
    } finally {
      try {
        await s.flush();
      } catch (_) {}
      s.destroy();
      await reader.cancel();
    }
  }

  // ------------------------------------------------------- Speed test

  bool _speedBusy = false;

  /// What the awake hook holds during a Speed test (shown in the report).
  String? _speedAwake;

  Future<void> _awake(bool on) async {
    try {
      final n = await speedProbes.awake?.call(on);
      _speedAwake = on ? n : null;
    } catch (_) {}
  }

  /// Tests: pretend to be an app without these Speed test features.
  @visibleForTesting
  List<String>? speedCapsForTest;

  /// 0.10.2 Speed test features this app has; old apps send none.
  List<String> get _speedCaps =>
      speedCapsForTest ?? ['streams', if (speedProbes.native != null) 'native'];

  static String _laneKey(bool raw, int streams) =>
      '${raw ? 'raw_tcp' : 'tls_lane'}${streams > 1 ? '_$streams' : ''}';

  /// Live Wi-Fi facts for the Speed test (no names or addresses).
  Future<Map<String, Object?>> _speedLink([Socket? sock]) async {
    final m = Map<String, Object?>.of(await readLinkInfo(speedProbes));
    // 0.10.2: which interface the test connection really uses (name only).
    if (sock != null) {
      InternetAddress? local;
      try {
        local = sock.address;
      } catch (_) {}
      final name = await interfaceNameFor(local);
      if (name != null) m['iface'] = name;
    }
    if (_speedAwake != null) m['awake'] = _speedAwake;
    final j = _joinedInfo;
    if (j != null) {
      m['directMbps'] ??= j.linkMbps;
      m['directTxMbps'] ??= j.txMbps;
      m['directRxMbps'] ??= j.rxMbps;
      m['directMhz'] ??= j.frequencyMhz;
    }
    if (directHost?.active == true) {
      m['directMhz'] ??= directHost?.current?.frequencyMhz;
      if (m['directMbps'] == null) {
        m['note'] ??= 'this device hosts the Fast direct link; Android does not report its link speed';
      }
    }
    m.removeWhere((k, v) => v == null);
    return m;
  }

  static int _clampInt(Object? v, int lo, int hi, int def) =>
      v is int ? (v < lo ? lo : (v > hi ? hi : v)) : def;

  /// Receiving end of a Speed test. Only zeros travel; nothing is saved.
  Future<void> _serverSpeed(
    SecureSocket s,
    FrameReader reader,
    TrustedDevice dev,
    Map<String, dynamic> first,
  ) async {
    if (!acceptingFiles()) {
      s.add(jsonFrame({'t': 'error', 'reason': 'not_accepting'}));
      return;
    }
    if (_speedBusy) {
      s.add(jsonFrame({'t': 'error', 'reason': 'busy'}));
      return;
    }
    _speedBusy = true;
    LaneServer? lane;
    int? nativeId;
    await _awake(true);
    try {
      final bytes = _clampInt(
        first['bytes'],
        1000000,
        1000000000,
        kSpeedTestBytes,
      );
      final limit = Duration(
        milliseconds: _clampInt(first['ms'], 1000, 30000, 15000),
      );
      s.add(
        jsonFrame({
          't': 'speed_ok',
          'platform': platformName,
          'link': await _speedLink(s),
          'caps': _speedCaps,
        }),
      );
      await _flushOrClosed(s);
      while (true) {
        final m = await reader.nextJson(
          limit * 3 + const Duration(seconds: 30),
        );
        switch (m['t']) {
          case 'lane':
            final raw = m['raw'] == true;
            final streams = _clampInt(m['streams'], 1, kLaneMaxStreams, 1);
            final key = _laneKey(raw, streams);
            try {
              lane = await LaneServer.start(
                raw: raw,
                streams: streams,
                bindAddress: bindAddress,
                keys: raw
                    ? null
                    : LaneKeys(
                        certPem: identity.certPem,
                        keyPem: identity.keyPem,
                        peerCertPem: dev.certPem,
                        peerFingerprint: dev.fingerprint,
                      ),
              );
            } catch (_) {
              s.add(jsonFrame({'t': 'lane_ready', 'error': 'bind_failed'}));
              continue;
            }
            s.add(
              jsonFrame({
                't': 'lane_ready',
                'port': lane.port,
                'token': lane.token,
              }),
            );
            SpeedSample res;
            final ln = lane;
            final sinking = ln.sink();
            // Keep the error from escaping while the end message is read.
            sinking.ignore();
            try {
              final end = await reader.nextJson(
                limit + const Duration(seconds: 25),
              );
              final n = end['n'];
              if (end['t'] != 'lane_end' || n is! int) {
                throw const FormatException('Unexpected message');
              }
              ln.sinkEnd(n < 0 ? 0 : n);
              final r = await sinking.timeout(const Duration(seconds: 15));
              res = SpeedSample(
                key,
                r.bytes,
                r.micros,
                note: r.note == null ? null : 'receiver: ${r.note}',
              );
            } catch (e) {
              res = SpeedSample.failed(key, 'failed (${classifyError(e)})');
            } finally {
              lane.close();
              lane = null;
            }
            s.add(jsonFrame({'t': 'result', 's': res.toJson()}));
          case 'native':
            // 0.10.2: the same zeros through native code (no Dart).
            final streams = _clampInt(m['streams'], 1, kLaneMaxStreams, 1);
            final key = 'native_tcp${streams > 1 ? '_$streams' : ''}';
            final np = speedProbes.native;
            final token = randomHex(16);
            try {
              if (np == null) throw const SpeedTestException('no_native');
              final (id, port) = await np.sinkStart(streams, token);
              nativeId = id;
              s.add(
                jsonFrame({'t': 'native_ready', 'port': port, 'token': token}),
              );
            } catch (_) {
              s.add(jsonFrame({'t': 'native_ready', 'error': 'not_available'}));
              break;
            }
            await _flushOrClosed(s);
            SpeedSample res;
            try {
              final end = await reader.nextJson(
                limit + const Duration(seconds: 25),
              );
              final n = end['n'];
              if (end['t'] != 'native_end' || n is! int) {
                throw const FormatException('Unexpected message');
              }
              res = await np.sinkEnd(
                nativeId,
                key,
                n < 0 ? 0 : n,
                const Duration(seconds: 15),
              );
            } catch (e) {
              res = SpeedSample.failed(key, 'failed (${classifyError(e)})');
            } finally {
              nativeId = null;
            }
            s.add(jsonFrame({'t': 'result', 's': res.toJson()}));
          case 'main':
            // Data frames in this connection until 'main_end'.
            var n = 0;
            Stopwatch? sw;
            while (true) {
              final fr = await reader.next(limit + const Duration(seconds: 25));
              if (fr.type == frameData) {
                sw ??= Stopwatch()..start();
                n += fr.payload.length;
                continue;
              }
              if (fr.isJson && fr.messageType == 'main_end') break;
              throw const FormatException('Unexpected message');
            }
            final res = SpeedSample(
              'tls_main',
              n,
              sw?.elapsedMicroseconds ?? 0,
            );
            s.add(jsonFrame({'t': 'result', 's': res.toJson()}));
          case 'local':
            final list = await runLocalSpeedTests(
              speedProbes,
              tempDir,
              bytes: bytes,
              limit: limit,
            );
            s.add(
              jsonFrame({
                't': 'local_result',
                's': [for (final x in list) x.toJson()],
                'link': await _speedLink(s),
              }),
            );
          case 'bye':
            return;
          default:
            throw const FormatException('Unexpected message');
        }
        await _flushOrClosed(s);
      }
    } finally {
      lane?.close();
      final id = nativeId;
      if (id != null) {
        speedProbes.native
            ?.sinkEnd(id, 'native_tcp', 0, Duration.zero)
            .ignore();
      }
      await _awake(false);
      _speedBusy = false;
    }
  }

  @override
  Future<SpeedReport> runSpeedTest(
    TrustedDevice dev, {
    bool tryFastDirect = false,
    void Function(String stage)? onStage,
    int bytes = kSpeedTestBytes,
    Duration limit = kSpeedStepLimit,
    String appVersion = '',
    String? host,
    int? port,
  }) async {
    if (_speedBusy) throw const SpeedTestException('busy');
    _speedBusy = true;
    final notes = <String>[];
    final network = <SpeedSample>[];
    var local = <SpeedSample>[];
    var peerLocal = <SpeedSample>[];
    var peerLink = <String, Object?>{};
    var peerPlatform = dev.platform;
    _DirectUse? direct;
    SecureSocket? s;
    FrameReader? reader;
    var route = LinkRoute.router;
    await _awake(true);
    try {
      onStage?.call('connect');
      final tries = _addressesFor(dev, host, port);
      if (tries.isEmpty) throw const SpeedTestException('no_address');
      if (tryFastDirect) {
        final skip = directSkipReason(
          enabled: true,
          canJoin: directLinks?.canJoin ?? false,
          peerPlatform: dev.platform,
          totalBytes: 1 << 40,
          minBytes: 0,
        );
        if (directHost?.active == true || _joinedLink != null) {
          notes.add('A Fast direct link was already on; it was used as it is.');
        } else if (skip != null) {
          notes.add('Fast direct not tried: ${explainDirectError(skip)}');
        } else {
          final probe = TransferJob(
            id: 'speed-${randomHex(4)}',
            direction: JobDirection.sending,
            peerName: dev.name,
            fileCount: 0,
            totalBytes: bytes,
          );
          direct = await _tryDirect(probe, dev, tries);
          if (direct == null) {
            notes.add(
              'Fast direct could not be set up (${probe.routeNote ?? 'see Diagnostics'}); used the normal network.',
            );
          } else {
            s = direct.sock;
            route = LinkRoute.forKind(direct.link.kind);
          }
        }
      }
      Object? err;
      String? usedHost;
      for (final (h, pt) in s != null ? const <(String, int)>[] : tries) {
        try {
          s = await _connectTrusted(dev, h, pt);
          usedHost = h;
          break;
        } on PairingException {
          rethrow;
        } catch (e) {
          err = e;
        }
      }
      final sock = s;
      if (sock == null) throw err ?? const SpeedTestException('no_address');
      if (direct == null) route = _routeOf(sock, remoteHost: usedHost);
      final rd = reader = FrameReader(sock);
      sock.add(
        jsonFrame({
          't': 'speed',
          'v': kProtocolVersion,
          if (route != LinkRoute.router) 'via': route.name,
          'bytes': bytes,
          'ms': limit.inMilliseconds,
        }),
      );
      await _flushOrClosed(sock);
      final ok = await rd.nextJson(const Duration(seconds: 20));
      if (ok['t'] != 'speed_ok') {
        throw SpeedTestException(
          ok['reason'] == 'unknown_message'
              ? 'old_peer'
              : '${ok['reason'] ?? 'refused'}',
        );
      }
      if (ok['platform'] is String) peerPlatform = ok['platform'] as String;
      if (ok['link'] is Map) {
        peerLink = Map<String, Object?>.from(ok['link'] as Map);
      }
      final caps = ok['caps'] is List ? (ok['caps'] as List) : const [];
      final peerStreams = caps.contains('streams');
      final peerNative = caps.contains('native');
      final peerHost = sock.remoteAddress.address;
      Future<SpeedSample> laneStep(bool raw, [int streams = 1]) async {
        final key = _laneKey(raw, streams);
        onStage?.call(key);
        sock.add(
          jsonFrame({
            't': 'lane',
            'raw': raw,
            if (streams > 1) 'streams': streams,
          }),
        );
        await _flushOrClosed(sock);
        final r = await rd.nextJson(const Duration(seconds: 20));
        if (r['t'] != 'lane_ready' ||
            r['port'] is! int ||
            r['token'] is! String) {
          return SpeedSample.failed(
            key,
            'the other device could not open a test port',
          );
        }
        LaneClient? c;
        String? senderNote;
        var mine = SpeedSample.failed(key, 'could not connect');
        try {
          c = await LaneClient.connect(
            host: peerHost,
            port: r['port'] as int,
            token: r['token'] as String,
            streams: streams,
            keys: raw
                ? null
                : LaneKeys(
                    certPem: identity.certPem,
                    keyPem: identity.keyPem,
                    peerCertPem: dev.certPem,
                    peerFingerprint: dev.fingerprint,
                  ),
          );
          final g = await c.generate(bytes, limit);
          mine = SpeedSample(key, g.bytes, g.micros);
          senderNote = c.note;
        } catch (e) {
          mine = SpeedSample.failed(key, 'failed (${classifyError(e)})');
        }
        sock.add(jsonFrame({'t': 'lane_end', 'n': mine.ok ? mine.bytes : 0}));
        await _flushOrClosed(sock);
        // Close only after the other side counted everything: closing early
        // can reset the connection before its last bytes were read.
        final Map<String, dynamic> res;
        try {
          res = await rd.nextJson(limit + const Duration(seconds: 40));
        } finally {
          c?.close();
        }
        final theirs = SpeedSample.fromJson(res['s']);
        // The receiver's count is what really arrived.
        final note = [
          ?theirs?.note,
          if (senderNote != null) 'sender: $senderNote',
        ].join('; ');
        return theirs != null && theirs.ok
            ? SpeedSample(
                key,
                theirs.bytes,
                theirs.micros,
                note: note.isEmpty ? null : note,
              )
            : (mine.ok ? mine : (theirs ?? mine));
      }

      // 0.10.2: the same zeros through native code on both ends.
      Future<SpeedSample> nativeStep(int streams) async {
        final key = 'native_tcp${streams > 1 ? '_$streams' : ''}';
        onStage?.call(key);
        final np = speedProbes.native!;
        sock.add(jsonFrame({'t': 'native', 'streams': streams}));
        await _flushOrClosed(sock);
        final r = await rd.nextJson(const Duration(seconds: 20));
        if (r['t'] != 'native_ready' ||
            r['port'] is! int ||
            r['token'] is! String) {
          return SpeedSample.failed(
            key,
            'the other device could not open a test port',
          );
        }
        SpeedSample mine;
        try {
          mine = await np.send(
            peerHost,
            r['port'] as int,
            r['token'] as String,
            streams,
            bytes,
            limit,
            key,
          );
        } catch (e) {
          mine = SpeedSample.failed(key, 'failed (${classifyError(e)})');
        }
        sock.add(jsonFrame({'t': 'native_end', 'n': mine.ok ? mine.bytes : 0}));
        await _flushOrClosed(sock);
        final res = await rd.nextJson(limit + const Duration(seconds: 40));
        final theirs = SpeedSample.fromJson(res['s']);
        return theirs != null && theirs.ok
            ? theirs
            : (mine.ok ? mine : (theirs ?? mine));
      }

      network.add(await laneStep(true));
      if (peerStreams) network.add(await laneStep(true, kLaneStreams));
      if (speedProbes.native != null && peerNative) {
        network.add(await nativeStep(1));
        network.add(await nativeStep(kLaneStreams));
      } else {
        notes.add(
          speedProbes.native == null
              ? 'Native TCP rows run only when this device is an Android phone.'
              : 'Native TCP rows skipped: the other device is not an Android phone with app 0.10.2 or newer.',
        );
      }
      network.add(await laneStep(false));
      if (peerStreams) {
        network.add(await laneStep(false, kLaneStreams));
      } else {
        notes.add(
          'The other device has an app older than 0.10.2: 4-stream rows skipped.',
        );
      }
      onStage?.call('tls_main');
      sock.add(jsonFrame({'t': 'main'}));
      final zeros = Uint8List(kDataFrameBytes);
      final head = frameHeader(frameData, zeros.length);
      final sw = Stopwatch()..start();
      var sent = 0;
      var since = 0;
      while (sent < bytes && sw.elapsed < limit) {
        sock.add(head);
        sock.add(zeros);
        sent += zeros.length;
        since += zeros.length;
        if (since >= kFlushEveryBytes) {
          since = 0;
          await _flushOrClosed(sock);
        }
      }
      sock.add(jsonFrame({'t': 'main_end'}));
      await _flushOrClosed(sock);
      final mr = await rd.nextJson(limit + const Duration(seconds: 40));
      network.add(
        SpeedSample.fromJson(mr['s']) ??
            SpeedSample.failed('tls_main', 'no result'),
      );
      // Both devices test their disks at the same time.
      onStage?.call('local');
      sock.add(jsonFrame({'t': 'local'}));
      await _flushOrClosed(sock);
      final mineF = runLocalSpeedTests(
        speedProbes,
        tempDir,
        bytes: bytes,
        limit: limit,
        onStep: (k) => onStage?.call(k),
      );
      final pr = await rd.nextJson(limit * 6 + const Duration(seconds: 60));
      local = await mineF;
      peerLocal = [
        for (final x in (pr['s'] as List? ?? const []))
          ?SpeedSample.fromJson(x),
      ];
      if (pr['link'] is Map) {
        peerLink = Map<String, Object?>.from(pr['link'] as Map);
      }
      try {
        sock.add(jsonFrame({'t': 'bye'}));
        await _flushOrClosed(sock);
      } catch (_) {}
      notes.add(
        'Both devices ran their disk steps at the same time, as in a real transfer.',
      );
      final myLink = await _speedLink(sock);
      final isDirect = route != LinkRoute.router;
      notes.addAll(linkWarnings('This device', myLink, direct: isDirect));
      notes.addAll(
        linkWarnings('The other device', peerLink, direct: isDirect),
      );
      return SpeedReport(
        appVersion: appVersion,
        at: DateTime.now(),
        myPlatform: platformName,
        peerName: dev.name,
        peerPlatform: peerPlatform,
        route: route.name,
        network: network,
        local: local,
        peerLocal: peerLocal,
        link: myLink,
        peerLink: peerLink,
        notes: notes,
      );
    } finally {
      s?.destroy();
      await reader?.cancel();
      await direct?.close(directLinks);
      await _awake(false);
      _speedBusy = false;
    }
  }

  // ------------------------------------------------------- Fast direct

  /// Which way a connected socket goes: over a link this device hosts or
  /// joined, or through the normal network (router).
  LinkRoute _routeOf(Socket s, {String? remoteHost}) {
    String? local;
    try {
      local = s.address.address;
    } catch (_) {}
    final hosted = directHost?.current;
    if (hosted != null && local == hosted.hostIp) {
      return LinkRoute.forKind(hosted.kind);
    }
    final joined = _joinedLink;
    if (joined != null && remoteHost == joined.hostIp) {
      return LinkRoute.forKind(joined.kind);
    }
    return LinkRoute.router;
  }

  LinkRoute _routeOfOffer(Map<String, dynamic> offer) {
    final via = offer['via'];
    final hosted = directHost?.current;
    final joined = _joinedLink;
    if (via is! String || via == LinkRoute.router.name) return LinkRoute.router;
    if (hosted == null && joined == null) return LinkRoute.router;
    for (final r in LinkRoute.values) {
      if (r.name == via) return r;
    }
    return LinkRoute.router;
  }

  void _setJobRoute(TransferJob job, LinkRoute route, {DirectJoin? join}) {
    String? detail;
    if (route != LinkRoute.router) {
      final link = directHost?.current ?? _joinedLink;
      final mhz = join?.frequencyMhz ?? link?.frequencyMhz;
      final mbps = join?.linkMbps;
      detail = [
        if (mhz != null) bandLabelFor(mhz),
        if (mbps != null && mbps > 0) 'link $mbps Mbps',
      ].join(', ');
      if (detail.isEmpty) detail = null;
    }
    job.setRoute(route, detail: detail);
  }

  /// A trusted device asks this one to make a Fast direct link (it is about
  /// to send something big). Answers with the link details, then keeps the
  /// link on while this control connection stays open.
  Future<void> _serverDirect(
    SecureSocket s,
    FrameReader reader,
    TrustedDevice dev,
  ) async {
    final mgr = directHost;
    final plat = directLinks;
    void no(String reason) {
      diagLog.add(
        'direct_host_$reason',
        'Fast direct (receiving): not made: ${explainDirectError(reason)}',
      );
      s.add(jsonFrame({'t': 'direct_no', 'reason': reason}));
    }

    if (mgr == null || plat == null) return no('unsupported');
    if (!fastDirect()) return no('off');
    if (!acceptingFiles()) return no('not_accepting');
    final perm = await plat.permissionState();
    if (perm != 'granted') {
      final code = perm == 'denied' ? 'no_permission' : perm;
      lastDirectProblem =
          'Another device wanted a Fast direct link, but: '
          '${explainDirectError(code)}';
      notifyListeners();
      return no(code);
    }
    final DirectLinkInfo info;
    try {
      info = await mgr.acquire();
    } on DirectLinkException catch (e) {
      lastDirectProblem = explainDirectError(e.code);
      notifyListeners();
      return no(e.code);
    }
    try {
      lastDirectProblem = null;
      diagLog.add(
        'direct_host_ok',
        'Fast direct (receiving): ${info.kind.label} link on, ${info.bandLabel}.',
      );
      s.add(
        jsonFrame({
          't': 'direct_ok',
          'link': info.toJson(),
          'port': _server?.port ?? port,
        }),
      );
      await s.flush();
      // Wait for "direct_end" or the connection to close.
      try {
        while (true) {
          final m = await reader.nextJson(const Duration(hours: 12));
          if (m['t'] == 'direct_end') break;
        }
      } catch (_) {}
    } finally {
      mgr.release();
    }
  }

  Future<void> _serverPairing(
    SecureSocket s,
    FrameReader reader,
    Map<String, dynamic> m,
  ) async {
    final certPem = m['cert'] as String? ?? '';
    final peerId = m['device_id'] as String? ?? '';
    final name = _cleanName(m['name']);
    final platform = _cleanName(m['platform']);
    String peerFp;
    try {
      if (certPem.length > 8192 || peerId.isEmpty) {
        throw const FormatException();
      }
      SecurityContext(withTrustedRoots: false)
          .setTrustedCertificatesBytes(utf8.encode(certPem));
      peerFp = fingerprintOfCertPem(certPem);
    } catch (_) {
      s.add(jsonFrame({'t': 'pair_denied', 'reason': 'bad_certificate'}));
      return;
    }
    if (peerFp == identity.fingerprint) {
      s.add(jsonFrame({'t': 'pair_denied', 'reason': 'same_device'}));
      return;
    }
    // A3: blocked keys and keys declined a moment ago get no dialog.
    if (blocked.isBlocked(peerFp)) {
      diagLog.add('pair_blocked', 'A blocked device asked to pair (refused).');
      s.add(jsonFrame({'t': 'pair_denied', 'reason': 'declined'}));
      return;
    }
    if (_inPairCooldown(peerFp)) {
      s.add(jsonFrame({'t': 'pair_denied', 'reason': 'cooldown'}));
      return;
    }
    // One pairing question at a time: a flood of requests from the network
    // must not fill the screen with prompts.
    if (_pairingOpen) {
      s.add(jsonFrame({'t': 'pair_denied', 'reason': 'busy'}));
      return;
    }
    _pairingOpen = true;
    try {
      final pp = m['port'];
      await _serverPairingAsk(
        s,
        reader,
        peerId,
        name,
        platform,
        certPem,
        peerFp,
        peerPort: pp is int && pp > 0 && pp < 65536 ? pp : null,
        offer: _PairOffer.parse(m['offer']),
        qrVerified: m['qr'] == true,
      );
    } finally {
      _pairingOpen = false;
    }
  }

  /// 0.11.2: a device on the network that this device just refused (its
  /// key is not one of the paired ones) while it has the name of a paired
  /// device or a paired device id. Shown on Home as "pair again" - the
  /// old pairing is never re-trusted silently.
  @override
  RejectedPeer? rejectedPeer;

  @override
  void dismissRejectedPeer() {
    rejectedPeer = null;
    notifyListeners();
  }

  void _noteRejected(String? addr) {
    if (addr == null) return;
    NearbyDevice? n;
    for (final d in _nearby.values) {
      if (d.host == addr) n = d;
    }
    if (n == null || !n.needsRepair) return;
    final old =
        n.trusted ??
        sameNameOtherKey(trust.devices, n.name, n.platform, n.fingerprint);
    if (old == null) return;
    rejectedPeer = RejectedPeer(
      nearbyId: n.deviceId,
      name: n.name,
      pairedName: old.name,
      at: DateTime.now(),
    );
    diagLog.add(
      'incoming_key_changed',
      'A device with the name of a paired device tried to connect with '
          'another key (reinstalled or reset?). Pair again to use it.',
    );
    notifyListeners();
  }

  bool _pairingOpen = false;

  /// How long a one-tap "pair and send" acceptance covers the send.
  @visibleForTesting
  Duration preApprovalTtl = const Duration(minutes: 3);
  final Map<String, _PreApproval> _preApproved = {};

  /// A3: source addresses with an open `pair_hello` wait.
  final Set<String> _pairHelloFrom = {};

  /// A3: key fingerprint -> when it was declined (or the question expired).
  final Map<String, DateTime> _pairDeclinedAt = {};

  bool _inPairCooldown(String fp) {
    final now = DateTime.now();
    _pairDeclinedAt.removeWhere((_, at) => now.difference(at) >= pairCooldown);
    return _pairDeclinedAt.containsKey(fp);
  }

  Future<void> _serverPairingAsk(
    SecureSocket s,
    FrameReader reader,
    String peerId,
    String name,
    String platform,
    String certPem,
    String peerFp, {
    int? peerPort,
    _PairOffer? offer,
    bool qrVerified = false,
  }) async {
    final known = trust.byDeviceId(peerId);
    // 0.11.2: a new device id with the name and platform of a paired device
    // (that device was most likely reinstalled or reset). The prompt says
    // so; accepting replaces that old pairing. Nothing happens without Accept.
    final lookalike = known == null
        ? sameNameOtherKey(trust.devices, name, platform, peerFp)
        : null;
    final req = PendingRequest(
      id: randomHex(8),
      kind: RequestKind.pairing,
      peerName: name,
      peerPlatform: platform,
      code: verificationCode(identity.fingerprint, peerFp),
      keyChanged: known != null && known.fingerprint != peerFp,
      replacesName: lookalike?.name,
      fileNames: offer?.names ?? const [],
      totalBytes: offer?.bytes ?? 0,
      offerCount: offer?.count ?? 0,
      qrVerified: qrVerified,
    );
    // C2: the other device closed the connection (its user tapped Cancel
    // or said the codes differ): remove the question, pair nothing.
    var left = false;
    reader
        .next(kApprovalTimeout + const Duration(minutes: 1))
        .then<void>(
          (_) {},
          onError: (_) {
            left = true;
            req.expire();
          },
        )
        .ignore();
    final ok = await _ask(req);
    if (left) return; // nobody to answer; no cooldown, nothing saved
    if (!ok) {
      if (req.blockRequested) {
        await blocked.block(peerFp, name: name, platform: platform);
        diagLog.add('pair_blocked', 'You blocked a device from pairing.');
        notifyListeners();
      } else {
        if (_pairDeclinedAt.length > 256) _pairDeclinedAt.clear();
        _pairDeclinedAt[peerFp] = DateTime.now();
      }
      s.add(jsonFrame({'t': 'pair_denied', 'reason': 'declined'}));
      return;
    }
    if (lookalike != null) await trust.forget(lookalike.id);
    rejectedPeer = null;
    await trust.addTrusted(
      deviceId: peerId,
      name: name,
      platform: platform,
      certPem: certPem,
      host: s.remoteAddress.address,
      port: peerPort,
      // Plain first pairing is Verified only after this user compared the
      // code, or the other side already matched a QR code. Already-paired
      // devices keep whatever they had.
      verified:
          (trust.byFingerprint(peerFp)?.isVerified ?? false) ||
          req.codeWasChecked ||
          req.qrVerified,
    );
    if (offer != null && acceptingFiles()) {
      _preApproved[peerFp] = _PreApproval(
        offer.tid,
        DateTime.now().add(preApprovalTtl),
      );
    }
    s.add(
      jsonFrame({
        't': 'pair_ok',
        'device_id': identity.deviceId,
        'name': deviceName(),
        'platform': platformName,
        'port': _server?.port,
      }),
    );
    _refreshNearbyTrust();
    notifyListeners();
  }

  Future<void> _serverReceive(
    SecureSocket s,
    FrameReader reader,
    TrustedDevice dev,
    Map<String, dynamic> offer, {
    LinkRoute route = LinkRoute.router,
  }) async {
    final files = (offer['files'] as List?) ?? const [];
    if (files.isEmpty || files.length > 10000) {
      s.add(jsonFrame({'t': 'decline', 'reason': 'bad_offer'}));
      return;
    }
    if (!acceptingFiles()) {
      s.add(jsonFrame({'t': 'decline', 'reason': 'not_accepting'}));
      return;
    }
    final names = <String>[];
    final sizes = <int>[];
    for (final f in files) {
      final m = f as Map<String, dynamic>;
      final size = m['size'];
      if (size is! int || size < 0) {
        s.add(jsonFrame({'t': 'decline', 'reason': 'bad_offer'}));
        return;
      }
      names.add(
        sanitizeRelativePath(
          (m['path'] as String?) ?? (m['name'] as String? ?? 'file'),
        ),
      );
      sizes.add(size);
    }
    if (!offerSizesOk(sizes)) {
      recordProblem(
        'incoming_offer_too_big',
        'Receiving: refused a file list with a file above 8 TiB or more '
            'than 16 TiB in total.',
      );
      s.add(jsonFrame({'t': 'decline', 'reason': 'bad_offer'}));
      return;
    }
    final total = sizes.fold<int>(0, (a, b) => a + b);

    // Resume (optional): only for this sender's key + this transfer id.
    final rawTid = offer['tid'];
    final tid =
        rawTid is String && RegExp(r'^[0-9a-f]{16,64}$').hasMatch(rawTid)
        ? rawTid
        : null;
    final store = tid == null ? null : resume;
    final offerList = [
      for (var i = 0; i < names.length; i++) (names[i], sizes[i]),
    ];
    ResumeState? state;
    var already = 0;
    DirectSaveTarget? resumedDirect;
    var resumedOffset = 0;
    if (store != null) {
      state = await store.load(dev.fingerprint, tid!);
      if (state != null && !state.matches(offerList)) {
        await store.discard(state.key);
        state = null;
      }
      if (state != null) {
        for (final i in state.done.keys) {
          already += sizes[i];
        }
        final pi = state.partialIndex;
        if (pi != null) {
          final id = state.partialDirect;
          if (id == null) {
            already += await store.partialLength(state, pi);
          } else {
            // C1: the partial data is in a hidden Downloads item.
            resumedDirect = _directOn ? await directSaver!.reopen(id) : null;
            var n = 0;
            if (resumedDirect != null) {
              try {
                n = await resumedDirect.length();
              } catch (e) {
                recordException('direct_reopen', e);
              }
            }
            if (resumedDirect == null || n <= 0 || n > sizes[pi]) {
              // Gone or unusable: start this file again from byte 0.
              await _dropDirect(resumedDirect, id);
              resumedDirect = null;
              state.partialDirect = null;
              state.partialIndex = null;
              await store.save(state);
            } else {
              already += n;
              resumedOffset = n;
            }
          }
        }
      }
    }

    // Audit #16: refuse at once if this device cannot hold the files.
    // C1: when the finished file is COPIED into Downloads (Android without
    // direct writing), both copies exist for a moment: ask for 2x.
    final rest = total - already;
    final need =
        (finalizeCopies && !_directOn ? 2 * rest : rest) + kFreeSpaceMargin;
    int? free;
    try {
      free = await freeSpace?.call(tempDir);
    } catch (_) {}
    if (free != null && free < need) {
      recordProblem(
        'no_free_space',
        'Not enough free space to receive '
            '(${_mb(need)} MB needed, ${_mb(free)} MB free).',
      );
      s.add(
        jsonFrame({
          't': 'decline',
          'reason': 'no_space',
          'need': need,
          'free': free,
        }),
      );
      await _closeDirect(resumedDirect);
      return;
    }

    final job = TransferJob(
      id: randomHex(8),
      direction: JobDirection.receiving,
      peerName: dev.name,
      fileCount: names.length,
      totalBytes: total,
      peerDeviceId: dev.deviceId,
      peerPlatform: dev.platform,
      trustedId: dev.id,
      fileNames: names,
    );
    _setJobRoute(job, route);
    job.peerPauseLimit = peerPauseLimit;
    final req = PendingRequest(
      id: job.id,
      kind: RequestKind.transfer,
      peerName: dev.name,
      peerPlatform: dev.platform,
      fileNames: names,
      totalBytes: total,
      job: job,
      resumeBytes: already,
      deviceId: dev.deviceId,
      peerVerified: dev.isVerified,
    );
    // Auto-receive only from VERIFIED devices, and only when switched on.
    // 0.9.1: or when the user just accepted a one-tap "pair and send" from
    // this exact key for this exact transfer (one-time, expires quickly).
    final pre = _preApproved.remove(dev.fingerprint);
    final preOk =
        pre != null &&
        tid != null &&
        pre.tid == tid &&
        DateTime.now().isBefore(pre.until);
    // D3: or when "Always allow this device" is on (verified only).
    final auto =
        preOk || (dev.isVerified && (dev.alwaysAllow || autoAccept(dev)));
    if (!auto && !await _ask(req)) {
      s.add(jsonFrame({'t': 'decline', 'reason': 'declined'}));
      await _closeDirect(resumedDirect);
      return;
    }
    if (!auto && req.alwaysAllow && dev.isVerified) {
      await trust.setAlwaysAllow(dev.id, true);
      notifyListeners();
    }
    _jobs.insert(0, job);
    notifyListeners();
    final useFlow = !debugIgnoreFlow && offer['flow'] == 1;
    var discardState = false;
    // 0.10.1: a data lane for the file bytes, when the sender supports it.
    LaneServer? lane;
    if (useLanes && offer['lanes'] == 1) {
      try {
        if (debugFailLaneStart) throw const LaneException('debug');
        final want = offer['lane_streams'];
        lane = await LaneServer.start(
          bindAddress: bindAddress,
          streams: want is int
              ? want.clamp(1, laneStreams.clamp(1, kLaneMaxStreams))
              : 1,
          keys: LaneKeys(
            certPem: identity.certPem,
            keyPem: identity.keyPem,
            peerCertPem: dev.certPem,
            peerFingerprint: dev.fingerprint,
          ),
        );
      } catch (e) {
        diagLog.add(
          'lane_start_failed',
          'Receiving: background data connection not available; using the main connection.',
        );
      }
    }
    job.onCancel = () {
      discardState = true;
      try {
        s.add(jsonFrame({'t': 'cancel'}));
      } catch (_) {}
      s.destroy();
      lane?.close();
    };
    job.onPauseChanged = (p) {
      lane?.setPaused(p);
      try {
        s.add(jsonFrame({'t': p ? 'pause' : 'resume'}));
      } catch (_) {}
    };
    if (store != null) {
      state ??= await store.create(
        dev.fingerprint,
        tid!,
        offerList,
        freeBytes: free,
      );
    }
    final offsets = <int, int>{};
    if (state != null) {
      final pi = state.partialIndex;
      if (pi != null && !state.done.containsKey(pi)) {
        final n = state.partialDirect != null
            ? resumedOffset
            : await store!.partialLength(state, pi);
        if (n > 0) offsets[pi] = n;
      }
      for (final e in state.done.entries) {
        job.savedTo.add(e.value);
        job.filesDone++;
      }
    }
    final lastCredit = <int, int>{};
    void noteRead(int fileIndex, int absoluteGot) {
      if (!useFlow) return;
      final last = lastCredit[fileIndex] ?? (offsets[fileIndex] ?? 0);
      if (absoluteGot - last < kFlowCreditBytes) return;
      lastCredit[fileIndex] = absoluteGot;
      s.add(jsonFrame({'t': 'credit', 'n': absoluteGot}));
      unawaited(_flushOrClosed(s));
    }

    job.start();
    if (already > 0) job.addResumed(already);
    s.add(
      jsonFrame({
        't': 'accept',
        if (useFlow) 'flow': 1,
        if (lane != null)
          'lane': {
            'port': lane.port,
            'token': lane.token,
            if (lane.streams > 1) 'streams': lane.streams,
          },
        if (state != null) ...{
          'skip': state.done.keys.toList()..sort(),
          'offsets': {for (final e in offsets.entries) '${e.key}': e.value},
        },
      }),
    );
    await s.flush();
    final batch = state != null ? store!.batchFor(state) : ReceiveBatch();
    File? temp;
    RandomAccessFile? out;
    FileHasher? hasher;
    var keepPartial = false;
    // C1: the hidden Downloads item of the current file (Android 10+).
    DirectSaveTarget? direct;
    // A control message read while the lane was busy (still pending).
    Future<Frame>? ctlRead;
    Map<String, dynamic>? early;
    Future<Map<String, dynamic>> nextCtl() async {
      final e = early;
      if (e != null) {
        early = null;
        return e;
      }
      final pending = ctlRead;
      if (pending == null) return _nextControl(reader, job);
      ctlRead = null;
      final m = (await pending.timeout(const Duration(seconds: 60))).json;
      switch (m['t']) {
        case 'pause':
          job.setPeerPaused(true);
          return _nextControl(reader, job);
        case 'resume':
          job.setPeerPaused(false);
          return _nextControl(reader, job);
      }
      return m;
    }

    try {
      for (var i = 0; i < names.length; i++) {
        if (state != null && state.done.containsKey(i)) continue;
        await job.waitIfPaused();
        final head = await nextCtl();
        if (head['t'] == 'cancel') {
          discardState = true;
          job.finish(JobState.cancelled, 'The sender cancelled.');
          return;
        }
        final offset = offsets[i] ?? 0;
        if (head['t'] != 'file' ||
            head['i'] != i ||
            ((head['offset'] as int?) ?? 0) != offset) {
          throw const FormatException('Unexpected message');
        }
        final viaLane = head['lane'] == true;
        if (viaLane && lane == null) {
          throw const FormatException('No lane');
        }
        lastDataPath = viaLane ? 'lane' : 'in-band';
        hasher?.dispose();
        hasher = null;
        final digestFile = fileDigest;
        // C1: Android 10+ writes into a hidden Downloads item.
        if (offset > 0 && state?.partialDirect != null) {
          direct = resumedDirect;
          resumedDirect = null;
        } else if (offset == 0 && _directOn) {
          try {
            direct = await directSaver!.create(names[i], batch);
          } catch (e) {
            recordException('direct_create', e);
            _directBroken = true;
            diagLog.add(
              'direct_save_off',
              'Receiving: saving straight into Downloads did not work; '
                  'using the copy method instead.',
            );
          }
        }
        DirectWriterSpec? laneWriter;
        if (direct != null && viaLane) {
          laneWriter = direct.laneWriter;
          if (laneWriter == null) {
            // Cannot write from the lane isolate: old path for this file.
            if (offset > 0) throw const FileSystemException('No lane writer');
            await _dropDirect(direct, direct.id);
            direct = null;
          }
        }
        final dt = direct;
        // With a lane, the lane isolate hashes (desktop) - not this one.
        final laneHash = viaLane && digestFile == null && dt == null;
        if (!viaLane) {
          hasher = digestFile != null || dt != null
              ? _NoHasher()
              : await fileHasher(sizes[i]);
        }
        var append = false;
        if (dt != null) {
          if (offset > 0) {
            if (await dt.length() != offset) {
              throw const FileSystemException('Partial changed');
            }
            append = true;
          } else if (state != null) {
            state.partialIndex = i;
            state.partialDirect = dt.id;
            await store!.save(state);
          }
          keepPartial = state != null;
        } else if (state != null) {
          temp = store!.partFile(state.key);
          if (offset > 0) {
            // Re-hash what is already on disk; the final check covers the
            // whole file from byte 0. (With [fileDigest] the whole file is
            // hashed at the end instead; with a lane, the lane does it.)
            if (!viaLane && digestFile == null) {
              var n = 0;
              await for (final c in temp.openRead(0, offset)) {
                await hasher!.add(c);
                n += c.length;
              }
              if (n != offset) {
                throw const FileSystemException('Partial changed');
              }
            } else if (await temp.length() != offset) {
              throw const FileSystemException('Partial changed');
            }
            append = true;
            if (!viaLane) out = await temp.open(mode: FileMode.append);
          } else {
            await store.dir.create(recursive: true);
            if (viaLane) {
              await temp.writeAsBytes(const <int>[], flush: true);
            } else {
              out = await temp.open(mode: FileMode.write);
            }
            state.partialIndex = i;
            await store.save(state);
          }
          keepPartial = true;
        } else {
          try {
            temp = await createTempPart(tempDir);
            if (!viaLane) out = await temp.open(mode: FileMode.writeOnly);
          } catch (e) {
            throw _WriteFailed(e);
          }
        }
        String? laneDigest;
        if (viaLane) {
          final ln = lane!;
          LaneResult? res;
          Object? laneErr;
          var lanePos = offset;
          final done = ln
              .receiveFile(
                path: temp?.path ?? '',
                direct: laneWriter,
                count: sizes[i] - offset,
                append: append,
                hash: laneHash,
                hashExisting: laneHash ? offset : 0,
                onBytes: (n) {
                  job.addBytes(n);
                  lanePos += n;
                  noteRead(i, lanePos);
                },
              )
              .then<void>((r) => res = r, onError: (Object e) => laneErr = e);
          // Meanwhile the sender may pause, cancel or already end the file.
          while (res == null && laneErr == null && early == null) {
            final ctl = ctlRead ??= _peerPauseAware(
              job,
              () => reader.next(
                job.pausedByPeer ? _peerWait(job) : const Duration(hours: 6),
              ),
            );
            ctl.ignore();
            final which = await Future.any<int>([
              done.then((_) => 0),
              ctl.then((_) => 1, onError: (_) => 1),
            ]);
            if (which == 0) break;
            ctlRead = null;
            final Frame fr;
            try {
              fr = await ctl;
            } catch (_) {
              // Main connection lost: let the lane save what it has.
              await done.timeout(const Duration(seconds: 5), onTimeout: () {});
              ln.close();
              rethrow;
            }
            final t = fr.isJson ? fr.messageType : '';
            if (t == 'pause' || t == 'resume') {
              job.setPeerPaused(t == 'pause');
              continue;
            }
            if (t == 'cancel') {
              ln.close();
              discardState = true;
              job.finish(JobState.cancelled, 'The sender cancelled.');
              return;
            }
            if (!fr.isJson) {
              ln.close();
              throw const FormatException('Data outside the lane');
            }
            early = fr.json; // e.g. file_end: the lane is still finishing
          }
          await done;
          if (laneErr != null) {
            final err = laneErr!;
            if (!job.isActive) return;
            if (err is LaneException && err.code == 'write_failed') {
              throw _WriteFailed(err);
            }
            // Did the sender cancel? (Its cancel closes the lane too.)
            if (early == null) {
              try {
                final m = await (ctlRead ??= reader.next()).timeout(
                  const Duration(seconds: 2),
                );
                ctlRead = null;
                if (m.isJson && m.messageType == 'cancel') {
                  discardState = true;
                  job.finish(JobState.cancelled, 'The sender cancelled.');
                  return;
                }
              } catch (_) {}
            }
            throw SocketException(
              'lane: ${err is LaneException ? err.code : err}',
            );
          }
          laneDigest = res!.sha256;
        } else {
          final f = out;
          var got = offset;
          // 0.10.1: collect ~1 MiB, then write it while the next arrives.
          final pend = <Uint8List>[];
          var pendLen = 0;
          Future<void>? writing;
          Future<void> kick() async {
            if (writing != null) {
              final w = writing!;
              writing = null;
              await w;
            }
            if (pendLen == 0) return;
            final Uint8List block;
            if (pend.length == 1) {
              block = pend.single;
            } else {
              final bb = BytesBuilder(copy: false);
              for (final x in pend) {
                bb.add(x);
              }
              block = bb.takeBytes();
            }
            pend.clear();
            pendLen = 0;
            final h = hasher!;
            final w = writing = () async {
              try {
                if (dt != null) {
                  await dt.write(block);
                } else {
                  await f!.writeFrom(block);
                }
              } catch (e) {
                throw _WriteFailed(e);
              }
              await h.add(block);
            }();
            w.ignore();
          }

          while (got < sizes[i]) {
            // Pausing here stops reading; TCP then makes the sender wait.
            if (job.paused) await kick();
            await job.waitIfPaused();
            if (!job.isActive) {
              await kick();
              return;
            }
            final fr = await _peerPauseAware(
              job,
              () => reader.next(
                job.pausedByPeer ? _peerWait(job) : const Duration(seconds: 60),
              ),
            );
            if (fr.type != frameData) {
              final t = fr.isJson ? fr.messageType : '';
              if (t == 'pause' || t == 'resume') {
                job.setPeerPaused(t == 'pause');
                continue;
              }
              if (t == 'cancel') {
                await kick().catchError((_) {});
                discardState = true;
                job.finish(JobState.cancelled, 'The sender cancelled.');
                return;
              }
              throw const FormatException('Expected file data');
            }
            if (got + fr.payload.length > sizes[i]) {
              throw const FormatException('More data than announced');
            }
            pend.add(fr.payload);
            pendLen += fr.payload.length;
            got += fr.payload.length;
            job.addBytes(fr.payload.length);
            noteRead(i, got);
            if (pendLen >= kInBandWriteBlock) await kick();
          }
          await kick();
          await kick(); // waits for the last write
        }
        final end = await nextCtl();
        await out?.close();
        out = null;
        final String actual;
        if (dt != null) {
          try {
            actual = await dt.sha256();
          } catch (e) {
            throw _WriteFailed(e);
          }
        } else if (digestFile != null) {
          try {
            actual = await digestFile(temp!);
          } catch (e) {
            throw _WriteFailed(e);
          }
        } else if (viaLane) {
          actual = laneDigest ?? '';
        } else {
          actual = await hasher!.close();
        }
        hasher = null;
        if (end['t'] != 'file_end' ||
            end['i'] != i ||
            end['sha256'] != actual) {
          if (dt != null) {
            direct = null;
            await _dropDirect(dt, dt.id);
          } else {
            await temp!.delete();
          }
          temp = null;
          keepPartial = false;
          discardState = true;
          s.add(jsonFrame({'t': 'file_bad', 'i': i}));
          job.finish(
            JobState.failed,
            'Integrity check failed. The damaged file was deleted. '
            'Retry sends it again from the start.',
          );
          return;
        }
        final String where;
        try {
          where = dt != null
              ? await dt.publish()
              : await finalizer(temp!, names[i], batch);
        } catch (e) {
          throw _WriteFailed(e);
        }
        direct = null;
        temp = null;
        keepPartial = false;
        if (state != null) {
          state.done[i] = where;
          state.partialIndex = null;
          state.partialDirect = null;
          state.topFolders
            ..clear()
            ..addAll(batch.topFolders);
          await store!.save(state);
        }
        job.savedTo.add(where);
        job.filesDone++;
        s.add(jsonFrame({'t': 'file_ok', 'i': i}));
      }
      final done = await nextCtl();
      if (done['t'] == 'done') s.add(jsonFrame({'t': 'done_ok'}));
      discardState = true;
      job.finish(JobState.completed, 'All files received and verified.');
    } on _WriteFailed catch (w) {
      if (direct != null) {
        // C1: a storage problem with direct writing: delete the hidden item
        // and use the copy method from now on.
        _directBroken = true;
        final d = direct;
        direct = null;
        await _dropDirect(d, d.id);
        if (state != null) {
          state.partialIndex = null;
          state.partialDirect = null;
          try {
            await store!.save(state);
          } catch (e) {
            recordException('resume_save', e);
          }
        }
      }
      // Tell the sender it is a storage problem HERE, not the network.
      try {
        s.add(jsonFrame({'t': 'error', 'reason': 'write_failed'}));
        await s.flush();
      } catch (_) {}
      recordProblem(
        'receive_write_${classifyError(w.cause)}',
        'Receiving: could not save the file on this device '
            '(${explainErrorClass(classifyError(w.cause))}).',
      );
      job.finish(
        JobState.failed,
        'Could not save the file on this device (storage problem). '
        'Nothing unverified was kept. Check free space, then ask the sender to retry.',
      );
    } catch (e) {
      recordProblem(
        'receive_${classifyError(e)}',
        'Receiving: the connection ended during the transfer '
            '(${explainErrorClass(classifyError(e))}).',
      );
      job.finish(
        JobState.failed,
        e is PeerPauseTooLong
            ? '$_peerPauseText Nothing unverified was saved.'
            : state != null && !discardState
            ? 'The connection was lost. Nothing unverified was saved. '
                  'When the sender taps Retry, it continues where it stopped.'
            : 'The transfer stopped. Nothing unverified was kept.',
      );
    } finally {
      hasher?.dispose();
      ctlRead?.ignore();
      lane?.close();
      try {
        await out?.close();
      } catch (_) {}
      await _closeDirect(resumedDirect);
      final d = direct;
      if (d != null) {
        if (state != null && !(discardState || job.cancelRequested)) {
          // Lost connection: keep the hidden item for Retry.
          await _closeDirect(d);
        } else {
          await _dropDirect(d, d.id);
          if (state != null) state.partialDirect = null;
        }
      }
      if (state != null) {
        if (discardState || job.cancelRequested) {
          await store!.discard(state.key);
        }
      } else if (!keepPartial && temp != null && await temp.exists()) {
        await temp.delete();
      }
      _recordEnd(job);
      notifyListeners();
    }
  }

  /// C1: closes a hidden Downloads item but keeps it (resume).
  Future<void> _closeDirect(DirectSaveTarget? d) async {
    if (d == null) return;
    try {
      await d.close();
    } catch (e) {
      recordException('direct_close', e);
    }
  }

  /// C1: deletes a hidden Downloads item ([d] open, or by [id]).
  Future<void> _dropDirect(DirectSaveTarget? d, String id) async {
    try {
      if (d != null) {
        await d.discard();
      } else {
        await directSaver?.delete(id);
      }
    } catch (e) {
      recordException('direct_delete', e);
    }
  }

  // ------------------------------------------------------------------ client

  @override
  Future<PairingSession> beginPairing(
    String host,
    int port, {
    String? expectFingerprint,
  }) async {
    try {
      return await _beginPairing(
        host,
        port,
        expectFingerprint: expectFingerprint,
      );
    } catch (e) {
      recordException('pair_connect', e);
      rethrow;
    }
  }

  /// One-tap pairing: connect, then the other device shows one
  /// "Accept NAME?" question. Both remember each other (trusted on first
  /// use; "Verified" only with a matching QR code).
  @override
  Future<TrustedDevice> quickPair(
    String host,
    int port, {
    String? expectFingerprint,
  }) async {
    final session = await beginPairing(
      host,
      port,
      expectFingerprint: expectFingerprint,
    );
    return session.confirm();
  }

  /// One tap on a nearby device to send [files]. Already paired: sends.
  /// Not paired: the other device gets ONE question ("NAME wants to send
  /// you N files - Accept?"); yes pairs both devices and starts the send
  /// without a second question. Throws [PairingException] if declined.
  @override
  Future<TransferJob> sendToNearby(
    NearbyDevice n,
    List<SendSource> files, {
    Future<bool> Function(String code)? confirmCode,
  }) async {
    final t = n.trusted;
    if (t != null && t.isTrusted && !n.fingerprintMismatch) {
      return send(t, files, host: n.host, port: n.port);
    }
    final session = await beginPairing(n.host, n.port);
    final dev = await session._confirmSend(files, confirmCode);
    return send(dev, files, host: n.host, port: n.port);
  }

  Future<PairingSession> _beginPairing(
    String host,
    int port, {
    String? expectFingerprint,
  }) async {
    final s = await SecureSocket.connect(
      host,
      port,
      context: _ownContext(withCert: false),
      onBadCertificate: (_) => true, // Not trusted yet: user compares codes.
      timeout: const Duration(seconds: 10),
    );
    s.add(jsonFrame({'t': 'pair_hello', 'v': kProtocolVersion}));
    final serverCert = requirePeerCertificate(s);
    final serverFp = fingerprintOfDer(serverCert.der);
    if (serverFp == identity.fingerprint) {
      s.destroy();
      throw const PairingException('That address is this device.');
    }
    if (expectFingerprint != null && serverFp != expectFingerprint) {
      s.destroy();
      throw const PairingException(
        'The device at that address is not the one in the QR code. '
        'Pairing stopped for your safety.',
      );
    }
    return PairingSession._(
      engine: this,
      socket: s,
      host: host,
      port: port,
      serverFp: serverFp,
      serverCertPem: derToPem(serverCert.der),
      code: verificationCode(identity.fingerprint, serverFp),
      verifiedByQr: expectFingerprint != null,
    );
  }

  Future<TrustedDevice> _clientConfirmPairing(
    PairingSession p, {
    List<SendSource>? offer,
    bool codeCompared = false,
    Future<bool> Function(String code)? confirmCode,
  }) async {
    final s = p._socket;
    final reader = FrameReader(s);
    // A send to a device that is not paired (no QR match), and a plain
    // first pairing whose caller asked for the code check, wait until this
    // user said the other screen shows the same code. pair_req goes out at
    // once so the other screen can show the code, but WITHOUT file names
    // (count and size only) until the code was compared.
    final wantsCode = !p.verifiedByQr && !codeCompared;
    final askCode =
        wantsCode &&
        (confirmCode != null || (offer != null && offer.isNotEmpty));
    if (askCode && confirmCode == null) {
      s.destroy();
      await reader.cancel();
      throw const PairingException(
        'Compare the code with the other device first. Nothing was sent.',
      );
    }
    final showNames = p.verifiedByQr || codeCompared;
    try {
      s.add(
        jsonFrame({
          't': 'pair_req',
          'v': kProtocolVersion,
          'device_id': identity.deviceId,
          'name': deviceName(),
          'platform': platformName,
          'cert': identity.certPem,
          'port': _server?.port,
          if (p.verifiedByQr) 'qr': true,
          if (offer != null && offer.isNotEmpty)
            'offer': {
              'count': offer.length,
              'bytes': offer.fold<int>(0, (a, f) => a + f.size),
              'tid': transferIdFor(p.serverFp, offer),
              if (showNames)
                'names': [for (final f in offer.take(3)) f.relativePath],
            },
        }),
      );
      await s.flush();
      final answer = reader.nextJson(
        kApprovalTimeout + const Duration(seconds: 10),
      );
      if (askCode) {
        answer.ignore();
        // The other device may answer first; this user still decides.
        final same = await Future.any<bool>([
          confirmCode!(p.code),
          // A "no" ends it at once; a "yes" still waits for this user.
          answer.then<bool>(
            (r) => r['t'] == 'pair_ok' ? Completer<bool>().future : true,
          ),
        ]);
        if (!same) {
          throw const PairingCancelled();
        }
        codeCompared = true;
      }
      final r = await answer;
      if (r['t'] != 'pair_ok') {
        throw PairingException(switch (r['reason']) {
          'declined' => 'The other device declined.',
          'busy' => 'The other device is already answering another pairing request. Try again in a moment.',
          'cooldown' => 'The other device said no a moment ago. Wait a minute, then try again.',
          _ => 'Pairing was refused.',
        });
      }
      final dev = await trust.addTrusted(
        deviceId: r['device_id'] as String,
        name: _cleanName(r['name']),
        platform: _cleanName(r['platform']),
        certPem: p.serverCertPem,
        host: p.host,
        port: (r['port'] as int?) ?? p.port,
        // One tap = trusted on first use. "Verified" only after the code
        // was compared or the QR code matched the key.
        verified:
            p.verifiedByQr ||
            codeCompared ||
            (trust.byFingerprint(p.serverFp)?.isVerified ?? false),
      );
      _refreshNearbyTrust();
      notifyListeners();
      return dev;
    } on TimeoutException {
      throw const PairingException('No answer from the other device.');
    } on SocketException {
      throw const PairingException('The connection was lost.');
    } finally {
      s.destroy();
      await reader.cancel();
    }
  }

  /// Opens an authenticated session: our certificate is checked by the other
  /// side, and theirs must match the saved fingerprint exactly.
  Future<SecureSocket> _connectTrusted(
    TrustedDevice dev,
    String host,
    int port,
  ) async {
    var mismatch = false;
    // Only an address where this device was last AUTHENTICATED counts as
    // evidence of a real identity change. A wrong key anywhere else may be
    // a spoofed announcement: refuse it, but don't block the real device.
    final atKnownAddress = host == dev.lastHost && port == dev.lastPort;
    try {
      final sock = await SecureSocket.connect(
        host,
        port,
        context: _ownContext(),
        onBadCertificate: (c) {
          final ok = fingerprintOfDer(c.der) == dev.fingerprint;
          if (!ok) mismatch = true;
          return ok;
        },
        timeout: const Duration(seconds: 10),
      );
      try {
        sock.setOption(SocketOption.tcpNoDelay, true);
      } catch (_) {}
      unawaited(sock.done.then((_) {}, onError: (_) {}));
      return sock;
    } catch (e) {
      if (mismatch && !atKnownAddress) {
        throw const PairingException(
          'A device at that address claims to be this device but has a different key. '
          'Not connected. Your saved device was not changed.',
        );
      }
      if (mismatch) {
        await trust.markIdentityChanged(dev.id);
        _refreshNearbyTrust();
        notifyListeners();
        throw const PairingException(
          'This device\'s identity changed. It is blocked until you pair again.',
        );
      }
      rethrow;
    }
  }

  @override
  Future<TransferJob> send(
    TrustedDevice dev,
    List<SendSource> files, {
    String? host,
    int? port,
  }) async {
    final job = TransferJob(
      id: randomHex(8),
      direction: JobDirection.sending,
      peerName: dev.name,
      fileCount: files.length,
      totalBytes: files.fold<int>(0, (a, f) => a + f.size),
      peerDeviceId: dev.deviceId,
      peerPlatform: dev.platform,
      trustedId: dev.id,
      sources: List.unmodifiable(files),
      fileNames: [for (final f in files) f.relativePath],
    )..peerPauseLimit = peerPauseLimit;
    job.queued = _jobs.any(
      (j) => j.direction == JobDirection.sending && j.isActive,
    );
    job.onCancel = () {}; // replaced once connected
    _jobs.insert(0, job);
    notifyListeners();
    // One send at a time: later sends wait in this queue.
    _sendChain = _sendChain.then(
      (_) => _runSend(
        job,
        dev,
        files,
        host ?? dev.lastHost,
        port ?? dev.lastPort,
      ).catchError((_) {}),
    );
    return job;
  }

  Future<void> _runSend(
    TransferJob job,
    TrustedDevice dev,
    List<SendSource> files,
    String? host,
    int? port,
  ) async {
    if (!job.isActive) {
      _recordEnd(job); // cancelled while queued
      return;
    }
    job.queued = false;
    job.notifyListeners();
    if (!dev.isTrusted) {
      job.finish(JobState.failed, 'This device is blocked. Pair again first.');
      _recordEnd(job);
      return;
    }
    // 0.9.1: try every address we know (given, live announcement, last
    // authenticated one) instead of failing on the first stale one.
    final tries = _addressesFor(dev, host, port);
    if (tries.isEmpty) {
      job.finish(
        JobState.failed,
        'Address unknown. Open Isekai Drop on the other device, on the same Wi-Fi, and try again.',
      );
      _recordEnd(job);
      return;
    }
    SecureSocket? s;
    FrameReader? reader;
    LaneClient? lane;
    var stage = _SendStage.connect;
    _DirectUse? direct;
    try {
      Object? connectError;
      String? usedHost;
      var usedPort = kDefaultPort;
      // 0.10.0: big transfer to a phone: try a Fast direct link first.
      final directSkip = _directSkip(dev, job);
      if (directSkip == null) {
        direct = await _tryDirect(job, dev, tries);
        if (direct != null) s = direct.sock;
      } else if (directSkip.startsWith('auto_')) {
        job.setRoute(null, note: explainDirectError(directSkip));
        diagLog.add('direct_skip_$directSkip', explainDirectError(directSkip));
      } else if (directSkip != 'small' &&
          directSkip != 'already' &&
          directSkip != 'not_android') {
        diagLog.add(
          'direct_skip_$directSkip',
          'Fast direct not tried: ${explainDirectError(directSkip)}',
        );
      }
      for (final (h, pt) in s != null ? const <(String, int)>[] : tries) {
        try {
          s = await _connectTrusted(dev, h, pt);
          usedHost = h;
          usedPort = pt;
          break;
        } on PairingException {
          rethrow;
        } catch (e) {
          connectError = e;
          final c = classifyError(e);
          diagLog.add(
            c.startsWith('connect_') ? 'send_$c' : 'send_connect_$c',
            'Sending: connecting failed: ${explainErrorClass(c)}',
          );
          if (job.cancelRequested) break;
        }
      }
      if (s == null) throw connectError ?? const SocketException('no address');
      final sock = s;
      stage = _SendStage.answer;
      if (direct != null) {
        _setJobRoute(
          job,
          LinkRoute.forKind(direct.link.kind),
          join: direct.join,
        );
      } else {
        final route = _routeOf(sock, remoteHost: usedHost);
        _setJobRoute(job, route, join: _joinedInfo);
        // Authenticated by TLS (key matched): now it is safe to remember.
        // (A Fast direct address is not remembered: it is gone later.)
        if (route == LinkRoute.router) {
          _keep(trust.rememberAddress(dev.id, usedHost!, usedPort));
        }
      }
      reader = FrameReader(sock);
      job.onCancel = () {
        try {
          sock.add(jsonFrame({'t': 'cancel'}));
        } catch (_) {}
        sock.destroy();
        lane?.close();
      };
      job.onPauseChanged = (p) {
        try {
          sock.add(jsonFrame({'t': p ? 'pause' : 'resume'}));
        } catch (_) {}
      };
      sock.add(
        jsonFrame({
          't': 'offer',
          'v': kProtocolVersion,
          if (job.route != null && job.route != LinkRoute.router)
            'via': job.route!.name,
          'tid': transferIdFor(dev.fingerprint, files),
          if (useLanes) 'lanes': 1,
          if (useLanes && laneStreams > 1) 'lane_streams': laneStreams,
          'flow': 1,
          'files': [
            for (final f in files)
              {'name': f.name, 'path': f.relativePath, 'size': f.size},
          ],
        }),
      );
      await _flushOrClosed(sock);
      final answer = await reader.nextJson(
        kApprovalTimeout + const Duration(seconds: 10),
      );
      if (answer['t'] == 'error') {
        job.refusedByPeer = true;
        job.finish(JobState.failed, _peerErrorText(answer));
        return;
      }
      if (answer['t'] != 'accept') {
        job.refusedByPeer = true;
        job.finish(JobState.failed, switch (answer['reason']) {
          'not_accepting' => 'The other device is not accepting files right now (turned off in its Settings).',
          'bad_offer' =>
            'The other device refused the file list: too many files, or a '
                'file is too big (at most 8 TiB per file, 16 TiB in total).',
          'no_space' =>
            'The other device does not have enough free space'
                '${answer['need'] is int && answer['free'] is int ? ' (${_mb(answer['need'] as int)} MB needed, ${_mb(answer['free'] as int)} MB free)' : ''}.',
          _ => 'The other device declined.',
        });
        return;
      }
      final skip = <int>{
        for (final x in (answer['skip'] as List? ?? const []))
          if (x is int && x >= 0 && x < files.length) x,
      };
      final offsets = <int, int>{};
      final rawOffsets = answer['offsets'];
      if (rawOffsets is Map) {
        for (final e in rawOffsets.entries) {
          final i = int.tryParse('${e.key}');
          final v = e.value;
          if (i != null &&
              i >= 0 &&
              i < files.length &&
              v is int &&
              v > 0 &&
              v <= files[i].size) {
            offsets[i] = v;
          }
        }
      }
      // 0.10.1: the receiver offered a data lane: connect to it (same
      // pinned keys). Any problem = send in the main connection as before.
      final la = answer['lane'];
      if (useLanes && la is Map && la['port'] is int && la['token'] is String) {
        try {
          if (debugFailLaneConnect) throw const LaneException('debug');
          lane = await LaneClient.connect(
            host: sock.remoteAddress.address,
            port: la['port'] as int,
            token: la['token'] as String,
            streams: switch (la['streams']) {
              final int n when n >= 1 && n <= kLaneMaxStreams => n,
              _ => 1,
            },
            keys: LaneKeys(
              certPem: identity.certPem,
              keyPem: identity.keyPem,
              peerCertPem: dev.certPem,
              peerFingerprint: dev.fingerprint,
            ),
          );
        } catch (e) {
          lane = null;
          diagLog.add(
            'lane_connect_failed',
            'Sending: background data connection not available; using the main connection.',
          );
        }
      }
      lastDataPath = lane != null ? 'lane' : 'in-band';
      final useFlow = answer['flow'] == 1;
      debugMaxSendAhead = 0;
      stage = _SendStage.transfer;
      job.start();
      var resumed = 0;
      for (final i in skip) {
        resumed += files[i].size;
      }
      for (final v in offsets.values) {
        resumed += v;
      }
      if (resumed > 0) job.addResumed(resumed);
      job.filesDone += skip.length;
      var sentThisAttempt = 0;
      FileHasher? sendHasher;
      final laneBatch = <Uint8List>[];
      var laneBatchLen = 0;
      Future<void> flushLane() async {
        final ln = lane;
        if (ln == null || laneBatchLen == 0) return;
        final parts = List<Uint8List>.of(laneBatch);
        laneBatch.clear();
        laneBatchLen = 0;
        await ln.addAll(parts);
      }

      /// Audit #68: do not hand the network more than [kFlowWindowBytes]
      /// past what the receiver has already read.
      Future<int> waitRoom(int wired, int acked, int offset) async {
        var got = acked;
        void note() {
          final ahead = wired - got;
          if (ahead > debugMaxSendAhead) debugMaxSendAhead = ahead;
        }

        if (!useFlow || wired - got <= kFlowWindowBytes) {
          if (useFlow) note();
          return got;
        }
        while (wired - got > kFlowWindowBytes) {
          final m = await _peerPauseAware(
            job,
            () => reader!.nextJson(
              job.pausedByPeer ? _peerWait(job) : const Duration(minutes: 2),
            ),
          );
          switch (m['t']) {
            case 'pause':
              job.setPeerPaused(true);
            case 'resume':
              job.setPeerPaused(false);
            case 'cancel':
              job.finish(JobState.cancelled, 'The other device cancelled.');
              throw const SocketException('cancelled');
            case 'credit':
              final n = m['n'];
              if (n is int) {
                final session = n - offset;
                if (session > got) got = session;
              }
            default:
              throw const FormatException('Unexpected message during send');
          }
        }
        note();
        return got;
      }

      try {
        for (var i = 0; i < files.length; i++) {
          if (skip.contains(i)) continue;
          final f = files[i];
          final offset = offsets[i] ?? 0;
          await job.waitIfPaused();
          if (job.cancelRequested) return;
          sock.add(
            jsonFrame({
              't': 'file',
              'i': i,
              'name': f.name,
              'size': f.size,
              if (offset > 0) 'offset': offset,
              if (lane != null) 'lane': true,
            }),
          );
          // 0.9.2: a source that hashes natively while reading (Android)
          // needs no Dart hashing here.
          final hasher = sendHasher = f.hashesItself
              ? _NoHasher()
              : await fileHasher(f.size);
          var sent = 0;
          var wired = 0;
          var acked = 0;
          var sinceFlush = 0;
          await for (final chunk in f.open().handleError(
            (Object e) => throw e is SourceReadException
                ? e
                : SourceReadException(classifyError(e)),
          )) {
            if (job.paused) {
              await flushLane();
              await _flushOrClosed(sock);
              await job.waitIfPaused();
            }
            if (job.cancelRequested) return;
            if (sent + chunk.length > f.size) {
              throw const FileSystemException('File changed while sending');
            }
            // The whole file is always hashed from byte 0; bytes the receiver
            // already has are hashed but not sent again.
            await hasher.add(chunk);
            List<int> part = chunk;
            if (sent < offset) {
              final skipN = offset - sent;
              sent += chunk.length;
              if (chunk.length <= skipN) continue;
              part = chunk.sublist(skipN);
            } else {
              sent += chunk.length;
            }
            final wire = debugTamper != null ? debugTamper!(part) : part;
            final view = wire is Uint8List ? wire : Uint8List.fromList(wire);
            if (view.length != part.length) {
              throw const FileSystemException('File changed while sending');
            }
            // Audit #68: hand the network at most one credit-sized slice
            // at a time, and only while the receiver is still close behind.
            // A slice is never bigger than the window, so this wait can
            // always finish (a huge first chunk cannot deadlock).
            var off = 0;
            while (off < view.length) {
              final left = view.length - off;
              final n = !useFlow || left <= kFlowCreditBytes
                  ? left
                  : kFlowCreditBytes;
              acked = await waitRoom(wired + n, acked, offset);
              final slice = Uint8List.sublistView(view, off, off + n);
              final ln = lane;
              if (ln != null) {
                laneBatch.add(slice);
                laneBatchLen += slice.length;
                if (laneBatchLen >= kLaneBatchBytes) await flushLane();
              } else if (slice.length <= kDataFrameBytes) {
                sock.add(frameHeader(frameData, slice.length));
                sock.add(slice);
              } else {
                for (var o = 0; o < slice.length; o += kDataFrameBytes) {
                  final e = o + kDataFrameBytes < slice.length
                      ? o + kDataFrameBytes
                      : slice.length;
                  sock.add(frameHeader(frameData, e - o));
                  sock.add(Uint8List.sublistView(slice, o, e));
                }
              }
              wired += n;
              off += n;
              sinceFlush += n;
              sentThisAttempt += n;
              job.addBytes(n);
              final drop = debugDropAfterBytes;
              if (drop != null && sentThisAttempt >= drop) {
                if (ln != null) {
                  await flushLane();
                  await ln.drain();
                  ln.close();
                }
                await _flushOrClosed(sock);
                sock.destroy();
                throw const SocketException('debug drop');
              }
              if (ln == null && sinceFlush >= kFlushEveryBytes) {
                sinceFlush = 0;
                await _flushOrClosed(sock);
              }
            }
          }
          if (lane != null) {
            await flushLane();
            await lane.drain();
          }
          final String digest;
          try {
            if (sent != f.size) {
              throw const FileSystemException('File size changed');
            }
            if (f.hashesItself) {
              final d = await f.readDigest();
              if (d.bytes != f.size) {
                throw const FileSystemException('File size changed');
              }
              digest = d.sha256;
            } else {
              digest = await hasher.close();
            }
          } finally {
            await f.close();
          }
          sock.add(jsonFrame({'t': 'file_end', 'i': i, 'sha256': digest}));
          await _flushOrClosed(sock);
          final r = await _nextControl(reader, job);
          if (r['t'] != 'file_ok') {
            job.finish(
              JobState.failed,
              r['t'] == 'file_bad'
                  ? 'The other device rejected the file: integrity check failed. Tap Retry.'
                  : _peerErrorText(r),
            );
            return;
          }
          job.filesDone++;
        }
      } finally {
        sendHasher?.dispose();
      }
      sock.add(jsonFrame({'t': 'done'}));
      await _flushOrClosed(sock);
      await _nextControl(reader, job);
      job.finish(JobState.completed, 'Sent and verified by the other device.');
    } on PairingException catch (e) {
      job.needsRepair = trust.byId(job.trustedId ?? '')?.isBlocked ?? false;
      job.finish(JobState.failed, e.message);
    } on PeerPauseTooLong {
      diagLog.add('send_peer_pause_too_long', _peerPauseText);
      job.finish(JobState.failed, '$_peerPauseText Tap Retry to continue.');
    } catch (e) {
      final readFailed = e is SourceReadException || e is FileSystemException;
      final cls = e is SourceReadException ? e.reason : classifyError(e);
      if (!readFailed && !job.cancelRequested) {
        job.needsRepair = keyRefusalLikely(stage.name, cls);
      }
      final where = readFailed ? 'read_file' : stage.name;
      if (!job.cancelRequested) {
        // Class only (no address or names); the job message becomes Last error.
        diagLog.add(
          cls.startsWith('${where}_') ? 'send_$cls' : 'send_${where}_$cls',
          'Sending ($where): ${readFailed ? 'could not read the file on this device' : explainErrorClass(cls)}',
        );
      }
      job.finish(
        JobState.failed,
        job.cancelRequested
            ? 'Cancelled'
            : readFailed
            ? (e is FileSystemException && e.message.contains('changed')
                  ? 'The file changed while it was being sent. Tap Retry.'
                  : 'Could not read the file on this device ($cls). '
                        'Pick the file again and send it again.')
            : _sendFailureText(stage, cls, job),
      );
    } finally {
      for (final f in files) {
        try {
          await f.close();
        } catch (_) {}
      }
      s?.destroy();
      lane?.close();
      await reader?.cancel();
      await direct?.close(directLinks);
      _recordEnd(job);
      notifyListeners();
    }
  }

  /// Null = try Fast direct for this send, else the reason code not to.
  String? _directSkip(TrustedDevice dev, TransferJob job) {
    if (directHost?.active == true || _joinedLink != null) return 'already';
    final base = directSkipReason(
      enabled: fastDirect(),
      canJoin: directLinks?.canJoin ?? false,
      peerPlatform: dev.platform,
      totalBytes: job.totalBytes,
      minBytes: directMinBytes,
    );
    if (base != null) return base;
    final stats = routeStats;
    if (routeMode?.call() != 'auto' || stats == null) return null;
    return stats.autoSkip(dev.deviceId);
  }

  void _directFallback(TransferJob job, String stage, String code) {
    final text = explainDirectError(code);
    lastDirectProblem = text;
    diagLog.add('direct_${stage}_$code', 'Fast direct ($stage): $text');
    job.setRoute(
      LinkRoute.router,
      note: 'Fast direct not available: $text Used the normal network.',
    );
  }

  /// Asks the receiver (over the normal network) to make a link, joins it
  /// and connects over it with the same pinned key. Null = use the router;
  /// the reason is on the job and in Diagnostics.
  Future<_DirectUse?> _tryDirect(
    TransferJob job,
    TrustedDevice dev,
    List<(String, int)> tries,
  ) async {
    final plat = directLinks!;
    job.setRoute(null, note: 'Setting up Fast direct...');
    final perm = await plat.permissionState();
    if (perm != 'granted') {
      _directFallback(job, 'join', perm == 'denied' ? 'no_permission' : perm);
      return null;
    }
    SecureSocket? ctl;
    for (final (h, pt) in tries) {
      try {
        ctl = await _connectTrusted(dev, h, pt);
        break;
      } on PairingException {
        rethrow;
      } catch (_) {
        if (job.cancelRequested) return null;
      }
    }
    if (ctl == null) {
      job.setRoute(null);
      return null; // the normal connect below reports the problem
    }
    final control = ctl;
    final ctlReader = FrameReader(control);
    var joined = false;
    job.onCancel = control.destroy;
    Future<void> giveUp() async {
      try {
        control.add(jsonFrame({'t': 'direct_end'}));
        await control.flush().timeout(const Duration(seconds: 2));
      } catch (_) {}
      control.destroy();
      await ctlReader.cancel();
      if (joined) {
        try {
          await plat.leave();
        } catch (_) {}
      }
    }

    try {
      control.add(
        jsonFrame({
          't': 'direct_req',
          'v': 1,
          'kinds': [DirectKind.wifiDirect.wire, DirectKind.hotspot.wire],
          'bytes': job.totalBytes,
        }),
      );
      await _flushOrClosed(control);
      final r = await ctlReader.nextJson(const Duration(seconds: 45));
      if (r['t'] != 'direct_ok') {
        final reason = '${r['reason'] ?? ''}';
        await giveUp();
        if (r['t'] == 'error') {
          _directFallback(job, 'peer', 'peer_old');
        } else if (reason == 'not_accepting') {
          job.setRoute(null); // the offer below explains it
        } else {
          _directFallback(job, 'peer', switch (reason) {
            'no_permission' || 'location_off' => 'peer_no_permission',
            'off' => 'peer_off',
            'unsupported' => 'not_android',
            _ => 'peer_busy',
          });
        }
        return null;
      }
      final link = DirectLinkInfo.tryFromJson(r['link']);
      final p = r['port'];
      if (link == null || p is! int || p < 1 || p > 65535) {
        await giveUp();
        _directFallback(job, 'peer', 'peer_busy');
        return null;
      }
      if (job.cancelRequested) {
        await giveUp();
        return null;
      }
      job.setRoute(null, note: 'Joining Fast direct (${link.kind.label})...');
      joined = true; // leave() is safe even if join fails half way
      final join = await plat.join(link, timeout: const Duration(seconds: 30));
      final SecureSocket sock;
      try {
        sock = await _connectTrusted(dev, link.hostIp, p);
      } on PairingException {
        await giveUp();
        rethrow;
      } catch (e) {
        await giveUp();
        _directFallback(job, 'connect', 'connect_failed');
        return null;
      }
      diagLog.add(
        'direct_join_ok',
        'Fast direct (sending): joined ${link.kind.label}, '
            '${bandLabelFor(join.frequencyMhz ?? link.frequencyMhz)}'
            '${join.linkMbps != null ? ', link ${join.linkMbps} Mbps' : ''}.',
      );
      lastDirectProblem = null;
      return _DirectUse(control, ctlReader, sock, link, join);
    } on PairingException {
      rethrow;
    } on DirectLinkException catch (e) {
      await giveUp();
      _directFallback(job, 'join', e.code);
      return null;
    } catch (e) {
      await giveUp();
      if (job.cancelRequested) return null;
      _directFallback(job, 'peer', 'peer_busy');
      return null;
    }
  }

  // Fast direct from the UI (no router: QR code flow).

  @override
  bool get canHostDirect => directHost != null;
  @override
  bool get canJoinDirect => directLinks?.canJoin ?? false;
  @override
  DirectLinkInfo? get hostedDirectLink => directHost?.current;
  @override
  DirectLinkInfo? get joinedDirectLink => _joinedLink;

  @override
  Future<String> directPermissionState() async =>
      await directLinks?.permissionState() ?? 'unsupported';

  @override
  Future<String> requestDirectPermission() async =>
      await directLinks?.requestPermission() ?? 'unsupported';

  /// Turns the link on and keeps it on until [closeDirectLink] (the
  /// "Fast direct" screen is open), then it idles out.
  @override
  Future<DirectLinkInfo> openDirectLink() async {
    final mgr = directHost;
    if (mgr == null) throw const DirectLinkException('unsupported');
    final info = await mgr.acquire();
    mgr.setPinned(true);
    mgr.release(); // pinned keeps it; idle starts when unpinned
    diagLog.add(
      'direct_host_ok',
      'Fast direct: ${info.kind.label} link on, ${info.bandLabel}.',
    );
    notifyListeners();
    return info;
  }

  @override
  Future<void> closeDirectLink({bool now = false}) async {
    final mgr = directHost;
    if (mgr == null) return;
    if (now) {
      await mgr.stop();
    } else {
      mgr.setPinned(false);
    }
    notifyListeners();
  }

  /// Joins a link from a scanned Fast direct QR code.
  @override
  Future<DirectJoin> joinDirectLink(
    DirectLinkInfo link, {
    String? peerFingerprint,
    int? peerPort,
  }) async {
    final plat = directLinks;
    if (plat == null || !plat.canJoin) {
      throw const DirectLinkException('unsupported');
    }
    try {
      final j = await plat.join(link, timeout: const Duration(seconds: 40));
      _joinedLink = link;
      _joinedInfo = j;
      if (peerFingerprint != null) {
        noteDirectPeer(link.hostIp, peerPort ?? kDefaultPort, peerFingerprint);
      }
      diagLog.add(
        'direct_join_ok',
        'Fast direct: joined ${link.kind.label}, '
            '${bandLabelFor(j.frequencyMhz ?? link.frequencyMhz)}.',
      );
      notifyListeners();
      return j;
    } on DirectLinkException catch (e) {
      diagLog.add('direct_join_${e.code}', 'Fast direct: ${e.message}');
      try {
        await plat.leave();
      } catch (_) {}
      rethrow;
    }
  }

  /// Where a device is on a direct link this device joined (from its
  /// Fast direct QR code). Used first when sending to that device, and
  /// forgotten when the link is left. Never saved.
  ({String host, int port, String fingerprint})? _directPeer;

  @override
  void noteDirectPeer(String host, int port, String fingerprint) {
    _directPeer = (
      host: host,
      port: port,
      fingerprint: fingerprint.toLowerCase(),
    );
  }

  @override
  void forgetDirectPeer() => _directPeer = null;

  @override
  Future<void> leaveDirectLink() async {
    _directPeer = null;
    if (_joinedLink == null) return;
    _joinedLink = null;
    _joinedInfo = null;
    try {
      await directLinks?.leave();
    } catch (_) {}
    notifyListeners();
  }

  List<(String, int)> _addressesFor(
    TrustedDevice dev,
    String? host,
    int? port,
  ) {
    final out = <(String, int)>[];
    void add(String? h, int? pt) {
      if (h == null || h.isEmpty) return;
      final e = (h, pt ?? kDefaultPort);
      if (!out.contains(e)) out.add(e);
    }

    // A link joined from this device's Fast direct code comes first: it
    // was chosen just now, and the saved (router) address may be gone.
    final dp = _directPeer;
    if (dp != null && dp.fingerprint == dev.fingerprint.toLowerCase()) {
      add(dp.host, dp.port);
    }
    add(host, port);
    for (final n in _nearby.values) {
      if (n.deviceId == dev.deviceId && !n.fingerprintMismatch) {
        add(n.host, n.port);
      }
    }
    add(dev.lastHost, dev.lastPort);
    return out;
  }

  String _peerErrorText(Map<String, dynamic> m) => switch (m['reason']) {
    'write_failed' =>
      'The other device could not save the file (its storage is full or failed). '
          'Nothing unverified was kept there.',
    'not_trusted' =>
      'The other device does not trust this device any more. Pair again.',
    _ => 'The other device stopped the transfer.',
  };

  String _sendFailureText(_SendStage stage, String cls, TransferJob job) {
    switch (stage) {
      case _SendStage.connect:
        return switch (cls) {
          'connect_refused' =>
            'Could not connect: Isekai Drop is not open on the other device '
                '(or it uses another port). Open it there and try again.',
          'connect_timeout' || 'timeout' =>
            'Could not connect: no answer. Check both devices are on the same '
                'Wi-Fi (not guest Wi-Fi). A Windows PC must allow Isekai Drop in its firewall.',
          'network_unreachable' =>
            'Could not connect: this device has no route to the other one '
                '(different network, or traffic goes over mobile data).',
          'tls_handshake_failed' || 'tls_error' =>
            'The other device refused the secure connection. It may not trust '
                'this device any more (removed or reinstalled). Pair again.',
          _ =>
            'Could not connect to the other device (${explainErrorClass(cls)})',
        };
      case _SendStage.answer:
        return switch (cls) {
          'timeout' =>
            'The other device did not answer in time (nobody accepted).',
          _ =>
            'The other device closed the connection right after the secure '
                'setup, without answering. Most often it did not accept this '
                'device\'s key: one device was reinstalled or reset, the other '
                'removed this one, a device still runs Isekai Drop 0.11.1 '
                'or older (update all devices to 0.11.2), or a device\'s '
                'date/clock is more than 2 days wrong. Tap "Forget and pair '
                'again" and accept on the other device. Its Diagnostics show '
                '"refused by secure setup" if it refused the key.',
        };
      case _SendStage.transfer:
        return 'The connection was lost during the transfer '
            '(${_mb(job.bytesDone)} of ${_mb(job.totalBytes)} MB). '
            'Tap Retry to continue.';
    }
  }

  // -------------------------------------------------------- device management

  @override
  Future<void> renameTrustedDevice(String id, String newName) async {
    await trust.rename(id, _cleanName(newName));
    _refreshNearbyTrust();
    notifyListeners();
  }

  @override
  Future<void> revokeTrustedDevice(String id) async {
    await trust.revoke(id);
    _refreshNearbyTrust();
    notifyListeners();
  }

  @override
  Future<void> forgetTrustedDevice(String id) async {
    await trust.forget(id);
    _refreshNearbyTrust();
    notifyListeners();
  }

  @override
  Future<bool> setAlwaysAllow(String id, bool allow) async {
    final ok = await trust.setAlwaysAllow(id, allow);
    notifyListeners();
    return ok;
  }

  @override
  Future<bool> markDeviceVerified(String id) async {
    final ok = await trust.markVerified(id);
    _refreshNearbyTrust();
    notifyListeners();
    return ok;
  }

  @override
  String codeFor(TrustedDevice d) =>
      verificationCode(identity.fingerprint, d.fingerprint);

  /// Sends the same files again to the same device. If the receiver kept
  /// the interrupted part, it continues from there (same transfer id).
  @override
  Future<TransferJob> forgetAndPairAgain(
    TransferJob job, {
    Future<bool> Function(String code)? confirmCode,
  }) async {
    final dev = trust.byId(job.trustedId ?? '');
    final devId = dev?.deviceId ?? job.peerDeviceId;
    NearbyDevice? n;
    for (final d in _nearby.values) {
      if (d.deviceId == devId) n = d;
    }
    final host = n?.host ?? dev?.lastHost;
    final port = n?.port ?? dev?.lastPort;
    if (host == null || port == null) {
      throw const PairingException(
        'The other device is not on this network right now. Open Isekai '
        'Drop on it (same Wi-Fi), then try again.',
      );
    }
    // The session below asks the other device; only its Accept pairs
    // again (TOFU + the user). The old pairing is gone either way: it no
    // longer worked.
    if (dev != null) await forgetTrustedDevice(dev.id);
    final session = await beginPairing(host, port);
    final fresh = await session._confirmSend(job.sources, confirmCode);
    final next = await send(fresh, job.sources, host: host, port: port);
    job.retriedBy = next.id;
    notifyListeners();
    return next;
  }

  @override
  Future<TransferJob?> retry(TransferJob job) async {
    if (!job.canRetry) return null;
    final dev = trust.byId(job.trustedId ?? '');
    if (dev == null) return null;
    final next = await send(dev, job.sources);
    job.retriedBy = next.id;
    notifyListeners();
    return next;
  }

  /// Removes finished jobs from the list (History keeps the record).
  @override
  void clearFinishedJobs() {
    _jobs.removeWhere((j) => !j.isActive);
    notifyListeners();
  }

  void _refreshNearbyTrust() {
    for (final k in _nearby.keys.toList()) {
      _nearby[k] = _withTrustOf(_nearby[k]!);
    }
  }

  String _cleanName(Object? v) => cleanDeviceName(v);
}

/// C6: the other side's TLS certificate, or (none: should never happen
/// with TLS 1.2+/1.3, but must not crash) closes [s] and throws.
@visibleForTesting
X509Certificate requirePeerCertificate(SecureSocket s) {
  final c = s.peerCertificate;
  if (c != null) return c;
  s.destroy();
  throw const PairingException(
    'The other device did not identify itself. Pairing stopped for your '
    'safety. Try again.',
  );
}

class PairingException implements Exception {
  const PairingException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// C2: the user said the codes are not the same (or tapped Cancel).
/// Nothing was sent and nothing was paired on this device.
class PairingCancelled extends PairingException {
  const PairingCancelled()
    : super('Cancelled. Nothing was sent and nothing was paired.');
}

/// Client side of pairing: shows [code]; the user confirms it matches the
/// other screen, then [confirm] asks the other device to approve.
class PairingSession {
  PairingSession._({
    required IsekaiEngine engine,
    required SecureSocket socket,
    required this.host,
    required this.port,
    required this.serverFp,
    required this.serverCertPem,
    required this.code,
    this.verifiedByQr = false,
  }) : _engine = engine, // ignore: prefer_initializing_formals
       _socket = socket; // ignore: prefer_initializing_formals

  final IsekaiEngine _engine;
  final SecureSocket _socket;
  final String host;
  final int port;
  final String serverFp;
  final String serverCertPem;
  final String code;

  /// The other device's key matched the scanned QR code exactly.
  final bool verifiedByQr;

  /// Sends the pairing request; the other device shows one
  /// "Accept NAME?" question. With [offer], that question also says which
  /// files are coming, and accepting it accepts them too (one-time).
  /// [codeCompared]: this user compared [code] with the other screen.
  Future<TrustedDevice> confirm({
    List<SendSource>? offer,
    bool codeCompared = false,
    Future<bool> Function(String code)? confirmCode,
  }) async {
    try {
      return await _engine._clientConfirmPairing(
        this,
        offer: offer,
        codeCompared: codeCompared,
        confirmCode: confirmCode,
      );
    } catch (e) {
      _engine.recordException('pair_confirm', e);
      rethrow;
    }
  }

  /// C2: pair and offer [files]; see [IsekaiEngine.sendToNearby].
  Future<TrustedDevice> _confirmSend(
    List<SendSource> files,
    Future<bool> Function(String code)? confirmCode,
  ) async {
    try {
      return await _engine._clientConfirmPairing(
        this,
        offer: files,
        confirmCode: confirmCode,
      );
    } on PairingCancelled {
      rethrow;
    } catch (e) {
      _engine.recordException('pair_confirm', e);
      rethrow;
    }
  }

  void cancel() => _socket.destroy();
}

/// A device seen on the network. Trust comes only from [trusted].
class NearbyDevice {
  NearbyDevice({
    required this.deviceId,
    required this.name,
    required this.platform,
    required this.host,
    required this.port,
    required this.seenAt,
    this.trusted,
    this.fingerprintMismatch = false,
    this.fingerprint = '',
    this.looksLikePaired,
  });

  final String deviceId;
  final String name;
  final String platform;
  final String host;
  final int port;
  final DateTime seenAt;
  final TrustedDevice? trusted;

  /// Paired (same device id) but it now shows a different key: blocked
  /// until paired again.
  final bool fingerprintMismatch;

  /// Key fingerprint seen on the network ('' = not known).
  final String fingerprint;

  /// 0.11.2: not paired, but a paired device has the same name and platform
  /// with another key (probably that device was reinstalled or reset).
  /// A hint for the label only; names can be copied, so it grants nothing.
  final String? looksLikePaired;

  /// Shown as "Needs pairing again".
  bool get needsRepair => fingerprintMismatch || looksLikePaired != null;

  NearbyDevice withTrust(
    TrustedDevice? t, {
    bool? mismatch,
    String? looksLike,
  }) => NearbyDevice(
    deviceId: deviceId,
    name: name,
    platform: platform,
    host: host,
    port: port,
    seenAt: seenAt,
    trusted: t,
    fingerprintMismatch: (mismatch ?? fingerprintMismatch) && t != null,
    fingerprint: fingerprint,
    looksLikePaired: t == null ? looksLike : null,
  );
}

/// 0.11.2: a send failure that most likely means the other device does
/// not accept this device's key (TLS 1.3 reports a refused client
/// certificate only after the handshake, when the first answer is read).
/// Certificates are valid from 2 days before creation for 10 years, so the
/// clock is only a cause if one is more than 2 days wrong.
bool keyRefusalLikely(String stage, String cls) =>
    (stage == 'connect' &&
        (cls == 'tls_handshake_failed' || cls == 'tls_error')) ||
    (stage == 'answer' && cls != 'timeout');

/// 0.11.2: see [TransferEngine.rejectedPeer].
class RejectedPeer {
  RejectedPeer({
    required this.nearbyId,
    required this.name,
    required this.pairedName,
    required this.at,
  });

  /// Device id of the [NearbyDevice] to pair again with.
  final String nearbyId;
  final String name;

  /// Name of the old pairing it most likely replaces.
  final String pairedName;
  final DateTime at;
}

/// 0.11.2: a paired device with the same name and platform as a device
/// that now shows [fingerprint] (another key). Null if none.
TrustedDevice? sameNameOtherKey(
  Iterable<TrustedDevice> devices,
  String name,
  String platform,
  String fingerprint,
) {
  final n = name.trim().toLowerCase();
  if (n.isEmpty) return null;
  for (final d in devices) {
    if (d.name.trim().toLowerCase() == n &&
        d.platform == platform &&
        d.fingerprint != fingerprint) {
      return d;
    }
  }
  return null;
}

/// Same files to the same device => same id, so the receiver can continue an
/// interrupted transfer even after this app was restarted. Contains no
/// file data. A different file with the same name and size gives the same
/// id; the final SHA-256 check then fails and the next retry starts fresh.
String transferIdFor(String peerFingerprint, List<SendSource> files) {
  final b = StringBuffer('isekai-tid-v2|$peerFingerprint');
  for (final f in files) {
    b.write('|${f.relativePath}|${f.size}|${f.versionTag ?? ''}');
  }
  return sha256.convert(utf8.encode(b.toString())).toString().substring(0, 32);
}

/// Flushes, but gives up as soon as the socket is closed or broken. A plain
/// flush() can wait forever after the other side has destroyed the
/// connection, because our frame reader pauses the socket between frames.
Future<void> _flushOrClosed(Socket sock) => Future.any<void>([
  sock.flush(),
  sock.done.then<void>(
    (_) => throw const SocketException('Connection closed'),
    onError: (Object _) => throw const SocketException('Connection closed'),
  ),
]);

enum _SendStage { connect, answer, transfer }

/// A Fast direct link in use by one send: the control connection over the
/// normal network (keeps the receiver's link on) and the data connection.
class _DirectUse {
  _DirectUse(this.control, this.controlReader, this.sock, this.link, this.join);
  final SecureSocket control;
  final FrameReader controlReader;
  final SecureSocket sock;
  final DirectLinkInfo link;
  final DirectJoin join;

  Future<void> close(DirectLinkPlatform? plat) async {
    try {
      control.add(jsonFrame({'t': 'direct_end'}));
      await control.flush().timeout(const Duration(seconds: 2));
    } catch (_) {}
    control.destroy();
    await controlReader.cancel();
    try {
      await plat?.leave();
    } catch (_) {}
  }
}

/// Receiving: writing to this device's storage failed (not the network).
class _WriteFailed implements Exception {
  _WriteFailed(this.cause);
  final Object cause;
}

/// One-time "this transfer is already accepted" from a one-tap pair+send.
class _PreApproval {
  _PreApproval(this.tid, this.until);
  final String tid;
  final DateTime until;
}

class _PairOffer {
  _PairOffer(this.count, this.bytes, this.tid, this.names);
  final int count;
  final int bytes;
  final String tid;
  final List<String> names;

  static _PairOffer? parse(Object? v) {
    if (v is! Map) return null;
    final c = v['count'];
    final b = v['bytes'];
    final t = v['tid'];
    if (c is! int || c <= 0 || c > 10000 || b is! int || b < 0) return null;
    if (t is! String || !RegExp(r'^[0-9a-f]{16,64}$').hasMatch(t)) return null;
    final n = v['names'];
    return _PairOffer(c, b, t, [
      if (n is List)
        for (final x in n.take(3))
          if (x is String) sanitizeRelativePath(x),
    ]);
  }
}

/// 0.9.2: DATA frames are at most this big. Sources may hand over larger
/// chunks; they are split (no copy) before framing.
const int kDataFrameBytes = 256 * 1024;

/// Used when the file is hashed elsewhere (natively).
class _NoHasher implements FileHasher {
  @override
  Future<void> add(List<int> chunk) async {}
  @override
  Future<String> close() async => '';
  @override
  void dispose() {}
}
