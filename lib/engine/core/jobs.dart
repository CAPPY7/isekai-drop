import 'dart:async';

import 'package:flutter/foundation.dart';

import '../direct/direct_link.dart';
import 'send_source.dart';

enum JobDirection { sending, receiving }

enum JobState {
  waiting('Waiting'),
  running('Sending'),
  completed('Done'),
  failed('Failed'),
  cancelled('Cancelled');

  const JobState(this.label);

  /// Audit #11: plain word for the screen (never show [name]).
  final String label;
}

/// Friendly status for a job, including direction, pause and queue.
String jobStatusLabel(TransferJob j) {
  if (j.queued) return 'Queued';
  if (j.state == JobState.running) {
    if (j.paused) return 'Paused';
    return j.direction == JobDirection.sending ? 'Sending' : 'Receiving';
  }
  return j.state.label;
}

/// C6 (0.11.4): the other device can keep one transfer paused for at most
/// this long in total; then this side stops it (Retry continues).
const Duration kMaxPeerPause = Duration(minutes: 30);

/// C6: thrown when [kMaxPeerPause] is used up.
class PeerPauseTooLong implements Exception {
  const PeerPauseTooLong();
  @override
  String toString() => 'PeerPauseTooLong';
}

/// One transfer. Speed is MEASURED from bytes actually moved over time.
class TransferJob extends ChangeNotifier {
  TransferJob({
    required this.id,
    required this.direction,
    required this.peerName,
    required this.fileCount,
    required this.totalBytes,
    this.peerDeviceId,
    this.peerPlatform = '',
    this.trustedId,
    this.sources = const [],
    this.fileNames = const [],
  }) : createdAt = DateTime.now().toUtc();

  final DateTime createdAt;

  /// The other device's id (for History). Null if unknown.
  final String? peerDeviceId;

  /// Other device's platform name ("android", ...), for benchmark records.
  final String peerPlatform;

  /// TrustStore record id of the other device (for Retry).
  final String? trustedId;

  /// What was sent (sending jobs only), kept so Retry can send it again.
  final List<SendSource> sources;

  /// Relative file names, kept in memory only (History stores them only if
  /// the user allows it). Never logged.
  final List<String> fileNames;

  /// Bytes that were already on the receiver from an earlier, interrupted
  /// attempt and were not sent again.
  int resumedBytes = 0;

  /// 0.10.0: which way the files go (null = not connected yet).
  LinkRoute? route;

  /// Band / link speed of a Fast direct link, e.g. "5 GHz (5180 MHz)".
  String? routeDetail;

  /// Why Fast direct was not used, or what is being set up.
  String? routeNote;

  void setRoute(LinkRoute? r, {String? detail, String? note}) {
    if (r != null) route = r;
    routeDetail = detail ?? (r == null ? routeDetail : null);
    if (note != null || r == null) routeNote = note;
    notifyListeners();
  }

  /// One line for the transfer card.
  String? get routeLine {
    final r = route;
    if (r == null) return routeNote;
    return [r.label, if (routeDetail != null) routeDetail].join(', ');
  }

  /// Set when a newer job retries this one.
  String? retriedBy;

  bool get canRetry =>
      direction == JobDirection.sending &&
      !isActive &&
      state != JobState.completed &&
      sources.isNotEmpty &&
      retriedBy == null;

  final String id;
  final JobDirection direction;
  final String peerName;
  final int fileCount;
  final int totalBytes;

  JobState state = JobState.waiting;
  int bytesDone = 0;
  int filesDone = 0;
  String? message;
  final List<String> savedTo = [];

  final Stopwatch _clock = Stopwatch();
  final List<(int, int)> _samples = []; // (elapsed ms, bytes)
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
  bool cancelRequested = false;
  void Function()? onCancel;

  /// Paused on THIS device by the user.
  bool paused = false;

  /// The other device told us it paused.
  bool pausedByPeer = false;

  /// C6: how long the other device may keep this transfer paused in total.
  Duration peerPauseLimit = kMaxPeerPause;
  final Stopwatch _peerPaused = Stopwatch();

  /// C6: total time the other device kept this transfer paused so far.
  Duration get peerPausedTotal => _peerPaused.elapsed;

  /// C6: pause time the other device has left (zero = used up).
  Duration get peerPauseLeft {
    final left = peerPauseLimit - _peerPaused.elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  /// Sent to the other device when we pause/resume (set by the engine).
  void Function(bool paused)? onPauseChanged;

  /// Waiting in the send queue behind another transfer.
  bool queued = false;

  Completer<void>? _resume;
  int _lastProgressMs = 0;

  bool get canPause => state == JobState.running;

  /// True when running, not paused, but no bytes moved for 5 s (for example
  /// the other device paused or the connection is stuck).
  bool get stalled =>
      state == JobState.running &&
      !paused &&
      _clock.elapsedMilliseconds - _lastProgressMs > 5000;

  /// True if this transfer was ever paused (then it is not a fair
  /// benchmark run).
  bool wasPaused = false;

  void pause() {
    if (!canPause || paused) return;
    paused = true;
    wasPaused = true;
    _resume = Completer<void>();
    _clock.stop();
    _samples.clear();
    onPauseChanged?.call(true);
    notifyListeners();
  }

  void resume() {
    if (!paused) return;
    paused = false;
    _clock.start();
    _lastProgressMs = _clock.elapsedMilliseconds;
    onPauseChanged?.call(false);
    _resume?.complete();
    _resume = null;
    notifyListeners();
  }

  /// Engine calls this between pieces; returns when not paused.
  Future<void> waitIfPaused() async {
    final r = _resume;
    if (paused && r != null) await r.future;
  }

  void setPeerPaused(bool v) {
    if (pausedByPeer == v) return;
    pausedByPeer = v;
    if (v) {
      _peerPaused.start();
    } else {
      _peerPaused.stop();
    }
    if (v) wasPaused = true;
    if (v) {
      _samples.clear();
      _clock.stop();
    } else {
      if (!paused && isActive) _clock.start();
      _lastProgressMs = _clock.elapsedMilliseconds;
    }
    notifyListeners();
  }

  bool get isActive => state == JobState.waiting || state == JobState.running;
  double get progress => totalBytes == 0 ? 1 : bytesDone / totalBytes;
  Duration get elapsed => _clock.elapsed;

  /// Measured speed over the last ~2 seconds, in bytes per second.
  /// Null until enough real data has been measured.
  double? get currentSpeed {
    if (paused || pausedByPeer) return null;
    if (_samples.length < 2) return null;
    final first = _samples.first;
    final last = _samples.last;
    final ms = last.$1 - first.$1;
    if (ms < 300) return null;
    return (last.$2 - first.$2) * 1000 / ms;
  }

  /// Measured average speed for the whole transfer so far.
  double? get averageSpeed {
    final ms = _clock.elapsedMilliseconds;
    final moved = bytesDone - resumedBytes;
    if (ms < 300 || moved <= 0) return null;
    return moved * 1000 / ms;
  }

  Duration? get timeLeft {
    if (paused || pausedByPeer) return null;
    final s = currentSpeed ?? averageSpeed;
    if (s == null || s <= 0 || state != JobState.running) return null;
    return Duration(seconds: ((totalBytes - bytesDone) / s).ceil());
  }

  void start() {
    queued = false;
    state = JobState.running;
    _clock.start();
    notifyListeners();
  }

  /// Counts bytes that were already received earlier (not measured speed).
  void addResumed(int n) {
    resumedBytes += n;
    bytesDone += n;
    notifyListeners();
  }

  void addBytes(int n) {
    bytesDone += n;
    final now = _clock.elapsedMilliseconds;
    _lastProgressMs = now;
    // 0.9.2: at most one speed sample per 50 ms (was one per chunk, which
    // at high speed meant thousands of list shifts per second).
    if (_samples.isNotEmpty && now - _samples.last.$1 < 50) {
      _samples[_samples.length - 1] = (_samples.last.$1, bytesDone);
      return _maybeNotify();
    }
    _samples.add((now, bytesDone));
    while (_samples.length > 2 && now - _samples.first.$1 > 2000) {
      _samples.removeAt(0);
    }
    _maybeNotify();
  }

  void _maybeNotify() {
    final t = DateTime.now();
    if (t.difference(_lastNotify).inMilliseconds >= 150) {
      _lastNotify = t;
      notifyListeners();
    }
  }

  /// The other device said no (declined / not accepting / not trusted):
  /// a decision, not a network failure, so it is not kept for retry.
  bool refusedByPeer = false;

  /// 0.11.2: failed because the other device refused this device's key
  /// (or it showed another key): offer "Forget and pair again".
  bool needsRepair = false;

  void finish(JobState s, [String? msg]) {
    if (!isActive) return;
    _clock.stop();
    paused = false;
    _resume?.complete();
    _resume = null;
    queued = false;
    state = s;
    message = msg;
    notifyListeners();
  }

  void cancel() {
    if (!isActive) return;
    cancelRequested = true;
    onCancel?.call();
    finish(JobState.cancelled, 'Cancelled');
  }
}

/// E1: text = a short text or link (0.12.1).
enum RequestKind { pairing, transfer, text }

/// Something the user must approve or decline on THIS device.
class PendingRequest {
  PendingRequest({
    required this.id,
    required this.kind,
    required this.peerName,
    required this.peerPlatform,
    this.code,
    this.fileNames = const [],
    this.totalBytes = 0,
    this.job,
    this.keyChanged = false,
    this.replacesName,
    this.resumeBytes = 0,
    this.offerCount = 0,
    this.deviceId,
    this.peerVerified = false,
    this.qrVerified = false,
    this.textBody,
  });

  /// E1: the text, for [RequestKind.text]. Kept in memory only.
  final String? textBody;

  /// D3: the other device's id (transfer requests from paired devices).
  final String? deviceId;

  /// D3: the other device is VERIFIED: the question can offer "Always
  /// allow this device".
  final bool peerVerified;

  /// Pairing: the other device already checked our key against a QR code.
  final bool qrVerified;

  /// Pairing: this user ticked "the other screen shows the same code".
  bool codeWasChecked = false;

  /// D3: the user ticked "Always allow this device" (used only when
  /// [peerVerified] and the request is approved).
  bool alwaysAllow = false;

  /// Pairing (0.9.1 one-tap send): the peer also wants to send this many
  /// files ([totalBytes] in total, first names in [fileNames]). Accepting
  /// the pairing accepts these files too.
  final int offerCount;

  /// Pairing: a device with this id was known with a DIFFERENT key.
  final bool keyChanged;

  /// Pairing (0.11.2): not known by id, but a paired device has the same
  /// name and platform with another key. Accepting replaces that pairing.
  final String? replacesName;

  /// Transfer: bytes already received in an earlier attempt.
  final int resumeBytes;

  final String id;
  final RequestKind kind;
  final String peerName;
  final String peerPlatform;
  final String? code;
  final List<String> fileNames;
  final int totalBytes;
  TransferJob? job;
  final Completer<bool> _decision = Completer<bool>();

  Future<bool> get decision => _decision.future;
  bool get decided => _decision.isCompleted;

  void approve() {
    if (!decided) _decision.complete(true);
  }

  void decline() {
    if (!decided) _decision.complete(false);
  }

  /// A3: "Block this device" in the pairing question: declines, and the
  /// engine adds the key to the blocked list.
  bool blockRequested = false;

  void block() {
    if (decided) return;
    blockRequested = true;
    _decision.complete(false);
  }

  /// Audit #7: true when nobody answered in time. The dialog closes itself.
  bool expired = false;

  void expire() {
    if (decided) return;
    expired = true;
    _decision.complete(false);
  }
}
