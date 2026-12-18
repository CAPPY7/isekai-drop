package com.isujaykumar.isekaidrop

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import java.net.Inet4Address
import android.net.wifi.WifiInfo
import android.provider.DocumentsContract
import android.view.WindowManager
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import androidx.activity.result.ActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.FileInputStream
import java.util.concurrent.Executors

/**
 * Small native helpers for Isekai Drop on Android:
 *  - system file picker returning content URIs (no copy into memory),
 *  - read access through a file descriptor so Dart can stream the file,
 *  - saving verified received files into Downloads/Isekai Drop,
 *  - a Wi-Fi multicast lock so device discovery packets are received,
 *  - folder picking (structure kept), connection info for Diagnostics,
 *  - keeping the screen on while a transfer runs.
 */
class MainActivity : FlutterFragmentActivity() {
    private val channelName = "isekai_drop/android"
    private var pendingFolder: MethodChannel.Result? = null

    // C6 (0.11.4): Activity Result API instead of the deprecated
    // onActivityResult. Registered when the activity is created, so a result
    // still arrives after Android recreated the app while the picker was
    // open. Then the Dart side that asked is gone: the result is kept in
    // [lostPick] until the Send screen takes it ("takeLostPick").
    private val filesLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { r -> onFilesResult(r) }
    private val folderLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { r -> onFolderResult(r) }
    private var lostPick: Map<String, Any?>? = null

    // D1 (0.12.0): files shared from another app, kept until the Send
    // screen takes them ("takeShared").
    private val sharedFiles = mutableListOf<Map<String, Any?>>()
    private var sharedUnreadable = 0

    // D2: the "incoming request" notification is only shown when the app
    // is not on screen (the Accept question is visible otherwise).
    private var visible = false

    override fun onResume() {
        super.onResume()
        visible = true
        TransferService.requestNotice(this, false)
    }

    override fun onPause() {
        visible = false
        super.onPause()
    }

    private val notifyRequest = 4716
    private var pendingNotify: MethodChannel.Result? = null

    private fun askNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (pendingNotify != null) { result.error("busy", "Already asking", null); return }
        pendingNotify = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), notifyRequest)
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        // After a recreation the same intent comes back: already taken.
        if (savedInstanceState == null) takeShareIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        takeShareIntent(intent)
    }

    @Suppress("DEPRECATION")
    private fun takeShareIntent(i: Intent?) {
        if (i == null) return
        val uris = mutableListOf<Uri>()
        when (i.action) {
            Intent.ACTION_SEND -> (i.getParcelableExtra<android.os.Parcelable>(Intent.EXTRA_STREAM) as? Uri)?.let { uris.add(it) }
            Intent.ACTION_SEND_MULTIPLE ->
                i.getParcelableArrayListExtra<android.os.Parcelable>(Intent.EXTRA_STREAM)?.forEach { p -> (p as? Uri)?.let { uris.add(it) } }
            else -> return
        }
        i.action = null // handled once
        if (uris.isEmpty()) {
            sharedUnreadable++ // e.g. only text was shared
            return
        }
        for (u in uris) {
            // A file:// link could point into this app's own folder, and
            // our own content links must never be sent on.
            if (u.scheme != "content" || (u.authority ?: "").startsWith(packageName)) {
                sharedUnreadable++
                continue
            }
            keepAccess(u)
            try {
                sharedFiles.add(describe(u))
            } catch (_: Exception) {
                sharedUnreadable++
            }
        }
    }

    // Audit #6: Android 9 and older have no MediaStore.Downloads, so writing
    // to the public Downloads folder needs WRITE_EXTERNAL_STORAGE (declared
    // with maxSdkVersion=28, never requested on Android 10+).
    private val legacyRequest = 4714
    private var pendingLegacy: MethodChannel.Result? = null

    private fun legacyGranted(): Boolean =
        Build.VERSION.SDK_INT >= 29 ||
            checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED

    private fun ensureLegacyStorage(result: MethodChannel.Result) {
        if (legacyGranted()) { result.success(true); return }
        if (pendingLegacy != null) { result.error("busy", "Already asking", null); return }
        pendingLegacy = result
        requestPermissions(arrayOf(android.Manifest.permission.WRITE_EXTERNAL_STORAGE), legacyRequest)
    }

    /** Public Downloads/Isekai Drop when allowed, else the app's own folder. */
    @Suppress("DEPRECATION")
    private fun legacyBase(): File =
        if (legacyGranted()) File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "Isekai Drop")
        else File(getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "Isekai Drop")
    private var channel: MethodChannel? = null
    private var nsdReg: NsdManager.RegistrationListener? = null
    private var nsdDisc: NsdManager.DiscoveryListener? = null
    private val resolveQueue = ArrayDeque<NsdServiceInfo>()
    private var resolving = false
    private var pendingPick: MethodChannel.Result? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private val io = Executors.newSingleThreadExecutor()
    // 0.9.2: open files being sent. Each keeps a SHA-256 of everything read
    // so far (MessageDigest is hardware-accelerated on ARMv8; the Dart
    // SHA-256 is pure Dart and much slower).
    private class Reader(val ins: java.io.InputStream) {
        val digest: java.security.MessageDigest = java.security.MessageDigest.getInstance("SHA-256")
        var bytes = 0L
    }
    private val readers = java.util.concurrent.ConcurrentHashMap<Int, Reader>()
    private val nextReader = java.util.concurrent.atomic.AtomicInteger(1)
    private var wifiLock: WifiManager.WifiLock? = null
    private var wakeLock: android.os.PowerManager.WakeLock? = null
    // 0.10.2: why the Wi-Fi/CPU locks are held ("job", "speed").
    private val awakeReasons = mutableSetOf<String>()
    private val nativeSpeed = NativeSpeed()
    // 0.10.0 Fast direct (see DirectLinks.kt).
    private var direct: DirectLinks? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 0.9.2 speed: file reading and hashing run on background task
        // queues (not the Android UI thread), with their own channels.
        // Before, every 512 KiB chunk hopped through the UI thread.
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(
            messenger, "isekai_drop/android_read",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result -> onReadCall(call, result) }
        MethodChannel(
            messenger, "isekai_drop/android_hash",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            if (call.method == "hashFile") hashFile(call.argument<String>("path")!!, result)
            else result.notImplemented()
        }
        // C1 (0.11.4): received files are written straight into a hidden
        // Downloads item on this channel's own serial background queue.
        val media = MediaWriter(this)
        MethodChannel(
            messenger, "isekai_drop/media",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result -> media.handle(call, result) }
        // D2 (0.12.0): foreground service + notifications.
        val service = MethodChannel(messenger, "isekai_drop/service")
        TransferService.onCancel = { runOnUiThread { service.invokeMethod("cancel", null) } }
        service.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    val s = mutableMapOf<String, Int>()
                    for (k in listOf("sending", "receiving", "requests", "done", "total")) {
                        s[k] = (call.argument<Number>(k) ?: 0).let { n ->
                            n.toLong().coerceIn(0L, Int.MAX_VALUE.toLong()).toInt()
                        }
                    }
                    result.success(TransferService.update(this, s, visible))
                }
                "stop" -> {
                    TransferService.stop(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        val directChannel = MethodChannel(messenger, "isekai_drop/direct")
        val dl = DirectLinks(this, directChannel) {
            boundTo = null
            evaluateBinding()
        }
        direct = dl
        directChannel.setMethodCallHandler { call, result -> dl.handle(call, result) }
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel!!.setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickFiles" -> pickFiles(result)
                    // 0.9.1: picked files are read through a Java stream
                    // (ContentResolver). Re-opening "/proc/self/fd/N" from
                    // Dart fails on Android 11+ scoped storage (EACCES),
                    // which made every send fail at 0%.
                    // (0.9.2: openRead/readChunk/closeRead moved to the
                    // "isekai_drop/android_read" background channel.)
                    "ensureLegacyStorage" -> ensureLegacyStorage(result)
                    // C6: a picker result that arrived after the app was
                    // recreated (null when there is none).
                    // D2: Android 13+ notification permission (asked once,
                    // after the app explained why).
                    "askNotifications" -> askNotifications(result)
                    // D4: "Open" / "Show in folder" after receiving.
                    "openReceived" -> openReceived(call.argument<String>("path") ?: "", result)
                    "openReceiveFolder" -> result.success(openReceiveFolder())
                    // E1: a received http/https link, only after the user taps Open.
                    "openLink" -> result.success(openLink(call.argument<String>("url") ?: ""))
                    "takeShared" -> {
                        if (sharedFiles.isEmpty() && sharedUnreadable == 0) {
                            result.success(null)
                        } else {
                            result.success(mapOf("files" to sharedFiles.toList(), "unreadable" to sharedUnreadable))
                            sharedFiles.clear()
                            sharedUnreadable = 0
                        }
                    }
                    "takeLostPick" -> {
                        result.success(lostPick)
                        lostPick = null
                    }
                    "releaseUnusedUris" -> {
                        releaseUnusedUris(call.argument<List<String>>("keep") ?: emptyList())
                        result.success(null)
                    }
                    "releaseUris" -> {
                        releaseUris(
                            call.argument<List<String>>("release") ?: emptyList(),
                            call.argument<List<String>>("keep") ?: emptyList(),
                        )
                        result.success(null)
                    }
                    // Audit #15: partial files live here (not cache: the
                    // system may clear it; not backed up to the cloud).
                    "noBackupDir" -> result.success(noBackupFilesDir.absolutePath)
                    // Audit #16: free bytes before accepting a transfer.
                    "freeSpace" -> result.success(
                        try { android.os.StatFs(call.argument<String>("path")!!).availableBytes } catch (e: Exception) { null }
                    )
                    "exportToDownloads" -> exportToDownloads(
                        call.argument<String>("path")!!,
                        call.argument<String>("name")!!,
                        call.argument<String>("sub") ?: "",
                        result,
                    )
                    "pickFolder" -> pickFolder(result)
                    "nsdStart" -> {
                        @Suppress("UNCHECKED_CAST")
                        nsdStart(
                            call.argument<String>("name")!!,
                            call.argument<Int>("port")!!,
                            call.argument<Map<String, String>>("txt") ?: emptyMap(),
                            call.argument<Boolean>("advertise") ?: true,
                        )
                        result.success(null)
                    }
                    "nsdStop" -> {
                        nsdStop()
                        result.success(null)
                    }
                    "folderExists" -> folderExists(call.argument<String>("name")!!, result)
                    "networkInfo" -> result.success(networkInfo())
                    // 0.11.0: default device name. The name set in Android
                    // Settings > About phone (e.g. "OnePlus 9"), else maker + model.
                    "deviceName" -> result.success(
                        mapOf(
                            "deviceName" to try {
                                android.provider.Settings.Global.getString(contentResolver, "device_name")
                            } catch (_: Exception) {
                                null
                            },
                            "manufacturer" to Build.MANUFACTURER,
                            "model" to Build.MODEL,
                        ),
                    )
                    // 0.10.1 Speed test: write zeros into Downloads, then delete.
                    "speedWriteDownloads" -> speedWriteDownloads(
                        (call.argument<Number>("bytes") ?: 0).toLong(),
                        (call.argument<Number>("limitMs") ?: 15000).toLong(),
                        result,
                    )
                    "keepScreenOn" -> {
                        val on = call.argument<Boolean>("on") == true
                        if (on) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        setAwake("job", on)
                        result.success(null)
                    }
                    // 0.10.2: Wi-Fi lock + CPU wake lock without the screen
                    // flag (Speed test on both devices). Returns what is held.
                    "transferAwake" -> result.success(
                        setAwake(call.argument<String>("reason") ?: "speed", call.argument<Boolean>("on") == true)
                    )
                    "nativeSinkStart", "nativeSinkEnd", "nativeSend" -> nativeSpeed.handle(call, result)
                    "localNets" -> {
                        try {
                            result.success(localNetsInfo())
                        } catch (e: Exception) {
                            result.success(null)
                        }
                    }
                    "acquireMulticastLock" -> {
                        try {
                            if (multicastLock == null) {
                                val wifi = applicationContext.getSystemService(WIFI_SERVICE) as WifiManager
                                multicastLock = wifi.createMulticastLock("isekai-drop-discovery").apply {
                                    setReferenceCounted(false)
                                    acquire()
                                }
                            }
                            // Same moment: make sure traffic to a Wi-Fi
                            // without internet stays on Wi-Fi (Phase 7d).
                            watchWifiForBinding()
                            result.success(true)
                        } catch (e: Exception) {
                            watchWifiForBinding()
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // ------------------------------------- Wi-Fi without internet (Phase 7d)
    //
    // When the joined Wi-Fi (e.g. another phone's app hotspot, or a router
    // without internet) has no internet, Android keeps mobile data as the
    // default network. Then our connections and discovery packets can leave
    // over mobile data and never reach the other device. Fix: bind this app's
    // process to that Wi-Fi while it is the only Wi-Fi and the default network
    // is not Wi-Fi; undo it as soon as that is no longer true.

    private var wifiCallback: ConnectivityManager.NetworkCallback? = null
    private val wifiNets = mutableSetOf<Network>()
    @Volatile private var boundTo: Network? = null
    @Volatile private var bindingNote: String? = null

    private fun watchWifiForBinding() {
        if (wifiCallback != null) return
        val cm = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(n: Network) {
                synchronized(wifiNets) { wifiNets.add(n) }
                evaluateBinding()
            }
            override fun onCapabilitiesChanged(n: Network, c: NetworkCapabilities) {
                evaluateBinding()
            }
            override fun onLost(n: Network) {
                synchronized(wifiNets) { wifiNets.remove(n) }
                evaluateBinding()
            }
        }
        try {
            val req = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .build()
            cm.registerNetworkCallback(req, cb)
            wifiCallback = cb
        } catch (_: Exception) {
            bindingNote = "could not watch Wi-Fi"
        }
    }

    private fun evaluateBinding() {
        // A Fast direct join owns the binding while it lasts.
        if (direct?.ownsBinding == true) {
            bindingNote = "Fast direct link in use"
            return
        }
        val cm = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
        try {
            val wifis = synchronized(wifiNets) { wifiNets.toList() }
            val active = cm.activeNetwork
            val activeIsWifi = active != null &&
                cm.getNetworkCapabilities(active)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
            val target = if (!activeIsWifi && wifis.size == 1) wifis[0] else null
            if (target != boundTo) {
                cm.bindProcessToNetwork(target)
                boundTo = target
            }
            bindingNote = when {
                target != null -> "Wi-Fi has no internet: this app is kept on Wi-Fi"
                activeIsWifi -> "Wi-Fi is the default network"
                wifis.size > 1 -> "several Wi-Fi networks: not binding"
                else -> null
            }
        } catch (_: Exception) {
            bindingNote = "binding to Wi-Fi failed"
        }
    }

    /** This device's IPv4 addresses with prefix and Wi-Fi flag, for
     *  discovery (subnet broadcast) and the QR code. Own addresses only.
     *  (Not "networkInfo": that name is the Diagnostics link-speed call.) */
    private fun localNetsInfo(): Map<String, Any?> {
        val cm = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
        val wifiIfaces = mutableSetOf<String>()
        try {
            @Suppress("DEPRECATION")
            for (n in cm.allNetworks) {
                val caps = cm.getNetworkCapabilities(n) ?: continue
                if (!caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) continue
                cm.getLinkProperties(n)?.interfaceName?.let { wifiIfaces.add(it) }
            }
        } catch (_: Exception) {
        }
        val list = mutableListOf<Map<String, Any?>>()
        try {
            for (ni in java.net.NetworkInterface.getNetworkInterfaces()?.toList() ?: emptyList()) {
                if (!ni.isUp || ni.isLoopback) continue
                for (ia in ni.interfaceAddresses) {
                    val a = ia.address as? Inet4Address ?: continue
                    list.add(mapOf(
                        "name" to ni.name,
                        "ip" to a.hostAddress,
                        "prefix" to ia.networkPrefixLength.toInt(),
                        "wifi" to (ni.name in wifiIfaces),
                    ))
                }
            }
        } catch (_: Exception) {
        }
        return mapOf("nets" to list, "binding" to bindingNote)
    }

    override fun onDestroy() {
        // D2: transfers run in this activity's Flutter engine; when it is
        // closed for good they stop, so the service and notice go too.
        if (isFinishing) {
            TransferService.onCancel = null
            TransferService.stop(this)
        }
        try {
            direct?.dispose()
        } catch (_: Exception) {
        }
        direct = null
        nativeSpeed.dispose()
        synchronized(awakeReasons) { awakeReasons.clear() }
        setWifiLock(false)
        setWakeLock(false)
        try {
            multicastLock?.release()
        } catch (_: Exception) {
        }
        try {
            wifiCallback?.let {
                (getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager).unregisterNetworkCallback(it)
            }
            if (boundTo != null) {
                (getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager).bindProcessToNetwork(null)
            }
        } catch (_: Exception) {
        }
        super.onDestroy()
    }

    private fun pickFiles(result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("busy", "Picker already open", null)
            return
        }
        pendingPick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            // C4: read access that survives an app restart (Retry).
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        try {
            filesLauncher.launch(intent)
        } catch (e: Exception) {
            pendingPick = null
            result.error("picker_failed", e.javaClass.simpleName, null)
        }
    }

    private fun onFilesResult(r: ActivityResult) {
        val result = pendingPick
        pendingPick = null
        val data = r.data
        if (r.resultCode != Activity.RESULT_OK || data == null) {
            result?.success(emptyList<Map<String, Any?>>())
            return
        }
        val uris = mutableListOf<Uri>()
        data.clipData?.let { clip ->
            for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri)
        } ?: data.data?.let { uris.add(it) }
        for (uri in uris) keepAccess(uri)
        val out = uris.map { describe(it) }
        if (result != null) result.success(out) else lostPick = mapOf("files" to out)
    }

    // ------------------------------------------------- D4: open received

    private val riskyExtensions = setOf(
        "apk", "exe", "msi", "dmg", "bat", "cmd", "sh", "scr",
    )

    /** Same hidden characters file-name cleaning drops, so a disguised
     *  installer (photo + reverse-text + "gpj.exe") still warns. */
    private fun isRiskyReceivedName(name: String): Boolean {
        val cleaned = name.replace(
            Regex("[\\u061C\\u200B-\\u200F\\u202A-\\u202E\\u2066-\\u2069\\uFEFF]"),
            "",
        ).lowercase()
        val dot = cleaned.lastIndexOf('.')
        if (dot <= 0 || dot == cleaned.length - 1) return false
        return cleaned.substring(dot + 1) in riskyExtensions
    }

    /** Opens a file this app saved, with the app the user picks. Only
     *  "Downloads/Isekai Drop/..." items (Android 10+) or files inside the
     *  legacy "Isekai Drop" folder (Android 9-). Read access only.
     *  Installers and programs ask in plain English first. */
    private fun openReceived(path: String, result: MethodChannel.Result) {
        val target = resolveReceived(path)
        if (target == null) {
            result.success(false)
            return
        }
        val (uri, name) = target
        if (!isRiskyReceivedName(name)) {
            result.success(viewReceived(uri))
            return
        }
        if (isFinishing) {
            result.success(false)
            return
        }
        var replied = false
        fun reply(ok: Boolean) {
            if (replied) return
            replied = true
            result.success(ok)
        }
        AlertDialog.Builder(this)
            .setTitle("This file can install a program")
            .setMessage(
                "\"$name\" is an installer or a program. Open it only if you " +
                    "trust the person who sent it. Opening it can install software on this phone.",
            )
            .setNegativeButton("Don't open") { _, _ -> reply(false) }
            .setPositiveButton("Open anyway") { _, _ -> reply(viewReceived(uri)) }
            .setOnCancelListener { reply(false) }
            .show()
    }

    private fun viewReceived(uri: Uri): Boolean = try {
        val type = contentResolver.getType(uri) ?: "*/*"
        startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, type)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        true
    } catch (_: Exception) {
        false
    }

    /** The content link and file name, or null when the path is not ours. */
    private fun resolveReceived(path: String): Pair<Uri, String>? {
        return try {
            if (path.startsWith("Downloads/Isekai Drop/") && Build.VERSION.SDK_INT >= 29) {
                val rel = path.removePrefix("Downloads/")
                if (rel.split('/').any { it == ".." || it == "." || it.isEmpty() }) return null
                val name = rel.substringAfterLast('/')
                val dir = Environment.DIRECTORY_DOWNLOADS + "/" + rel.substringBeforeLast('/') + "/"
                var found: Uri? = null
                contentResolver.query(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    arrayOf(MediaStore.Downloads._ID),
                    "${MediaStore.Downloads.RELATIVE_PATH}=? AND ${MediaStore.Downloads.DISPLAY_NAME}=?",
                    arrayOf(dir, name),
                    "${MediaStore.Downloads.DATE_ADDED} DESC",
                )?.use { c ->
                    if (c.moveToFirst()) {
                        found = android.content.ContentUris.withAppendedId(
                            MediaStore.Downloads.EXTERNAL_CONTENT_URI, c.getLong(0),
                        )
                    }
                }
                val uri = found ?: return null
                uri to name
            } else if (path.startsWith("/")) {
                val f = File(path).canonicalFile
                val base = legacyBase().canonicalPath
                if (!f.path.startsWith(base + File.separator) || !f.isFile) return null
                androidx.core.content.FileProvider.getUriForFile(
                    this, "$packageName.files", f,
                ) to f.name
            } else {
                null
            }
        } catch (_: Exception) {
            null
        }
    }

    /** E1: opens an http/https link in the browser. Any other kind of
     *  link (intent:, file:, javascript:, ...) is refused. */
    private fun openLink(url: String): Boolean {
        val u = Uri.parse(url)
        if ((u.scheme != "http" && u.scheme != "https") || u.host.isNullOrEmpty()) return false
        return try {
            startActivity(
                Intent(Intent.ACTION_VIEW, u)
                    .addCategory(Intent.CATEGORY_BROWSABLE)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    /** Downloads/Isekai Drop in the Files app; the Downloads list when the
     *  phone's file manager cannot open a folder directly. */
    private fun openReceiveFolder(): Boolean {
        try {
            val doc = DocumentsContract.buildDocumentUri(
                "com.android.externalstorage.documents", "primary:Download/Isekai Drop",
            )
            startActivity(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(doc, DocumentsContract.Document.MIME_TYPE_DIR)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            return true
        } catch (_: Exception) {
        }
        return try {
            startActivity(Intent(android.app.DownloadManager.ACTION_VIEW_DOWNLOADS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (_: Exception) {
            false
        }
    }

    /** Name and size of a picked or shared file (size -1 = unknown). */
    private fun describe(uri: Uri): Map<String, Any?> {
        var name = "file"
        var size: Long = -1
        contentResolver.query(uri, null, null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val n = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                val s = c.getColumnIndex(OpenableColumns.SIZE)
                if (n >= 0 && !c.isNull(n)) name = c.getString(n)
                if (s >= 0 && !c.isNull(s)) size = c.getLong(s)
            }
        }
        return mapOf("uri" to uri.toString(), "name" to name, "size" to size)
    }

    // ------------------------------------------------- C4: lasting access

    /** C4: keep read access to a picked file or folder after a restart.
     *  Providers that do not allow it are ignored (Retry then reports it). */
    private fun keepAccess(uri: Uri) {
        try {
            contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (_: SecurityException) {
        } catch (_: IllegalArgumentException) {
        }
    }

    /** The URI the permission was granted for: a file inside a picked
     *  folder maps to that folder (tree). */
    private fun grantKey(u: Uri): Uri = try {
        if (DocumentsContract.isTreeUri(u)) {
            DocumentsContract.buildTreeDocumentUri(u.authority, DocumentsContract.getTreeDocumentId(u))
        } else {
            u
        }
    } catch (_: Exception) {
        u
    }

    /** C4: give back access no saved or running send needs any more. */
    private fun releaseUris(release: List<String>, keep: List<String>) {
        val keepKeys = keep.map { grantKey(Uri.parse(it)) }.toSet()
        val held = contentResolver.persistedUriPermissions.map { it.uri }.toSet()
        for (s in release) {
            val k = grantKey(Uri.parse(s))
            if (k in keepKeys || k !in held) continue
            try {
                contentResolver.releasePersistableUriPermission(k, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (_: SecurityException) {
            }
        }
    }

    /** C4: at start, give back every kept read access not in [keep]. */
    private fun releaseUnusedUris(keep: List<String>) {
        val keepKeys = keep.map { grantKey(Uri.parse(it)) }.toSet()
        for (p in contentResolver.persistedUriPermissions) {
            if (!p.isReadPermission || p.uri in keepKeys) continue
            try {
                contentResolver.releasePersistableUriPermission(p.uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (_: SecurityException) {
            }
        }
    }

    private fun onReadCall(call: MethodCall, result: MethodChannel.Result) {
        // Runs on a background task queue: blocking reads are fine here.
        when (call.method) {
            "openRead" -> openRead(call.argument<String>("uri")!!, result)
            "readChunk" -> readChunk(call.argument<Int>("id")!!, call.argument<Int>("max")!!, result)
            // SHA-256 (hex) and byte count of everything read so far.
            "readDigest" -> {
                val r = readers[call.argument<Int>("id")!!]
                if (r == null) result.error("closed", "Reader closed", null)
                else result.success(mapOf("sha256" to hex(r.digest.digest()), "bytes" to r.bytes))
            }
            "closeRead" -> {
                try {
                    readers.remove(call.argument<Int>("id")!!)?.ins?.close()
                } catch (_: Exception) {
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun hex(b: ByteArray): String {
        val sb = StringBuilder(b.size * 2)
        for (x in b) sb.append(String.format("%02x", x.toInt() and 0xff))
        return sb.toString()
    }

    private fun openRead(uri: String, result: MethodChannel.Result) {
        try {
            val ins = contentResolver.openInputStream(Uri.parse(uri))
                ?: throw java.io.IOException("no stream")
            val id = nextReader.getAndIncrement()
            readers[id] = Reader(ins)
            result.success(id)
        } catch (e: SecurityException) {
            result.error("no_permission", "No permission to read the file", null)
        } catch (e: java.io.FileNotFoundException) {
            result.error("not_found", "File not found", null)
        } catch (e: Exception) {
            result.error("open_failed", e.javaClass.simpleName, null)
        }
    }

    /** Reads up to [max] bytes (fewer only at the end). Empty = end of file. */
    private fun readChunk(id: Int, max: Int, result: MethodChannel.Result) {
        val r = readers[id]
        if (r == null) {
            result.error("closed", "Reader closed", null)
            return
        }
        try {
            val buf = ByteArray(max.coerceIn(4096, 8 * 1024 * 1024))
            var n = 0
            while (n < buf.size) {
                val got = r.ins.read(buf, n, buf.size - n)
                if (got < 0) break
                n += got
            }
            r.digest.update(buf, 0, n)
            r.bytes += n
            result.success(if (n == buf.size) buf else buf.copyOf(n))
        } catch (e: Exception) {
            result.error("read_failed", e.javaClass.simpleName, null)
        }
    }

    /** 0.9.2: SHA-256 (hex) of a received temp file, natively. */
    private fun hashFile(path: String, result: MethodChannel.Result) {
        try {
            val md = java.security.MessageDigest.getInstance("SHA-256")
            val buf = ByteArray(1 shl 20)
            FileInputStream(File(path)).use { ins ->
                while (true) {
                    val n = ins.read(buf)
                    if (n < 0) break
                    md.update(buf, 0, n)
                }
            }
            result.success(hex(md.digest()))
        } catch (e: Exception) {
            result.error("hash_failed", e.javaClass.simpleName, null)
        }
    }

    /**
     * 0.10.2: keep Wi-Fi out of power save and the CPU awake while a
     * transfer or Speed test runs. Below Android 14: WIFI_MODE_FULL_HIGH_PERF.
     * Android 14+: HIGH_PERF no longer exists (the system turns it into
     * LOW_LATENCY anyway), so LOW_LATENCY is asked for directly; Android
     * applies it only while the app is in front with the screen on, and only
     * to the router connection. (0.9.2 took no lock at all on Android 14+.)
     */
    private fun setAwake(reason: String, on: Boolean): String {
        val any = synchronized(awakeReasons) {
            if (on) awakeReasons.add(reason) else awakeReasons.remove(reason)
            awakeReasons.isNotEmpty()
        }
        setWifiLock(any)
        setWakeLock(any)
        return awakeNote()
    }

    private fun awakeNote(): String {
        val w = wifiLock?.isHeld == true
        val mode = if (Build.VERSION.SDK_INT >= 34) "low-latency" else "high-perf"
        return listOf(
            if (w) "Wi-Fi lock $mode" else "no Wi-Fi lock",
            if (wakeLock?.isHeld == true) "CPU wake lock" else "no wake lock",
        ).joinToString(", ")
    }

    @Suppress("DEPRECATION")
    private fun setWifiLock(on: Boolean) {
        try {
            if (on) {
                if (wifiLock?.isHeld == true) return
                val wifi = applicationContext.getSystemService(WIFI_SERVICE) as WifiManager
                val mode = if (Build.VERSION.SDK_INT >= 34) WifiManager.WIFI_MODE_FULL_LOW_LATENCY
                    else WifiManager.WIFI_MODE_FULL_HIGH_PERF
                wifiLock = wifi.createWifiLock(mode, "isekai-drop-transfer").apply {
                    setReferenceCounted(false)
                    acquire()
                }
            } else {
                wifiLock?.let { if (it.isHeld) it.release() }
                wifiLock = null
            }
        } catch (_: Exception) {
        }
    }

    private fun setWakeLock(on: Boolean) {
        try {
            if (on) {
                if (wakeLock?.isHeld == true) return
                val pm = getSystemService(POWER_SERVICE) as android.os.PowerManager
                wakeLock = pm.newWakeLock(android.os.PowerManager.PARTIAL_WAKE_LOCK, "isekaidrop:transfer").apply {
                    setReferenceCounted(false)
                    // Safety net: never held longer than 2 hours at a time.
                    acquire(2 * 60 * 60 * 1000L)
                }
            } else {
                wakeLock?.let { if (it.isHeld) it.release() }
                wakeLock = null
            }
        } catch (_: Exception) {
        }
    }

    private fun exportToDownloads(path: String, name: String, sub: String, result: MethodChannel.Result) {
        io.execute {
            val src = File(path)
            try {
                val where: String
                if (Build.VERSION.SDK_INT >= 29) {
                    val values = ContentValues().apply {
                        put(MediaStore.Downloads.DISPLAY_NAME, name)
                        put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/Isekai Drop" + (if (sub.isEmpty()) "" else "/$sub"))
                        put(MediaStore.Downloads.IS_PENDING, 1)
                    }
                    val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                        ?: throw IllegalStateException("insert failed")
                    try {
                        contentResolver.openOutputStream(uri)!!.use { out ->
                            FileInputStream(src).use { it.copyTo(out, 1 shl 20) }
                        }
                        values.clear()
                        values.put(MediaStore.Downloads.IS_PENDING, 0)
                        contentResolver.update(uri, values, null, null)
                    } catch (e: Exception) {
                        contentResolver.delete(uri, null, null)
                        throw e
                    }
                    where = "Downloads/Isekai Drop/" + (if (sub.isEmpty()) "" else "$sub/") + name
                } else {
                    val base = legacyBase()
                    val dir = if (sub.isEmpty()) base else File(base, sub)
                    // C6: compare with a separator, so "Isekai Drop2" is not
                    // taken as inside "Isekai Drop".
                    val basePath = base.canonicalPath
                    val dirPath = dir.canonicalPath
                    if (dirPath != basePath && !dirPath.startsWith(basePath + File.separator)) {
                        throw SecurityException("unsafe path")
                    }
                    dir.mkdirs()
                    var target = File(dir, name)
                    var i = 1
                    val dot = name.lastIndexOf('.')
                    while (!target.createNewFile()) {
                        val n = if (dot > 0) name.substring(0, dot) + " ($i)" + name.substring(dot) else "$name ($i)"
                        target = File(dir, n)
                        i++
                    }
                    FileInputStream(src).use { input -> target.outputStream().use { input.copyTo(it, 1 shl 20) } }
                    android.media.MediaScannerConnection.scanFile(this, arrayOf(target.absolutePath), null, null)
                    where = target.absolutePath
                }
                src.delete()
                runOnUiThread { result.success(where) }
            } catch (e: Exception) {
                src.delete()
                runOnUiThread { result.error("save_failed", "Could not save file", null) }
            }
        }
    }

    /** 0.10.1 Speed test: how fast a file can be written where received files
     *  are saved (MediaStore Downloads), with the same 1 MiB pieces the save
     *  copy uses. Writes zeros only and deletes the test file at once. */
    private fun speedWriteDownloads(bytes: Long, limitMs: Long, result: MethodChannel.Result) {
        io.execute {
            var uri: android.net.Uri? = null
            var legacy: File? = null
            try {
                val buf = ByteArray(1 shl 20)
                val out: java.io.OutputStream
                if (Build.VERSION.SDK_INT >= 29) {
                    val values = ContentValues().apply {
                        put(MediaStore.Downloads.DISPLAY_NAME, "isekai-speed-test.tmp")
                        put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/Isekai Drop")
                        put(MediaStore.Downloads.IS_PENDING, 1)
                    }
                    uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                        ?: throw IllegalStateException("insert failed")
                    out = contentResolver.openOutputStream(uri)!!
                } else {
                    val f = File(legacyBase(), ".isekai-speed-test.tmp")
                    f.parentFile?.mkdirs()
                    legacy = f
                    out = f.outputStream()
                }
                val t0 = System.nanoTime()
                val deadline = t0 + limitMs * 1_000_000L
                var n = 0L
                out.use {
                    while (n < bytes && System.nanoTime() < deadline) {
                        val k = minOf(buf.size.toLong(), bytes - n).toInt()
                        it.write(buf, 0, k)
                        n += k
                    }
                    it.flush()
                }
                val micros = (System.nanoTime() - t0) / 1000
                runOnUiThread { result.success(mapOf("bytes" to n, "micros" to micros)) }
            } catch (e: Exception) {
                runOnUiThread { result.error("speed_write_failed", e.javaClass.simpleName, null) }
            } finally {
                try { uri?.let { contentResolver.delete(it, null, null) } } catch (_: Exception) {}
                try { legacy?.delete() } catch (_: Exception) {}
            }
        }
    }

    // ------------------------------------------------------------ folders

    private fun pickFolder(result: MethodChannel.Result) {
        if (pendingFolder != null) {
            result.error("busy", "Picker already open", null)
            return
        }
        pendingFolder = result
        try {
            folderLauncher.launch(
                Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
                ),
            )
        } catch (e: Exception) {
            pendingFolder = null
            result.error("picker_failed", e.javaClass.simpleName, null)
        }
    }

    private fun onFolderResult(r: ActivityResult) {
        val result = pendingFolder
        pendingFolder = null
        val tree = r.data?.data
        if (r.resultCode != Activity.RESULT_OK || tree == null) {
            result?.success(null)
            return
        }
        keepAccess(tree)
        io.execute {
            try {
                val out = mutableListOf<Map<String, Any?>>()
                val rootId = DocumentsContract.getTreeDocumentId(tree)
                var rootName = "Folder"
                contentResolver.query(
                    DocumentsContract.buildDocumentUriUsingTree(tree, rootId),
                    arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null,
                )?.use { c -> if (c.moveToFirst() && !c.isNull(0)) rootName = c.getString(0) }
                val skips = Skips()
                walk(tree, rootId, rootName, out, 0, skips)
                // C3: counts of what could not be added (shown to the user).
                val picked = mapOf(
                    "name" to rootName, "files" to out,
                    "skippedDeep" to skips.deep, "skippedMany" to skips.many,
                )
                runOnUiThread {
                    if (result != null) result.success(picked) else lostPick = mapOf("folder" to picked)
                }
            } catch (e: Exception) {
                runOnUiThread { result?.error("folder_failed", "Could not read folder", null) }
            }
        }
    }

    /** C3: folders deeper than 32 levels, files over the 20000 limit. */
    private class Skips { var deep = 0; var many = 0 }

    private fun walk(
        tree: Uri, docId: String, rel: String, out: MutableList<Map<String, Any?>>,
        depth: Int, skips: Skips,
    ) {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, docId)
        val cols = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
        )
        contentResolver.query(children, cols, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val id = c.getString(0) ?: continue
                val name = c.getString(1) ?: "file"
                val mime = c.getString(2) ?: ""
                if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                    if (depth + 1 > 32) skips.deep++
                    else walk(tree, id, "$rel/$name", out, depth + 1, skips)
                } else if (out.size >= 20000) {
                    skips.many++
                } else {
                    val size = if (c.isNull(3)) -1L else c.getLong(3)
                    out.add(mapOf(
                        "uri" to DocumentsContract.buildDocumentUriUsingTree(tree, id).toString(),
                        "name" to name,
                        "rel" to "$rel/$name",
                        "size" to size,
                    ))
                }
            }
        }
    }

    /** True if this app already saved something under Downloads/Isekai Drop/<name>. */
    private fun folderExists(name: String, result: MethodChannel.Result) {
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                val prefix = Environment.DIRECTORY_DOWNLOADS + "/Isekai Drop/" + name + "/"
                contentResolver.query(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    arrayOf(MediaStore.Downloads._ID),
                    MediaStore.Downloads.RELATIVE_PATH + " LIKE ?",
                    arrayOf(prefix.replace("%", "\\%").replace("_", "\\_") + "%"),
                    null,
                ).use { c -> result.success((c?.count ?: 0) > 0) }
            } else {
                val dir = File(legacyBase(), name)
                result.success(dir.exists())
            }
        } catch (e: Exception) {
            result.success(false)
        }
    }

    // ------------------------------------------------------ diagnostics

    /** Connection type and Wi-Fi link speed. No network name, no addresses. */
    private fun networkInfo(): Map<String, Any?> {
        val out = mutableMapOf<String, Any?>("transport" to "none", "hotspotByApp" to false)
        try {
            val cm = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
            val caps = cm.getNetworkCapabilities(cm.activeNetwork)
            if (caps != null) {
                out["transport"] = when {
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
                    else -> "other"
                }
            }
            val info: WifiInfo? = if (Build.VERSION.SDK_INT >= 31) {
                caps?.transportInfo as? WifiInfo
            } else {
                @Suppress("DEPRECATION")
                (applicationContext.getSystemService(WIFI_SERVICE) as WifiManager).connectionInfo
            }
            if (info != null && info.linkSpeed > 0) {
                out["linkMbps"] = info.linkSpeed
                out["frequencyMhz"] = info.frequency
                // 0.10.1: send/receive link speeds (Android 10+).
                if (Build.VERSION.SDK_INT >= 29) {
                    if (info.txLinkSpeedMbps > 0) out["txMbps"] = info.txLinkSpeedMbps
                    if (info.rxLinkSpeedMbps > 0) out["rxMbps"] = info.rxLinkSpeedMbps
                }
            }
        } catch (_: Exception) {
        }
        return out
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == DirectLinks.PERMISSION_REQUEST) {
            direct?.onPermissionResult()
            return
        }
        if (requestCode == notifyRequest) {
            val r = pendingNotify ?: return
            pendingNotify = null
            r.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            return
        }
        if (requestCode == legacyRequest) {
            val r = pendingLegacy ?: return
            pendingLegacy = null
            r.success(legacyGranted())
        }
    }

    // ------------------------------------------- Bonjour (NSD) for iPhones

    private val nsdType = "_isekaidrop._tcp."

    /** Tells Dart what NSD did (for Diagnostics). [code] is the NsdManager
     *  error code, or 0. Never includes names or addresses. */
    private fun nsdEvent(what: String, code: Int = 0) {
        runOnUiThread {
            try {
                channel?.invokeMethod("bonjourEvent", mapOf("what" to what, "code" to code))
            } catch (_: Exception) {
            }
        }
    }

    private fun nsdStart(name: String, port: Int, txt: Map<String, String>, advertise: Boolean = true) {
        val nsd = getSystemService(NSD_SERVICE) as NsdManager
        nsdStop()
        val info = NsdServiceInfo().apply {
            serviceName = name.take(60)
            serviceType = nsdType
            setPort(port)
            for ((k, v) in txt) setAttribute(k, v)
        }
        val reg = object : NsdManager.RegistrationListener {
            override fun onServiceRegistered(i: NsdServiceInfo) { nsdEvent("registered") }
            override fun onRegistrationFailed(i: NsdServiceInfo, e: Int) { nsdEvent("register_failed", e) }
            override fun onServiceUnregistered(i: NsdServiceInfo) {}
            override fun onUnregistrationFailed(i: NsdServiceInfo, e: Int) {}
        }
        val disc = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(t: String) { nsdEvent("discovery_started") }
            override fun onDiscoveryStopped(t: String) {}
            override fun onStartDiscoveryFailed(t: String, e: Int) { nsdEvent("discovery_failed", e) }
            override fun onStopDiscoveryFailed(t: String, e: Int) {}
            override fun onServiceLost(i: NsdServiceInfo) {}
            override fun onServiceFound(i: NsdServiceInfo) {
                nsdEvent("found")
                runOnUiThread {
                    resolveQueue.addLast(i)
                    resolveNext()
                }
            }
        }
        try {
            // Audit #8: "Visible" off stops only advertising; browsing continues.
            if (advertise) {
                nsd.registerService(info, NsdManager.PROTOCOL_DNS_SD, reg)
                nsdReg = reg
            }
            nsd.discoverServices(nsdType, NsdManager.PROTOCOL_DNS_SD, disc)
            nsdDisc = disc
        } catch (_: Exception) {
            nsdEvent("start_exception")
        }
    }

    /** Android resolves one service at a time, so resolves are queued. */
    private fun resolveNext() {
        if (resolving) return
        val next = resolveQueue.removeFirstOrNull() ?: return
        resolving = true
        val nsd = getSystemService(NSD_SERVICE) as NsdManager
        try {
            @Suppress("DEPRECATION")
            nsd.resolveService(next, object : NsdManager.ResolveListener {
                override fun onResolveFailed(i: NsdServiceInfo, e: Int) {
                    nsdEvent("resolve_failed", e)
                    runOnUiThread {
                        resolving = false
                        resolveNext()
                    }
                }

                override fun onServiceResolved(i: NsdServiceInfo) {
                    @Suppress("DEPRECATION")
                    val host = i.host
                    val txt = i.attributes.mapValues { (_, v) -> v?.let { String(it, Charsets.UTF_8) } ?: "" }
                    nsdEvent(if (host is Inet4Address) "resolved" else "resolved_not_ipv4")
                    runOnUiThread {
                        resolving = false
                        if (host is Inet4Address) {
                            channel?.invokeMethod("bonjourFound", mapOf(
                                "name" to i.serviceName,
                                "host" to host.hostAddress,
                                "port" to i.port,
                                "txt" to txt,
                            ))
                        }
                        resolveNext()
                    }
                }
            })
        } catch (_: Exception) {
            resolving = false
            nsdEvent("resolve_exception")
        }
    }

    private fun nsdStop() {
        val nsd = getSystemService(NSD_SERVICE) as NsdManager
        try { nsdReg?.let { nsd.unregisterService(it) } } catch (_: Exception) {}
        try { nsdDisc?.let { nsd.stopServiceDiscovery(it) } } catch (_: Exception) {}
        nsdReg = null
        nsdDisc = null
    }
}
