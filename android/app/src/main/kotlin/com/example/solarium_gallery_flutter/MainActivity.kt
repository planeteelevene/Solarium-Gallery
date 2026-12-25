package com.example.solarium_gallery_flutter

import android.Manifest
import android.app.PictureInPictureParams
import android.app.PendingIntent
import android.app.RemoteAction
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.os.CancellationSignal
import android.provider.MediaStore
import android.util.Size
import android.media.MediaScannerConnection
import android.media.AudioManager
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Environment
import android.util.Rational
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.io.ByteArrayOutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import kotlin.math.roundToInt

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val CHANNEL = "solarium/device_storage"
        private const val MEDIA_SESSION_CHANNEL = "solarium/media_session"
        private const val REQ_NOTIFICATIONS = 4102
        private const val REQ_FONT_FILE = 4103
        const val ACTION_PIP_PLAY_PAUSE = "com.example.solarium_gallery_flutter.PIP_PLAY_PAUSE"
        const val ACTION_PIP_AUDIO = "com.example.solarium_gallery_flutter.PIP_AUDIO"
        const val ACTION_MEDIA_STOP = "com.example.solarium_gallery_flutter.MEDIA_STOP"
        const val ACTION_MEDIA_NEXT = SolariumMediaService.ACTION_NEXT
        const val ACTION_MEDIA_PREVIOUS = SolariumMediaService.ACTION_PREVIOUS
        const val ACTION_MEDIA_SEEK = SolariumMediaService.ACTION_SEEK
        const val ACTION_MEDIA_PLAY = SolariumMediaService.ACTION_PLAY
        const val ACTION_MEDIA_PAUSE = SolariumMediaService.ACTION_PAUSE
        const val ACTION_MEDIA_PLAY_PAUSE = SolariumMediaService.ACTION_PLAY_PAUSE
        const val EXTRA_OPEN_ACTIVE_MEDIA = "open_active_media"
        var current: MainActivity? = null
    }

    private var pendingNotificationResult: MethodChannel.Result? = null
    private var pendingFontResult: MethodChannel.Result? = null
    private var flutterChannel: MethodChannel? = null
    private var mediaSessionChannel: MethodChannel? = null
    private var pendingOpenActiveMedia = false
    private val thumbExecutor = Executors.newFixedThreadPool(12)
    private val activeThumbSignals = ConcurrentHashMap<String, CancellationSignal>()
    private val resolvedAssetPathCache = ConcurrentHashMap<String, String>()
    private val frameExecutor = java.util.concurrent.Executors.newFixedThreadPool(2)
    private val smartEnhanceEffects = ConcurrentHashMap<Long, SmartEnhanceGlEffect>()

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        current = this
        pendingOpenActiveMedia = intent?.getBooleanExtra(EXTRA_OPEN_ACTIVE_MEDIA, false) == true
        requestHighestRefreshMode()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getBooleanExtra(EXTRA_OPEN_ACTIVE_MEDIA, false)) {
            if (mediaSessionChannel == null) {
                pendingOpenActiveMedia = true
            } else {
                forwardMediaSessionAction("onOpenViewer")
            }
        }
    }

    override fun onDestroy() {
        if (current === this) current = null
        super.onDestroy()
    }

    private fun requestHighestRefreshMode() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val display = windowManager.defaultDisplay
        val highestMode = display.supportedModes.maxByOrNull { it.refreshRate }
            ?: return
        if (highestMode.refreshRate < 90f) return
        val attributes = window.attributes
        attributes.preferredDisplayModeId = highestMode.modeId
        window.attributes = attributes
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        mediaSessionChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MEDIA_SESSION_CHANNEL,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "updatePlaybackState" -> {
                        val intent = Intent(this, SolariumMediaService::class.java).apply {
                            putExtra(SolariumMediaService.EXTRA_TITLE, call.argument<String>("title"))
                            putExtra(SolariumMediaService.EXTRA_ARTIST, call.argument<String>("artist"))
                            putExtra(SolariumMediaService.EXTRA_DURATION_MS, call.argument<Number>("durationMs")?.toLong() ?: 0L)
                            putExtra(SolariumMediaService.EXTRA_POSITION_MS, call.argument<Number>("positionMs")?.toLong() ?: 0L)
                            putExtra(SolariumMediaService.EXTRA_PLAYING, call.argument<Boolean>("playing") ?: false)
                            putExtra(SolariumMediaService.EXTRA_SPEED, (call.argument<Number>("speed")?.toFloat() ?: 0f))
                            putExtra(SolariumMediaService.EXTRA_ARTWORK, call.argument<ByteArray>("artwork"))
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            ContextCompat.startForegroundService(this, intent)
                        } else {
                            startService(intent)
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        if (pendingOpenActiveMedia) {
            pendingOpenActiveMedia = false
            Handler(Looper.getMainLooper()).post {
                forwardMediaSessionAction("onOpenViewer")
            }
        }
        flutterChannel!!
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "checkPermissions" -> {
                        result.success(getPermissionSnapshot())
                    }
                    "getDynamicPaletteColors" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            try {
                                val accent = ContextCompat.getColor(this, android.R.color.system_accent1_500)
                                val neutralDark = ContextCompat.getColor(this, android.R.color.system_neutral1_900)
                                val neutralMid = ContextCompat.getColor(this, android.R.color.system_neutral2_800)
                                val neutralLight = ContextCompat.getColor(this, android.R.color.system_neutral1_50)
                                result.success(
                                    mapOf(
                                        "available" to true,
                                        "accent" to accent,
                                        "neutralDark" to neutralDark,
                                        "neutralMid" to neutralMid,
                                        "neutralLight" to neutralLight
                                    )
                                )
                            } catch (_: Exception) {
                                result.success(mapOf("available" to false))
                            }
                        } else {
                            result.success(mapOf("available" to false))
                        }
                    }
                    "authenticateBiometric" -> {
                        val title = call.argument<String>("title") ?: "Unlock Vault"
                        val subtitle = call.argument<String>("subtitle")
                            ?: "Use your fingerprint or device credential to unlock"
                        authenticateWithBiometricPrompt(title, subtitle, result)
                    }
                    "getThumbCacheDir" -> {
                        val dir = File(cacheDir, "solarium_thumbs").apply { if (!exists()) mkdirs() }
                        result.success(dir.absolutePath)
                    }
                    "clearThumbCacheDir" -> {
                        thumbExecutor.execute {
                            File(cacheDir, "solarium_thumbs").deleteRecursively()
                        }
                        result.success(true)
                    }
                    "rescanGifFolders" -> {
                        thumbExecutor.execute {
                            var scannedCount = 0
                            var skippedCount = 0
                            try {
                                val root = Environment.getExternalStorageDirectory()
                                if (root != null) {
                                    val candidateDirs = listOf(
                                        File(root, "Download"),
                                        File(root, "Downloads"),
                                        File(root, "Pictures"),
                                        File(root, "DCIM"),
                                    )
                                    val gifPaths = LinkedHashMap<String, String>()
                                    val supportedExt = mapOf(
                                        "gif" to "image/gif",
                                        "webp" to "image/webp",
                                        "apng" to "image/apng",
                                        "avif" to "image/avif",
                                        "heic" to "image/heic",
                                        "heif" to "image/heif",
                                        "jxl" to "image/jxl",
                                        "dng" to "image/x-adobe-dng",
                                        "raw" to "image/x-raw",
                                        "cr2" to "image/x-canon-cr2",
                                        "cr3" to "image/x-canon-cr3",
                                        "nef" to "image/x-nikon-nef",
                                        "arw" to "image/x-sony-arw",
                                        "orf" to "image/x-olympus-orf",
                                        "rw2" to "image/x-panasonic-rw2",
                                        "raf" to "image/x-fuji-raf",
                                    )
                                    fun collectGifs(dir: File, depth: Int) {
                                        if (depth > 2 || !dir.exists() || !dir.isDirectory) return
                                        val name = dir.name
                                        if (name.startsWith(".") || name.equals("thumbnails", true)) return
                                        val children = dir.listFiles() ?: return
                                        for (f in children) {
                                            if (f.isDirectory) {
                                                collectGifs(f, depth + 1)
                                            } else if (f.isFile) {
                                                val mime = supportedExt[f.extension.lowercase()]
                                                if (mime != null) {
                                                    if (f.length() > 0L) {
                                                        gifPaths[f.absolutePath] = mime
                                                    } else {
                                                        skippedCount++
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    for (dir in candidateDirs) {
                                        collectGifs(dir, 0)
                                    }
                                    if (gifPaths.isNotEmpty()) {
                                        val paths = gifPaths.keys.toTypedArray()
                                        val mimes = gifPaths.values.toTypedArray()
                                        val latch = java.util.concurrent.CountDownLatch(paths.size)
                                        MediaScannerConnection.scanFile(
                                            this,
                                            paths,
                                            mimes
                                        ) { _, uri ->
                                            if (uri != null) scannedCount++ else skippedCount++
                                            latch.countDown()
                                        }
                                        latch.await(1200L, java.util.concurrent.TimeUnit.MILLISECONDS)
                                    }
                                }
                            } catch (e: Exception) {
                                android.util.Log.d("SolariumGIF", "rescanGifFolders error: ${e.message}")
                            }
                            android.util.Log.d("SolariumGIF", "rescanGifFolders done: scanned=$scannedCount skipped=$skippedCount")
                            Handler(Looper.getMainLooper()).post {
                                result.success(mapOf("scanned" to scannedCount, "skipped" to skippedCount))
                            }
                        }
                    }
                    "cancelFastThumbnail" -> {
                        val key = call.argument<String>("key")
                        if (key != null) {
                            activeThumbSignals.remove(key)?.cancel()
                        }
                        result.success(true)
                    }
                                        "resolveAssetPathsBatch" -> {
                        val items = call.argument<List<Map<String, Any>>>("items") ?: emptyList()
                        thumbExecutor.execute {
                            val resolved = HashMap<String, String>(items.size)
                            for (item in items) {
                                val id = item["id"]?.toString() ?: continue
                                val isVideo = item["isVideo"] as? Boolean ?: false
                                val path = resolveMediaStoreFilePath(id, isVideo)
                                if (path != null) {
                                    resolved[id] = path
                                }
                            }
                            runOnUiThread { result.success(resolved) }
                        }
                    }
                    "resolveAssetPath" -> {
                        val id = call.argument<String>("id")
                        val isVideo = call.argument<Boolean>("isVideo") ?: false
                        if (id.isNullOrEmpty()) {
                            result.success(null)
                        } else {
                            val cached = resolvedAssetPathCache[id]
                            if (cached != null) {
                                result.success(cached)
                            } else {
                                thumbExecutor.execute {
                                    val path = resolveMediaStoreFilePath(id, isVideo)
                                    runOnUiThread { result.success(path) }
                                }
                            }
                        }
                    }
                    "warmFastThumbnails" -> {
                        val items = call.argument<List<Map<String, Any>>>("items") ?: emptyList()
                        val dir = File(cacheDir, "solarium_thumbs").apply { if (!exists()) mkdirs() }
                        for (item in items) {
                            val id = item["id"]?.toString() ?: continue
                            val isVideo = item["isVideo"] as? Boolean ?: false
                            val width = ((item["width"] as? Number)?.toInt() ?: 160).coerceIn(64, 512)
                            val key = item["key"]?.toString() ?: "${id}_${width}x${width}"
                            val outFile = File(dir, "$key.jpg")
                            if (!outFile.exists() || outFile.length() == 0L) {
                                thumbExecutor.execute {
                                    generateNativeThumbnail(id, isVideo, width, width, key, outFile)
                                }
                            }
                        }
                        result.success(true)
                    }
                    "getFastThumbnail" -> {
                        val id = call.argument<String>("id")
                        val isVideo = call.argument<Boolean>("isVideo") ?: false
                        val width = (call.argument<Int>("width") ?: 160).coerceIn(64, 512)
                        val height = (call.argument<Int>("height") ?: width).coerceIn(64, 512)
                        val key = call.argument<String>("key") ?: "${id}_${width}x${height}"
                        if (id.isNullOrEmpty()) {
                            result.success(null)
                        } else {
                            val dir = File(cacheDir, "solarium_thumbs").apply { if (!exists()) mkdirs() }
                            val outFile = File(dir, "$key.jpg")
                            if (outFile.exists() && outFile.length() > 0L) {
                                result.success(outFile.absolutePath)
                            } else {
                                thumbExecutor.execute {
                                    val path = generateNativeThumbnail(id, isVideo, width, height, key, outFile)
                                    runOnUiThread { result.success(path) }
                                }
                            }
                        }
                    }
                    "requestNotificationPermission" -> {
                        requestNotificationPermission(result)
                    }
                    "pickFontFile" -> {
                        pendingFontResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "font/*"
                            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf(
                                "font/ttf",
                                "font/otf",
                                "application/x-font-ttf",
                                "application/vnd.ms-opentype"
                            ))
                        }
                        startActivityForResult(intent, REQ_FONT_FILE)
                    }
                    "canManageMedia" -> {
                        result.success(canManageMediaAccess())
                    }
                    "requestManageMedia" -> {
                        openManageMediaSettings()
                        result.success(true)
                    }
                    "openAllFilesAccessSettings" -> {
                        openAllFilesAccessSettings()
                        result.success(true)
                    }
                    "discoverDirectories" -> {
                        Thread {
                            val dirs = discoverMediaDirectories()
                            runOnUiThread { result.success(dirs) }
                        }.start()
                    }
                    "deletePathsDirectly" -> {
                        val paths = call.argument<List<String>>("paths") ?: emptyList()
                        val items = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
                        Thread {
                            val deletedCount = deleteMediaDirectly(items, paths)
                            runOnUiThread { result.success(deletedCount) }
                        }.start()
                    }
                    "setMediaTrashedDirectly" -> {
                        val items = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
                        val trashed = call.argument<Boolean>("trashed") ?: true
                        Thread {
                            val updatedCount = setMediaTrashedDirectly(items, trashed)
                            runOnUiThread { result.success(updatedCount) }
                        }.start()
                    }
                    "copyPathsDirectly" -> {
                        val items = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
                        val targetDir = call.argument<String>("targetDir") ?: ""
                        Thread {
                            val copiedPaths = copyPathsDirectly(items, targetDir)
                            runOnUiThread { result.success(copiedPaths) }
                        }.start()
                    }
                    "movePathsDirectly" -> {
                        val items = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
                        val targetDir = call.argument<String>("targetDir") ?: ""
                        Thread {
                            val movedCount = movePathsDirectly(items, targetDir)
                            runOnUiThread { result.success(movedCount) }
                        }.start()
                    }
                    "renameMediaFile" -> {
                        val id = call.argument<String>("id")
                        val isVideo = call.argument<Boolean>("isVideo") ?: false
                        val oldPath = call.argument<String>("oldPath")
                        val newFileName = call.argument<String>("newFileName") ?: ""
                        Thread {
                            val ok = renameMediaFile(id, isVideo, oldPath, newFileName)
                            runOnUiThread { result.success(ok) }
                        }.start()
                    }
                    "shareFiles" -> {
                        val paths = call.argument<List<String>>("paths") ?: emptyList()
                        shareFiles(paths)
                        result.success(true)
                    }
                    "openWithExternal" -> {
                        val path = call.argument<String>("path")
                        result.success(openWithExternal(path))
                    }
                    "useAs" -> {
                        val path = call.argument<String>("path")
                        result.success(useAs(path))
                    }
                    "enterPictureInPicture" -> {
                        enterPictureInPicture(
                            call.argument<Int>("width"),
                            call.argument<Int>("height"),
                            call.argument<Boolean>("isPlaying") ?: true
                        )
                        result.success(true)
                    }
                    "updatePipPlaybackState" -> {
                        updatePipActions(call.argument<Boolean>("isPlaying") ?: false)
                        result.success(true)
                    }
                    "setScreenOrientation" -> {
                        val mode = call.argument<String>("mode") ?: "unspecified"
                        runOnUiThread {
                            requestedOrientation = when (mode) {
                                // Enforce portrait unless the user triggers an explicit
                                // opt-in landscape action. Never auto-rotate via sensor.
                                "landscape_left" -> ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
                                "landscape_right" -> ActivityInfo.SCREEN_ORIENTATION_REVERSE_LANDSCAPE
                                "lock_current" -> ActivityInfo.SCREEN_ORIENTATION_LOCKED
                                else -> ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
                            }
                        }
                        result.success(true)
                    }
                    "setBackgroundPlayback" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        setBackgroundPlayback(enabled, call.argument<String>("title"))
                        result.success(true)
                    }
                    "extractVideoFrame" -> {
                        val path = call.argument<String>("path")
                        val timeUs = call.argument<Number>("timeUs")?.toLong() ?: 0L
                        val maxWidth = call.argument<Number>("maxWidth")?.toInt() ?: 320
                        val maxHeight = call.argument<Number>("maxHeight")?.toInt() ?: 320
                        val exact = call.argument<Boolean>("exact") ?: true
                        frameExecutor.execute {
                            val bytes = extractVideoFrame(path, timeUs, maxWidth, maxHeight, exact)
                            runOnUiThread { result.success(bytes) }
                        }
                    }
                    "releaseVideoFrameRetriever" -> {
                        frameExecutor.execute {
                            releasePreviewRetriever()
                            runOnUiThread { result.success(true) }
                        }
                    }
                    "attachVideoSmartEnhance" -> {
                        val playerId = call.argument<Number>("playerId")?.toLong()
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        if (playerId == null) {
                            result.success(false)
                        } else {
                            val ok = attachVideoSmartEnhance(flutterEngine, playerId, enabled)
                            result.success(ok)
                        }
                    }
                    "setVideoSmartEnhance" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        val playerId = call.argument<Number>("playerId")?.toLong()
                        if (playerId != null) {
                            smartEnhanceEffects[playerId]?.enabled = enabled
                        } else {
                            smartEnhanceEffects.values.forEach { it.enabled = enabled }
                        }
                        android.util.Log.i(
                            "SmartEnhance",
                            "setVideoSmartEnhance enabled=$enabled playerId=$playerId activeCount=${smartEnhanceEffects.size}"
                        )
                        result.success(true)
                    }
                    "detachVideoSmartEnhance" -> {
                        val playerId = call.argument<Number>("playerId")?.toLong()
                        if (playerId != null) {
                            smartEnhanceEffects.remove(playerId)
                        }
                        result.success(true)
                    }
                    "extractVideoMetadata" -> {
                        val path = call.argument<String>("path")
                        frameExecutor.execute {
                            val meta = extractVideoMetadata(path)
                            runOnUiThread { result.success(meta) }
                        }
                    }
                    "setScreenBrightness" -> {
                        val value = (call.argument<Double>("value") ?: 1.0).coerceIn(0.05, 1.0)
                        val attributes = window.attributes
                        attributes.screenBrightness = value.toFloat()
                        window.attributes = attributes
                        result.success(true)
                    }
                    "setMediaVolume" -> {
                        val value = (call.argument<Double>("value") ?: 1.0).coerceIn(0.0, 1.0)
                        val audio = getSystemService(AUDIO_SERVICE) as AudioManager
                        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        audio.setStreamVolume(AudioManager.STREAM_MUSIC, (max * value).roundToInt(), 0)
                        result.success(true)
                    }
                    "updateMediaDate" -> {
                        val path = call.argument<String>("path")
                        val timestamp = call.argument<Long>("timestamp") ?: 0L
                        result.success(updateMediaDate(path, timestamp))
                    }
                    "createFolder" -> {
                        val name = call.argument<String>("name")?.trim()
                        if (name.isNullOrEmpty() || name.contains("/") || name.contains("\\")) {
                            result.success(false)
                        } else {
                            val pictures = Environment
                                .getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
                            result.success(File(pictures, name).mkdirs() || File(pictures, name).isDirectory)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun enterPictureInPicture(width: Int?, height: Int?, isPlaying: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val safeWidth = width?.takeIf { it > 0 } ?: 16
        val safeHeight = height?.takeIf { it > 0 } ?: 9
        val params = PictureInPictureParams.Builder()
            .setAspectRatio(Rational(safeWidth, safeHeight))
            .setActions(buildPipActions(isPlaying))
            .build()
        enterPictureInPictureMode(params)
    }

    private fun buildPipActions(isPlaying: Boolean): ArrayList<RemoteAction> {
        val actions = arrayListOf<RemoteAction>()
        val audioIntent = PendingIntent.getBroadcast(
            this,
            7101,
            Intent(this, PiPActionReceiver::class.java).setAction(ACTION_PIP_AUDIO),
            PendingIntent.FLAG_UPDATE_CURRENT or pendingIntentImmutableFlag()
        )
        actions.add(
            RemoteAction(
                Icon.createWithResource(this, android.R.drawable.ic_lock_silent_mode),
                "Background audio",
                "Play audio in background",
                audioIntent
            )
        )
        val playPauseIntent = PendingIntent.getBroadcast(
            this,
            7102,
            Intent(this, PiPActionReceiver::class.java).setAction(ACTION_PIP_PLAY_PAUSE),
            PendingIntent.FLAG_UPDATE_CURRENT or pendingIntentImmutableFlag()
        )
        actions.add(
            RemoteAction(
                Icon.createWithResource(
                    this,
                    if (isPlaying) android.R.drawable.ic_media_pause
                    else android.R.drawable.ic_media_play
                ),
                if (isPlaying) "Pause" else "Play",
                if (isPlaying) "Pause video" else "Play video",
                playPauseIntent
            )
        )
        return actions
    }

    private fun pendingIntentImmutableFlag(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0

    fun handlePipAction(action: String?, position: Long? = null) {
        when (action) {
            ACTION_PIP_AUDIO -> {
                setBackgroundPlayback(true, "Video playback")
                moveTaskToBack(true)
                flutterChannel?.invokeMethod("nativePipAction", mapOf("action" to "background_audio"))
            }
            ACTION_PIP_PLAY_PAUSE -> {
                flutterChannel?.invokeMethod(
                    "nativePipAction",
                    mapOf("action" to "play_pause"),
                )
                forwardMediaSessionAction("onPlayPause", null)
            }
            ACTION_MEDIA_PLAY_PAUSE -> forwardMediaSessionAction("onPlayPause", null)
            ACTION_MEDIA_STOP -> {
                setBackgroundPlayback(false, null)
                flutterChannel?.invokeMethod("nativePipAction", mapOf("action" to "stop"))
            }
            ACTION_MEDIA_NEXT -> forwardMediaSessionAction("onNext")
            ACTION_MEDIA_PREVIOUS -> forwardMediaSessionAction("onPrevious")
            ACTION_MEDIA_SEEK -> forwardMediaSessionAction("onSeek", position)
            ACTION_MEDIA_PLAY -> forwardMediaSessionAction("onPlay", null)
            ACTION_MEDIA_PAUSE -> forwardMediaSessionAction("onPause", null)
        }
    }

    fun forwardMediaSessionAction(method: String, position: Long? = null) {
        val arguments = if (position == null) null else mapOf("positionMs" to position)
        Handler(Looper.getMainLooper()).post {
            mediaSessionChannel?.invokeMethod(method, arguments)
        }
    }

    private fun updatePipActions(isPlaying: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !isInPictureInPictureMode) return
        setPictureInPictureParams(
            PictureInPictureParams.Builder().setActions(buildPipActions(isPlaying)).build()
        )
    }

    private fun setBackgroundPlayback(enabled: Boolean, title: String?) {
        val intent = Intent(this, SolariumMediaService::class.java).apply {
            putExtra(SolariumMediaService.EXTRA_TITLE, title ?: "Video playback")
        }
        if (enabled) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                ContextCompat.startForegroundService(this, intent)
            } else {
                startService(intent)
            }
        } else {
            stopService(intent)
        }
    }

    @androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
    private fun attachVideoSmartEnhance(
        flutterEngine: FlutterEngine,
        playerId: Long,
        enabled: Boolean
    ): Boolean {
        // NOTE: Calling exoPlayer.stop()/setVideoEffects()/prepare() after
        // video_player_android has already bound SurfaceProducer causes
        // "ConsumerBase is abandoned" and blank video frames.
        // Return false so Flutter's zero-blink ColorFiltered pipeline handles
        // Smart Enhance cleanly without disturbing the decoded surface or audio.
        android.util.Log.i("SmartEnhance", "Native Media3 VideoEffects bypassed for playerId=$playerId (using zero-blink Flutter filter)")
        return false
    }

    private fun findFieldValueByType(target: Any, expectedType: Class<*>): Any? {
        var cls: Class<*>? = target.javaClass
        while (cls != null && cls != Any::class.java) {
            for (field in cls.declaredFields) {
                if (expectedType.isAssignableFrom(field.type)) {
                    field.isAccessible = true
                    val value = field.get(target)
                    if (value != null) return value
                }
            }
            cls = cls.superclass
        }
        return null
    }

    private var previewRetriever: MediaMetadataRetriever? = null
    private var previewRetrieverPath: String? = null
    private val previewRetrieverLock = Any()

    private fun releasePreviewRetriever() {
        synchronized(previewRetrieverLock) {
            try {
                previewRetriever?.release()
            } catch (_: Exception) {
            }
            previewRetriever = null
            previewRetrieverPath = null
        }
    }

    private fun extractVideoFrame(
        path: String?,
        timeUs: Long,
        maxWidth: Int = 320,
        maxHeight: Int = 320,
        exact: Boolean = true,
    ): ByteArray? {
        if (path.isNullOrBlank()) return null
        val clampedTimeUs = timeUs.coerceAtLeast(0L)
        val safeMaxW = maxWidth.coerceIn(96, 480)
        val safeMaxH = maxHeight.coerceIn(96, 480)
        val option = if (exact) {
            MediaMetadataRetriever.OPTION_CLOSEST
        } else {
            MediaMetadataRetriever.OPTION_CLOSEST_SYNC
        }
        synchronized(previewRetrieverLock) {
            return try {
                var retriever = previewRetriever
                if (retriever == null || previewRetrieverPath != path) {
                    try {
                        retriever?.release()
                    } catch (_: Exception) {
                    }
                    retriever = MediaMetadataRetriever()
                    retriever.setDataSource(path)
                    previewRetriever = retriever
                    previewRetrieverPath = path
                }
                val rawW = retriever.extractMetadata(
                    MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH,
                )?.toIntOrNull() ?: 0
                val rawH = retriever.extractMetadata(
                    MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT,
                )?.toIntOrNull() ?: 0
                val rotation = retriever.extractMetadata(
                    MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION,
                )?.toIntOrNull() ?: 0
                val dispW = if (rotation == 90 || rotation == 270) rawH else rawW
                val dispH = if (rotation == 90 || rotation == 270) rawW else rawH

                var bitmap: Bitmap? = null
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1 && dispW > 0 && dispH > 0) {
                    val scale = minOf(
                        safeMaxW.toFloat() / dispW,
                        safeMaxH.toFloat() / dispH,
                        1f,
                    )
                    val targetW = (dispW * scale).roundToInt().coerceAtLeast(1)
                    val targetH = (dispH * scale).roundToInt().coerceAtLeast(1)
                    bitmap = retriever.getScaledFrameAtTime(clampedTimeUs, option, targetW, targetH)
                        ?: retriever.getScaledFrameAtTime(
                            clampedTimeUs,
                            MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                            targetW,
                            targetH,
                        )
                }
                if (bitmap == null) {
                    val source = retriever.getFrameAtTime(clampedTimeUs, option)
                        ?: retriever.getFrameAtTime(
                            clampedTimeUs,
                            MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                        )
                        ?: return null
                    val scale = minOf(
                        safeMaxW.toFloat() / source.width,
                        safeMaxH.toFloat() / source.height,
                        1f,
                    )
                    val targetW = (source.width * scale).roundToInt().coerceAtLeast(1)
                    val targetH = (source.height * scale).roundToInt().coerceAtLeast(1)
                    bitmap = Bitmap.createScaledBitmap(source, targetW, targetH, true)
                    if (bitmap !== source) source.recycle()
                }
                val output = ByteArrayOutputStream()
                bitmap.compress(Bitmap.CompressFormat.JPEG, 82, output)
                bitmap.recycle()
                output.toByteArray()
            } catch (_: Exception) {
                releasePreviewRetriever()
                null
            }
        }
    }

    private fun extractVideoMetadata(path: String?): Map<String, Any?>? {
        if (path.isNullOrBlank()) return null
        val result = mutableMapOf<String, Any?>()
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(path)
            val width = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull()
            val height = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull()
            val rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            if (width != null && height != null) {
                if (rotation == 90 || rotation == 270) {
                    result["width"] = height
                    result["height"] = width
                } else {
                    result["width"] = width
                    result["height"] = height
                }
            }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()?.let {
                result["durationMs"] = it
            }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_MIMETYPE)?.let {
                result["mimeType"] = it
            }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_CAPTURE_FRAMERATE)?.toDoubleOrNull()?.let {
                if (it > 0.0) result["frameRate"] = it
            }
        } catch (_: Exception) {
            // Fall through to MediaExtractor for any missing fields.
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {}
        }

        if (result["frameRate"] == null || result["width"] == null || result["mimeType"] == null) {
            val extractor = MediaExtractor()
            try {
                extractor.setDataSource(path)
                for (i in 0 until extractor.trackCount) {
                    val format = extractor.getTrackFormat(i)
                    val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                    if (mime.startsWith("video/")) {
                        if (result["mimeType"] == null) {
                            result["mimeType"] = mime
                        }
                        if (result["frameRate"] == null && format.containsKey(MediaFormat.KEY_FRAME_RATE)) {
                            val fps = try {
                                format.getInteger(MediaFormat.KEY_FRAME_RATE).toDouble()
                            } catch (_: Exception) {
                                try {
                                    format.getFloat(MediaFormat.KEY_FRAME_RATE).toDouble()
                                } catch (_: Exception) {
                                    0.0
                                }
                            }
                            if (fps > 0.0) result["frameRate"] = fps
                        }
                        if (result["width"] == null && format.containsKey(MediaFormat.KEY_WIDTH)) {
                            result["width"] = format.getInteger(MediaFormat.KEY_WIDTH)
                        }
                        if (result["height"] == null && format.containsKey(MediaFormat.KEY_HEIGHT)) {
                            result["height"] = format.getInteger(MediaFormat.KEY_HEIGHT)
                        }
                        break
                    }
                }
            } catch (_: Exception) {
                // Return whatever metadata we already gathered.
            } finally {
                try {
                    extractor.release()
                } catch (_: Exception) {}
            }
        }

        return result
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: android.content.res.Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        flutterChannel?.invokeMethod(
            "pipModeChanged",
            mapOf("isInPictureInPictureMode" to isInPictureInPictureMode)
        )
    }

    private fun hasFullStorageAccess(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.WRITE_EXTERNAL_STORAGE
            ) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun canManageMediaAccess(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            MediaStore.canManageMedia(this)
        } else {
            hasFullStorageAccess()
        }
    }

    private fun getPermissionSnapshot(): Map<String, Boolean> {
        val fullStorage = hasFullStorageAccess()
        val manageMedia = canManageMediaAccess()

        val notifications = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }

        val mediaImages = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.READ_MEDIA_IMAGES
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.READ_EXTERNAL_STORAGE
            ) == PackageManager.PERMISSION_GRANTED
        }

        return mapOf(
            "fullStorageAccess" to fullStorage,
            "manageMedia" to manageMedia,
            "notifications" to notifications,
            "mediaImages" to mediaImages
        )
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        val granted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.POST_NOTIFICATIONS
        ) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            result.success(true)
            return
        }
        pendingNotificationResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQ_NOTIFICATIONS
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_NOTIFICATIONS) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingNotificationResult?.success(granted)
            pendingNotificationResult = null
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_FONT_FILE) return
        val result = pendingFontResult ?: return
        pendingFontResult = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        Thread {
            try {
                val displayName = queryDisplayName(uri) ?: "Uploaded font"
                val lower = displayName.lowercase()
                if (!lower.endsWith(".ttf") && !lower.endsWith(".otf")) {
                    runOnUiThread { result.error("INVALID_FONT", "Choose a .ttf or .otf file", null) }
                    return@Thread
                }
                val dir = File(filesDir, "fonts").apply { mkdirs() }
                val target = File(dir, "${System.currentTimeMillis()}_${displayName.replace(Regex("[^A-Za-z0-9._-]"), "_")}")
                contentResolver.openInputStream(uri).use { input ->
                    requireNotNull(input) { "Unable to read selected font" }
                    FileOutputStream(target).use { output -> input.copyTo(output) }
                }
                runOnUiThread {
                    result.success(mapOf("path" to target.absolutePath, "name" to displayName))
                }
            } catch (error: Exception) {
                runOnUiThread { result.error("FONT_IMPORT_FAILED", error.message, null) }
            }
        }.start()
    }

    private fun queryDisplayName(uri: Uri): String? {
        contentResolver.query(uri, arrayOf("_display_name"), null, null, null)
            ?.use { cursor ->
                if (cursor.moveToFirst()) return cursor.getString(0)
            }
        return uri.lastPathSegment?.substringAfterLast('/')
    }

    private fun openManageMediaSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                val intent = Intent(
                    Settings.ACTION_REQUEST_MANAGE_MEDIA,
                    Uri.parse("package:$packageName")
                )
                startActivity(intent)
                return
            } catch (_: Exception) {
            }
        }
        openAllFilesAccessSettings()
    }

    private fun openAllFilesAccessSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val intent = Intent(
                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                    Uri.parse("package:$packageName")
                )
                startActivity(intent)
                return
            } catch (_: Exception) {
            }
        }
        val fallback = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.parse("package:$packageName")
        )
        startActivity(fallback)
    }

    private fun discoverMediaDirectories(): List<Map<String, Any>> {
        val roots = linkedSetOf<File>()
        Environment.getExternalStorageDirectory()?.let { roots.add(it) }
        getExternalFilesDirs(null).forEach { extDir ->
            var cur = extDir
            while (cur?.parentFile != null) {
                if (cur.name == "Android") {
                    cur.parentFile?.let { roots.add(it) }
                    break
                }
                cur = cur.parentFile
            }
        }

        val mediaExtensions = setOf(
            "jpg", "jpeg", "png", "webp", "gif", "heic", "heif", "bmp", "avif",
            "mp4", "mov", "mkv", "webm", "avi", "3gp", "m4v"
        )
        val discovered = linkedMapOf<String, Map<String, Any>>()

        fun scan(dir: File, depth: Int) {
            // MediaStore is the authoritative source for normal albums; this
            // secondary scan is intentionally broad for custom folders,
            // hidden directories and removable-volume folders.
            if (depth > 32) return
            if (!dir.exists() || !dir.canRead()) return
            val name = dir.name
            if (name == "Android") return
            val children = dir.listFiles() ?: return
            var mediaCount = 0
            for (child in children) {
                if (child.isFile) {
                    val ext = child.extension.lowercase()
                    if (ext in mediaExtensions) {
                        mediaCount++
                    }
                } else if (child.isDirectory) {
                    scan(child, depth + 1)
                }
            }
            if (mediaCount > 0) {
                discovered[dir.absolutePath] = mapOf(
                    "name" to name.ifEmpty { "Storage" },
                    "path" to dir.absolutePath,
                    "mediaCount" to mediaCount
                )
            }
        }

        for (root in roots) {
            scan(root, 0)
        }
        return discovered.values.sortedByDescending { it["mediaCount"] as Int }
    }

    private fun includeTrashedArgs(): Bundle? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Bundle().apply {
                putInt(MediaStore.QUERY_ARG_MATCH_TRASHED, MediaStore.MATCH_INCLUDE)
            }
        } else {
            null
        }
    }

    private fun mediaStoreRowExists(numericId: Long, isVideo: Boolean): Boolean {
        val candidates = listOf(
            ContentUris.withAppendedId(
                if (isVideo) MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                numericId
            ),
            ContentUris.withAppendedId(MediaStore.Files.getContentUri("external"), numericId)
        )
        val args = includeTrashedArgs()
        for (uri in candidates) {
            val found = try {
                val cursor = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    contentResolver.query(uri, arrayOf(MediaStore.MediaColumns._ID), args, null)
                } else {
                    contentResolver.query(uri, arrayOf(MediaStore.MediaColumns._ID), null, null, null)
                }
                cursor?.use { it.moveToFirst() } ?: false
            } catch (_: Exception) {
                false
            }
            if (found) return true
        }
        return false
    }

    private fun deleteMediaDirectly(
        items: List<Map<String, Any?>>,
        paths: List<String>
    ): Int {
        val canManageMedia = canManageMediaAccess()
        val fullStorage = hasFullStorageAccess()
        if (!canManageMedia && !fullStorage) return 0

        var deleted = 0
        val deletedPaths = mutableListOf<String>()
        val handledPaths = mutableSetOf<String>()
        val trashedArgs = includeTrashedArgs()

        for (entry in items) {
            val id = entry["id"]?.toString()
            val isVideo = entry["isVideo"] as? Boolean ?: false
            val entryPath = entry["path"]?.toString()
            val numericId = id?.toLongOrNull()
            var entryDeleted = false

            if (canManageMedia && numericId != null) {
                val candidates = listOf(
                    ContentUris.withAppendedId(
                        if (isVideo) MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                        numericId
                    ),
                    ContentUris.withAppendedId(MediaStore.Files.getContentUri("external"), numericId)
                )
                for (uri in candidates) {
                    val rows = try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            contentResolver.delete(uri, trashedArgs)
                        } else {
                            contentResolver.delete(uri, null, null)
                        }
                    } catch (_: Exception) {
                        0
                    }
                    if (rows > 0) {
                        entryDeleted = true
                        break
                    }
                }
            }

            if (!entryDeleted && fullStorage) {
                val livePath = when {
                    !entryPath.isNullOrBlank() && File(entryPath).exists() -> entryPath
                    !id.isNullOrBlank() -> resolveMediaStoreFilePath(id, isVideo, includeTrashed = true)
                    else -> null
                }
                if (!livePath.isNullOrBlank()) {
                    val file = File(livePath)
                    if (file.exists() && file.delete()) {
                        entryDeleted = true
                        handledPaths.add(file.absolutePath)
                        deletedPaths.add(file.absolutePath)
                    }
                }
            }

            if (!entryDeleted && numericId != null && !mediaStoreRowExists(numericId, isVideo)) {
                val diskStillExists = !entryPath.isNullOrBlank() && File(entryPath).exists()
                if (!diskStillExists) {
                    entryDeleted = true
                }
            }

            if (entryDeleted) {
                deleted++
                if (id != null) resolvedAssetPathCache.remove(id)
                if (!entryPath.isNullOrBlank()) {
                    handledPaths.add(entryPath)
                    deletedPaths.add(entryPath)
                }
            }
        }

        if (fullStorage && paths.isNotEmpty()) {
            val extRoot = Environment.getExternalStorageDirectory()
            for (rawPath in paths) {
                if (rawPath.isBlank() || handledPaths.contains(rawPath)) continue
                val trimmed = rawPath.trim()
                val target = if (trimmed.startsWith("/")) {
                    File(trimmed)
                } else if (extRoot != null) {
                    File(extRoot, trimmed.trim('/'))
                } else {
                    continue
                }
                if (handledPaths.contains(target.absolutePath) || !target.exists()) continue
                val ok = if (target.isDirectory) {
                    target.deleteRecursively()
                } else {
                    target.delete()
                }
                if (ok) {
                    deleted++
                    deletedPaths.add(target.absolutePath)
                }
            }
        }

        if (deletedPaths.isNotEmpty()) {
            MediaScannerConnection.scanFile(
                this,
                deletedPaths.distinct().toTypedArray(),
                null,
                null
            )
        }
        return deleted
    }

    private fun authenticateWithBiometricPrompt(
        title: String,
        subtitle: String,
        result: MethodChannel.Result
    ) {
        runOnUiThread {
            try {
                val manager = BiometricManager.from(this)
                val canStrong = manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)
                val canWeak = manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_WEAK)
                val authenticators = when {
                    canStrong == BiometricManager.BIOMETRIC_SUCCESS ->
                        BiometricManager.Authenticators.BIOMETRIC_STRONG
                    canWeak == BiometricManager.BIOMETRIC_SUCCESS ->
                        BiometricManager.Authenticators.BIOMETRIC_WEAK
                    else -> {
                        val message = when (canStrong) {
                            BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED ->
                                "No fingerprint enrolled on this device. Use PIN instead."
                            BiometricManager.BIOMETRIC_ERROR_NO_HARDWARE ->
                                "No biometric hardware available. Use PIN instead."
                            BiometricManager.BIOMETRIC_ERROR_HW_UNAVAILABLE ->
                                "Biometric hardware is currently unavailable."
                            else -> "Biometric authentication is unavailable."
                        }
                        result.success(
                            mapOf(
                                "authenticated" to false,
                                "status" to "unavailable",
                                "code" to canStrong,
                                "message" to message
                            )
                        )
                        return@runOnUiThread
                    }
                }

                var replied = false
                fun replyOnce(payload: Map<String, Any?>) {
                    if (!replied) {
                        replied = true
                        result.success(payload)
                    }
                }

                val executor = ContextCompat.getMainExecutor(this)
                val prompt = BiometricPrompt(
                    this,
                    executor,
                    object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(
                            authResult: BiometricPrompt.AuthenticationResult
                        ) {
                            super.onAuthenticationSucceeded(authResult)
                            replyOnce(
                                mapOf(
                                    "authenticated" to true,
                                    "status" to "success"
                                )
                            )
                        }

                        override fun onAuthenticationError(
                            errorCode: Int,
                            errString: CharSequence
                        ) {
                            super.onAuthenticationError(errorCode, errString)
                            val status = when (errorCode) {
                                BiometricPrompt.ERROR_NEGATIVE_BUTTON -> "use_pin"
                                BiometricPrompt.ERROR_USER_CANCELED,
                                BiometricPrompt.ERROR_CANCELED -> "cancelled"
                                else -> "error"
                            }
                            replyOnce(
                                mapOf(
                                    "authenticated" to false,
                                    "status" to status,
                                    "code" to errorCode,
                                    "message" to errString.toString()
                                )
                            )
                        }

                        override fun onAuthenticationFailed() {
                            super.onAuthenticationFailed()
                            // Allow the system dialog to stay open for retries.
                        }
                    }
                )

                val promptInfo = BiometricPrompt.PromptInfo.Builder()
                    .setTitle(title)
                    .setSubtitle(subtitle)
                    .setAllowedAuthenticators(authenticators)
                    .setNegativeButtonText("Use PIN")
                    .build()
                prompt.authenticate(promptInfo)
            } catch (e: Exception) {
                result.success(
                    mapOf(
                        "authenticated" to false,
                        "status" to "error",
                        "message" to (e.message ?: "Biometric authentication failed.")
                    )
                )
            }
        }
    }

    private fun setMediaTrashedDirectly(
        items: List<Map<String, Any?>>,
        trashed: Boolean
    ): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            !MediaStore.canManageMedia(this) ||
            items.isEmpty()
        ) {
            return 0
        }
        var updated = 0
        val trashedArgs = includeTrashedArgs()
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.IS_TRASHED, if (trashed) 1 else 0)
        }
        for (entry in items) {
            val id = entry["id"]?.toString()
            val isVideo = entry["isVideo"] as? Boolean ?: false
            val numericId = id?.toLongOrNull() ?: continue
            val candidates = listOf(
                ContentUris.withAppendedId(
                    if (isVideo) MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                    numericId
                ),
                ContentUris.withAppendedId(MediaStore.Files.getContentUri("external"), numericId)
            )
            var rows = 0
            for (uri in candidates) {
                rows = try {
                    if (trashed) {
                        contentResolver.update(uri, values, null, null)
                    } else {
                        val direct = contentResolver.update(uri, values, null, null)
                        if (direct > 0) direct else contentResolver.update(uri, values, trashedArgs)
                    }
                } catch (_: android.app.RecoverableSecurityException) {
                    // Fall back to PhotoManager's OS consent prompt for scoped-storage items.
                    return updated
                } catch (_: SecurityException) {
                    return updated
                } catch (_: Exception) {
                    0
                }
                if (rows > 0) break
            }
            if (rows > 0) {
                updated++
                resolvedAssetPathCache.remove(id)
            }
        }
        return updated
    }

    private fun resolveTargetDirAndRelPath(rawTargetDir: String): Pair<File, String?>? {
        val trimmedTarget = rawTargetDir.trim()
        if (trimmedTarget.isEmpty()) return null
        val extRoot = Environment.getExternalStorageDirectory()
        val extRootPath = extRoot?.absolutePath?.trimEnd('/') ?: ""
        val targetDir = if (trimmedTarget.startsWith("/")) {
            File(trimmedTarget)
        } else {
            if (extRoot == null) return null
            val cleanRel = trimmedTarget.trim('/')
            if (cleanRel.isEmpty()) extRoot else File(extRoot, cleanRel)
        }
        val normalizedRelPath: String? = run {
            val rawRel = if (trimmedTarget.startsWith("/")) {
                if (extRootPath.isNotEmpty() && trimmedTarget.startsWith("$extRootPath/")) {
                    trimmedTarget.removePrefix("$extRootPath/").trim('/')
                } else {
                    null
                }
            } else {
                trimmedTarget.trim('/')
            }
            if (rawRel.isNullOrEmpty()) null else "$rawRel/"
        }
        if (!targetDir.exists()) {
            targetDir.mkdirs()
        }
        if (!targetDir.exists() || !targetDir.isDirectory) return null
        return Pair(targetDir, normalizedRelPath)
    }

    private fun uniqueDestinationFile(targetDir: File, preferredName: String): File {
        val cleanName = preferredName.ifBlank { "media_${System.currentTimeMillis()}" }
        var candidate = File(targetDir, cleanName)
        if (!candidate.exists()) return candidate
        val dot = cleanName.lastIndexOf('.')
        val stem = if (dot > 0) cleanName.substring(0, dot) else cleanName
        val ext = if (dot > 0) cleanName.substring(dot) else ""
        var suffix = 1
        while (candidate.exists()) {
            candidate = File(targetDir, "${stem}_$suffix$ext")
            suffix++
        }
        return candidate
    }

    private fun streamCopyAndFlush(input: InputStream, output: OutputStream): Long {
        val buffer = ByteArray(64 * 1024)
        var total = 0L
        while (true) {
            val read = input.read(buffer)
            if (read <= 0) break
            output.write(buffer, 0, read)
            total += read
        }
        output.flush()
        return total
    }

    private fun copyPathsDirectly(
        items: List<Map<String, Any?>>,
        rawTargetDir: String
    ): List<String> {
        if (items.isEmpty() || rawTargetDir.isBlank()) return emptyList()
        val (targetDir, normalizedRelPath) = resolveTargetDirAndRelPath(rawTargetDir) ?: return emptyList()
        val hasFullStorage = hasFullStorageAccess()
        val copiedPaths = mutableListOf<String>()

        for (entry in items) {
            val id = entry["id"]?.toString()
            val isVideo = entry["isVideo"] as? Boolean ?: false
            val rawPath = entry["path"]?.toString()
            val titleHint = entry["title"]?.toString()
            val sourcePath = if (!rawPath.isNullOrBlank() && File(rawPath).exists()) {
                rawPath
            } else if (!id.isNullOrBlank()) {
                resolveMediaStoreFilePath(id, isVideo)
            } else {
                null
            }
            val sourceFile = sourcePath?.let { File(it) }
            val numericId = id?.toLongOrNull()
            val sourceUri = numericId?.let {
                val baseUri = if (isVideo) {
                    MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                } else {
                    MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                }
                ContentUris.withAppendedId(baseUri, it)
            }

            val baseName = when {
                !titleHint.isNullOrBlank() -> titleHint
                sourceFile != null -> sourceFile.name
                else -> "copy_${System.currentTimeMillis()}.${if (isVideo) "mp4" else "jpg"}"
            }
            val destFile = uniqueDestinationFile(targetDir, baseName)
            var copiedPath: String? = null

            // Path 1: direct File copy when full storage access & readable source exist
            if (hasFullStorage && sourceFile != null && sourceFile.exists() && sourceFile.canRead()) {
                var bytesCopied = 0L
                try {
                    FileInputStream(sourceFile).use { input ->
                        FileOutputStream(destFile).use { output ->
                            bytesCopied = streamCopyAndFlush(input, output)
                        }
                    }
                    if (bytesCopied > 0 && destFile.exists() && destFile.length() > 0) {
                        copiedPath = destFile.absolutePath
                    } else if (destFile.exists()) {
                        destFile.delete()
                    }
                } catch (_: Exception) {
                    if (destFile.exists()) {
                        destFile.delete()
                    }
                }
            }

            // Path 2: Scoped Storage MediaStore insert with verified non-zero byte transfer
            if (copiedPath == null) {
                val ext = destFile.extension.lowercase()
                val detectedMime = if (ext.isNotEmpty()) {
                    MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
                } else {
                    null
                }
                val mimeType = detectedMime ?: if (isVideo) "video/mp4" else "image/jpeg"
                val collection = if (isVideo) {
                    MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                } else {
                    MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                }
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, destFile.name)
                    put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        if (!normalizedRelPath.isNullOrBlank()) {
                            put(MediaStore.MediaColumns.RELATIVE_PATH, normalizedRelPath)
                        }
                        put(MediaStore.MediaColumns.IS_PENDING, 1)
                    }
                }
                var insertedUri: Uri? = null
                var bytesCopied = 0L
                try {
                    insertedUri = contentResolver.insert(collection, values)
                    if (insertedUri != null) {
                        val inputStream: InputStream? = when {
                            sourceFile != null && sourceFile.exists() && sourceFile.canRead() ->
                                FileInputStream(sourceFile)
                            sourceUri != null -> contentResolver.openInputStream(sourceUri)
                            else -> null
                        }
                        if (inputStream != null) {
                            inputStream.use { input ->
                                contentResolver.openOutputStream(insertedUri)?.use { output ->
                                    bytesCopied = streamCopyAndFlush(input, output)
                                }
                            }
                        }
                        if (bytesCopied > 0) {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                val clearPending = ContentValues().apply {
                                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                                }
                                contentResolver.update(insertedUri, clearPending, null, null)
                            }
                            copiedPath = destFile.absolutePath
                        } else {
                            contentResolver.delete(insertedUri, null, null)
                            if (destFile.exists()) destFile.delete()
                        }
                    }
                } catch (_: Exception) {
                    if (insertedUri != null) {
                        try {
                            contentResolver.delete(insertedUri, null, null)
                        } catch (_: Exception) {}
                    }
                    if (destFile.exists()) {
                        destFile.delete()
                    }
                }
            }

            if (!copiedPath.isNullOrBlank()) {
                copiedPaths.add(copiedPath)
            }
        }

        if (copiedPaths.isNotEmpty()) {
            MediaScannerConnection.scanFile(
                this,
                copiedPaths.toTypedArray(),
                null,
                null
            )
        }
        return copiedPaths
    }

    private fun movePathsDirectly(items: List<Map<String, Any?>>, rawTargetDir: String): Int {
        val canManageMedia = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            MediaStore.canManageMedia(this)
        val hasFullStorage = hasFullStorageAccess()
        if ((!canManageMedia && !hasFullStorage) || items.isEmpty() || rawTargetDir.isBlank()) {
            return 0
        }
        val trimmedTarget = rawTargetDir.trim()
        val extRoot = Environment.getExternalStorageDirectory()
        val extRootPath = extRoot?.absolutePath?.trimEnd('/') ?: ""
        val targetDir = if (trimmedTarget.startsWith("/")) {
            File(trimmedTarget)
        } else {
            if (extRoot == null) return 0
            val cleanRel = trimmedTarget.trim('/')
            if (cleanRel.isEmpty()) extRoot else File(extRoot, cleanRel)
        }
        val normalizedRelPath: String? = run {
            val rawRel = if (trimmedTarget.startsWith("/")) {
                if (extRootPath.isNotEmpty() && trimmedTarget.startsWith("$extRootPath/")) {
                    trimmedTarget.removePrefix("$extRootPath/").trim('/')
                } else {
                    null
                }
            } else {
                trimmedTarget.trim('/')
            }
            if (rawRel.isNullOrEmpty()) null else "$rawRel/"
        }
        if (!targetDir.exists()) {
            targetDir.mkdirs()
        }
        if (!targetDir.exists() || !targetDir.isDirectory) return 0

        val targetCanonical = try {
            targetDir.canonicalPath
        } catch (_: Exception) {
            targetDir.absolutePath
        }
        var moved = 0
        val pathsToScan = mutableListOf<String>()

        for (entry in items) {
            val id = entry["id"]?.toString()
            val isVideo = entry["isVideo"] as? Boolean ?: false

            // Fast zero-prompt MediaStore move when MANAGE_MEDIA is granted on Android 12+
            if (canManageMedia && !id.isNullOrBlank() && !normalizedRelPath.isNullOrBlank()) {
                val numericId = id.toLongOrNull()
                if (numericId != null) {
                    val baseUri = if (isVideo) {
                        MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                    } else {
                        MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                    }
                    val uri = ContentUris.withAppendedId(baseUri, numericId)
                    val values = ContentValues().apply {
                        put(MediaStore.MediaColumns.RELATIVE_PATH, normalizedRelPath)
                    }
                    val updated = try {
                        contentResolver.update(uri, values, null, null)
                    } catch (_: Exception) {
                        0
                    }
                    if (updated > 0) {
                        resolvedAssetPathCache.remove(id)
                        moved++
                        continue
                    }
                }
            }

            if (!hasFullStorage) continue
            val providedPath = entry["path"]?.toString()
            val sourcePath = if (!providedPath.isNullOrBlank() && File(providedPath).exists()) {
                providedPath
            } else if (!id.isNullOrBlank()) {
                resolveMediaStoreFilePath(id, isVideo)
            } else {
                null
            }
            if (sourcePath.isNullOrBlank()) continue
            val sourceFile = File(sourcePath)
            if (!sourceFile.exists() || !sourceFile.isFile) continue

            val parentCanonical = try {
                sourceFile.parentFile?.canonicalPath
            } catch (_: Exception) {
                sourceFile.parentFile?.absolutePath
            }
            if (parentCanonical == targetCanonical) {
                moved++
                continue
            }

            var destFile = File(targetDir, sourceFile.name)
            if (destFile.exists()) {
                val baseName = sourceFile.nameWithoutExtension
                val ext = sourceFile.extension
                var suffix = 1
                while (destFile.exists()) {
                    val candidateName = if (ext.isNotEmpty()) {
                        "${baseName}_$suffix.$ext"
                    } else {
                        "${baseName}_$suffix"
                    }
                    destFile = File(targetDir, candidateName)
                    suffix++
                }
            }

            val origModified = sourceFile.lastModified()
            var succeeded = sourceFile.renameTo(destFile)
            if (!succeeded) {
                try {
                    sourceFile.inputStream().use { input ->
                        FileOutputStream(destFile).use { output ->
                            input.copyTo(output)
                        }
                    }
                    if (destFile.exists() && destFile.length() == sourceFile.length()) {
                        if (origModified > 0L) destFile.setLastModified(origModified)
                        sourceFile.delete()
                        succeeded = true
                    } else {
                        destFile.delete()
                    }
                } catch (_: Exception) {
                    if (destFile.exists() && sourceFile.exists()) {
                        destFile.delete()
                    }
                }
            } else if (origModified > 0L && destFile.lastModified() <= 0L) {
                destFile.setLastModified(origModified)
            }

            if (succeeded) {
                moved++
                if (!id.isNullOrBlank()) {
                    resolvedAssetPathCache[id] = destFile.absolutePath
                }
                pathsToScan.add(sourceFile.absolutePath)
                pathsToScan.add(destFile.absolutePath)
            }
        }

        if (pathsToScan.isNotEmpty()) {
            MediaScannerConnection.scanFile(
                this,
                pathsToScan.toTypedArray(),
                null,
                null
            )
        }
        return moved
    }

    private fun renameMediaFile(
        id: String?,
        isVideo: Boolean,
        providedOldPath: String?,
        rawNewFileName: String
    ): Boolean {
        val sanitizedInput = rawNewFileName
            .replace(Regex("[/\\\\:*?\"<>|\\x00-\\x1F]"), " ")
            .replace(Regex("\\s+"), " ")
            .trim()
            .trimEnd('.', ' ')
        if (sanitizedInput.isEmpty()) {
            return false
        }

        val sourcePath = if (!providedOldPath.isNullOrBlank() && File(providedOldPath).exists()) {
            providedOldPath
        } else if (!id.isNullOrBlank()) {
            resolveMediaStoreFilePath(id, isVideo)
        } else {
            null
        }
        val sourceFile = sourcePath?.let { File(it) }
        val parentDir = sourceFile?.parentFile

        // Always preserve the real on-disk extension (e.g. .png for screenshots)
        // when the requested name omits it so MediaStore never mangles the name.
        val sourceExt = sourceFile?.extension?.takeIf { it.isNotEmpty() && it.length <= 6 }
        val newFileName = if (
            sourceExt != null &&
            !sanitizedInput.endsWith(".$sourceExt", ignoreCase = true)
        ) {
            "$sanitizedInput.$sourceExt"
        } else {
            sanitizedInput
        }

        val destFile = if (parentDir != null) File(parentDir, newFileName) else null
        if (sourceFile != null && destFile != null && sourceFile.absolutePath == destFile.absolutePath) {
            return true
        }
        val isCaseOnlyRename = sourceFile != null && destFile != null &&
            sourceFile.absolutePath.equals(destFile.absolutePath, ignoreCase = true)
        if (!isCaseOnlyRename && destFile != null && destFile.exists()) {
            return false
        }

        // Rename directly on disk FIRST when accessible so Android MediaStore
        // cannot silently rewrite the filename or append " (1)" / garbage.
        var renamedOnDisk = false
        if (sourceFile != null && destFile != null && sourceFile.exists()) {
            val origModified = sourceFile.lastModified()
            renamedOnDisk = try {
                if (isCaseOnlyRename) {
                    val tmpFile = File(parentDir, ".solarium_rename_${System.nanoTime()}.$sourceExt")
                    sourceFile.renameTo(tmpFile) && tmpFile.renameTo(destFile)
                } else {
                    sourceFile.renameTo(destFile)
                }
            } catch (_: Exception) {
                false
            }
            if (renamedOnDisk && origModified > 0L && destFile.lastModified() <= 0L) {
                destFile.setLastModified(origModified)
            }
        }

        var renamedViaMediaStore = false
        val numericId = id?.toLongOrNull()
        if (numericId != null) {
            val baseUri = if (isVideo) {
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            } else {
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            }
            val uri = ContentUris.withAppendedId(baseUri, numericId)
            val titleWithoutExt = newFileName.substringBeforeLast('.', newFileName)
            if (renamedOnDisk && destFile != null) {
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DATA, destFile.absolutePath)
                    put(MediaStore.MediaColumns.DISPLAY_NAME, newFileName)
                    put(MediaStore.MediaColumns.TITLE, titleWithoutExt)
                }
                renamedViaMediaStore = try {
                    contentResolver.update(uri, values, null, null) > 0
                } catch (_: Exception) {
                    // Fallback: update DISPLAY_NAME/TITLE without DATA on stricter OS builds.
                    try {
                        val fallback = ContentValues().apply {
                            put(MediaStore.MediaColumns.DISPLAY_NAME, newFileName)
                            put(MediaStore.MediaColumns.TITLE, titleWithoutExt)
                        }
                        contentResolver.update(uri, fallback, null, null) > 0
                    } catch (_: Exception) {
                        false
                    }
                }
            } else if (!renamedOnDisk) {
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, newFileName)
                    put(MediaStore.MediaColumns.TITLE, titleWithoutExt)
                }
                renamedViaMediaStore = try {
                    contentResolver.update(uri, values, null, null) > 0
                } catch (_: Exception) {
                    false
                }
            }
        }

        if (!renamedOnDisk && !renamedViaMediaStore) {
            return false
        }

        if (!id.isNullOrBlank()) {
            if (destFile != null && destFile.exists()) {
                resolvedAssetPathCache[id] = destFile.absolutePath
            } else {
                resolvedAssetPathCache.remove(id)
            }
        }

        val scanPaths = mutableListOf<String>()
        if (sourceFile != null) scanPaths.add(sourceFile.absolutePath)
        if (destFile != null) scanPaths.add(destFile.absolutePath)
        if (scanPaths.isNotEmpty()) {
            val latch = java.util.concurrent.CountDownLatch(scanPaths.size)
            MediaScannerConnection.scanFile(
                this,
                scanPaths.toTypedArray(),
                null
            ) { _, _ -> latch.countDown() }
            try {
                latch.await(1500, java.util.concurrent.TimeUnit.MILLISECONDS)
            } catch (_: InterruptedException) {
            }
        }
        return true
    }

    private fun shareFiles(paths: List<String>) {
        if (paths.isEmpty()) return
        val authority = "$packageName.fileprovider"
        val uris = ArrayList<Uri>()
        for (raw in paths) {
            val file = File(raw)
            if (file.exists()) {
                try {
                    uris.add(FileProvider.getUriForFile(this, authority, file))
                } catch (_: Exception) {
                }
            }
        }
        if (uris.isEmpty()) {
            val text = if (paths.size == 1) {
                "Shared from Solarium Gallery: ${File(paths.first()).name}"
            } else {
                "Shared ${paths.size} items from Solarium Gallery"
            }
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, text)
            }
            startActivity(Intent.createChooser(intent, "Share via"))
            return
        }

        val intent = if (uris.size == 1) {
            Intent(Intent.ACTION_SEND).apply {
                type = "*/*"
                putExtra(Intent.EXTRA_STREAM, uris.first())
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        } else {
            Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                type = "*/*"
                putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        }
        startActivity(Intent.createChooser(intent, "Share via"))
    }

    private fun openWithExternal(path: String?): Boolean {
        if (path.isNullOrBlank()) return false
        val file = File(path)
        if (!file.exists()) return false
        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val mime = contentResolver.getType(uri) ?: "*/*"
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, mime)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(intent, "Open with"))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun useAs(path: String?): Boolean {
        if (path.isNullOrBlank()) return false
        val file = File(path)
        if (!file.exists()) return false
        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val intent = Intent(Intent.ACTION_ATTACH_DATA).apply {
                setDataAndType(uri, contentResolver.getType(uri) ?: "image/*")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(intent, "Use as"))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun updateMediaDate(path: String?, timestamp: Long): Boolean {
        if (path.isNullOrBlank() || timestamp <= 0L) return false
        return try {
            val file = File(path)
            if (!file.exists()) return false
            file.setLastModified(timestamp)
            MediaScannerConnection.scanFile(this, arrayOf(file.absolutePath), null, null)
            true
        } catch (_: Exception) {
            false
        }
    }

    @Suppress("DEPRECATION")
    private fun resolveMediaStoreFilePath(
        id: String,
        isVideo: Boolean,
        includeTrashed: Boolean = false
    ): String? {
        resolvedAssetPathCache[id]?.let { cached ->
            if (File(cached).exists()) return cached
            resolvedAssetPathCache.remove(id)
        }
        val numericId = id.toLongOrNull() ?: return null
        val candidates = listOf(
            ContentUris.withAppendedId(
                if (isVideo) MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                numericId
            ),
            ContentUris.withAppendedId(MediaStore.Files.getContentUri("external"), numericId)
        )
        val args = if (includeTrashed) includeTrashedArgs() else null
        for (uri in candidates) {
            val resolved = try {
                val cursor = if (includeTrashed && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.DATA), args, null)
                } else {
                    contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.DATA), null, null, null)
                }
                cursor?.use { c ->
                    if (c.moveToFirst()) {
                        val path = c.getString(0)
                        if (!path.isNullOrEmpty() && File(path).exists()) path else null
                    } else {
                        null
                    }
                }
            } catch (_: Exception) {
                null
            }
            if (resolved != null) {
                resolvedAssetPathCache[id] = resolved
                return resolved
            }
        }
        return null
    }

    private fun decodeDirectFileThumbnail(file: File, width: Int, height: Int): Bitmap? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val source = ImageDecoder.createSource(file)
                ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                    decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                    val srcW = info.size.width.coerceAtLeast(1)
                    val srcH = info.size.height.coerceAtLeast(1)
                    val scale = maxOf(width.toFloat() / srcW, height.toFloat() / srcH).coerceAtMost(1f)
                    val targetW = (srcW * scale).roundToInt().coerceAtLeast(1)
                    val targetH = (srcH * scale).roundToInt().coerceAtLeast(1)
                    decoder.setTargetSize(targetW, targetH)
                }
            } else {
                val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(file.absolutePath, opts)
                var sample = 1
                while ((opts.outWidth / sample) >= width * 2 && (opts.outHeight / sample) >= height * 2) {
                    sample *= 2
                }
                BitmapFactory.decodeFile(
                    file.absolutePath,
                    BitmapFactory.Options().apply { inSampleSize = sample }
                )
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun generateNativeThumbnail(
        id: String,
        isVideo: Boolean,
        width: Int,
        height: Int,
        key: String,
        outFile: File
    ): String? {
        if (outFile.exists() && outFile.length() > 0L) return outFile.absolutePath
        val numericId = id.toLongOrNull() ?: return null
        val signal = CancellationSignal()
        activeThumbSignals[key] = signal
        return try {
            var bitmap: Bitmap? = null
            if (!isVideo && hasFullStorageAccess()) {
                val directPath = resolveMediaStoreFilePath(id, false)
                if (directPath != null && !signal.isCanceled) {
                    bitmap = decodeDirectFileThumbnail(File(directPath), width, height)
                }
            }
            if (bitmap == null && !signal.isCanceled) {
                bitmap = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val baseUri = if (isVideo) {
                        MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                    } else {
                        MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                    }
                    val uri = ContentUris.withAppendedId(baseUri, numericId)
                    contentResolver.loadThumbnail(uri, Size(width, height), signal)
                } else {
                @Suppress("DEPRECATION")
                if (isVideo) {
                    MediaStore.Video.Thumbnails.getThumbnail(
                        contentResolver,
                        numericId,
                        MediaStore.Video.Thumbnails.MINI_KIND,
                        null
                    )
                } else {
                    MediaStore.Images.Thumbnails.getThumbnail(
                        contentResolver,
                        numericId,
                        MediaStore.Images.Thumbnails.MINI_KIND,
                        null
                    )
                }
            }
            }
            if (bitmap == null || signal.isCanceled) {
                bitmap?.recycle()
                return null
            }
            val tmpFile = File(outFile.parentFile, "${outFile.name}.tmp")
            FileOutputStream(tmpFile).use { out ->
                bitmap.compress(Bitmap.CompressFormat.JPEG, 78, out)
            }
            bitmap.recycle()
            if (!tmpFile.renameTo(outFile)) {
                tmpFile.copyTo(outFile, overwrite = true)
                tmpFile.delete()
            }
            if (outFile.exists() && outFile.length() > 0L) outFile.absolutePath else null
        } catch (_: Exception) {
            null
        } finally {
            activeThumbSignals.remove(key, signal)
        }
    }
}
