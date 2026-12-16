package com.example.solarium_gallery_flutter

import android.Manifest
import android.app.PictureInPictureParams
import android.app.PendingIntent
import android.app.RemoteAction
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.media.AudioManager
import android.media.MediaMetadataRetriever
import android.graphics.Bitmap
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Environment
import android.util.Rational
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.ByteArrayOutputStream
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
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
                        Thread {
                            val deletedCount = deletePathsDirectly(paths)
                            runOnUiThread { result.success(deletedCount) }
                        }.start()
                    }
                    "shareFiles" -> {
                        val paths = call.argument<List<String>>("paths") ?: emptyList()
                        shareFiles(paths)
                        result.success(true)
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
                    "setBackgroundPlayback" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        setBackgroundPlayback(enabled, call.argument<String>("title"))
                        result.success(true)
                    }
                    "extractVideoFrame" -> {
                        val path = call.argument<String>("path")
                        val timeUs = call.argument<Long>("timeUs") ?: 0L
                        Thread {
                            val bytes = extractVideoFrame(path, timeUs)
                            runOnUiThread { result.success(bytes) }
                        }.start()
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

    private fun extractVideoFrame(path: String?, timeUs: Long): ByteArray? {
        if (path.isNullOrBlank()) return null
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(path)
            val source = retriever.getFrameAtTime(
                timeUs.coerceAtLeast(0L),
                MediaMetadataRetriever.OPTION_CLOSEST_SYNC
            ) ?: return null
            val maxWidth = 160
            val maxHeight = 160
            val scale = minOf(
                maxWidth.toFloat() / source.width,
                maxHeight.toFloat() / source.height,
                1f
            )
            val targetWidth = (source.width * scale).roundToInt().coerceAtLeast(1)
            val targetHeight = (source.height * scale).roundToInt().coerceAtLeast(1)
            val bitmap = Bitmap.createScaledBitmap(source, targetWidth, targetHeight, true)
            val output = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.JPEG, 78, output)
            if (bitmap !== source) bitmap.recycle()
            source.recycle()
            output.toByteArray()
        } catch (_: Exception) {
            null
        } finally {
            retriever.release()
        }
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

    private fun getPermissionSnapshot(): Map<String, Boolean> {
        val fullStorage = hasFullStorageAccess()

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

    private fun deletePathsDirectly(paths: List<String>): Int {
        if (!hasFullStorageAccess() || paths.isEmpty()) return 0
        var deleted = 0
        val deletedPaths = mutableListOf<String>()
        for (rawPath in paths) {
            val target = File(rawPath)
            if (!target.exists()) continue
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
        if (deletedPaths.isNotEmpty()) {
            MediaScannerConnection.scanFile(
                this,
                deletedPaths.toTypedArray(),
                null,
                null
            )
        }
        return deleted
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
}
