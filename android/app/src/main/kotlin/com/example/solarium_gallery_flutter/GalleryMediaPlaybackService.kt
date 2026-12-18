package com.example.solarium_gallery_flutter

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.graphics.BitmapFactory
import android.os.Build
import android.os.IBinder
import android.os.Handler
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.media.app.NotificationCompat.MediaStyle
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat

class SolariumMediaService : Service() {
    companion object {
        const val EXTRA_TITLE = "title"
        private const val CHANNEL_ID = "gallery_media_playback"
        private const val NOTIFICATION_ID = 7201
        const val ACTION_NEXT = "com.example.solarium_gallery_flutter.MEDIA_NEXT"
        const val ACTION_PREVIOUS = "com.example.solarium_gallery_flutter.MEDIA_PREVIOUS"
        const val ACTION_SEEK = "com.example.solarium_gallery_flutter.MEDIA_SEEK"
        const val ACTION_PLAY = "com.example.solarium_gallery_flutter.MEDIA_PLAY"
        const val ACTION_PAUSE = "com.example.solarium_gallery_flutter.MEDIA_PAUSE"
        const val ACTION_PLAY_PAUSE = "com.example.solarium_gallery_flutter.MEDIA_PLAY_PAUSE"
        const val ACTION_STOP = "com.example.solarium_gallery_flutter.MEDIA_STOP"
        const val EXTRA_ARTIST = "artist"
        const val EXTRA_DURATION_MS = "durationMs"
        const val EXTRA_POSITION_MS = "positionMs"
        const val EXTRA_PLAYING = "playing"
        const val EXTRA_SPEED = "speed"
        const val EXTRA_ARTWORK = "artwork"
    }

    private var mediaSession: MediaSessionCompat? = null
    private var playing = true
    private var title = "Video playback"
    private var artist = "Solarium Gallery"
    private var durationMs = 0L
    private var positionMs = 0L
    private var speed = 1f
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate() {
        super.onCreate()
        mediaSession = MediaSessionCompat(this, "SolariumGallery").apply {
            setFlags(
                MediaSessionCompat.FLAG_HANDLES_MEDIA_BUTTONS or
                    MediaSessionCompat.FLAG_HANDLES_TRANSPORT_CONTROLS,
            )
            setCallback(object : MediaSessionCompat.Callback() {
                override fun onPlay() {
                    playing = true
                    speed = 1f
                    publishState()
                    invokeFlutter("onPlay")
                }
                override fun onPause() {
                    playing = false
                    speed = 0f
                    publishState()
                    invokeFlutter("onPause")
                }
                override fun onStop() {
                    playing = false
                    invokeFlutter("onPause")
                    stopSelf()
                }
                override fun onSkipToNext() {
                    invokeFlutter("onNext")
                }
                override fun onSkipToPrevious() {
                    invokeFlutter("onPrevious")
                }
                override fun onSeekTo(pos: Long) {
                    positionMs = pos.coerceAtLeast(0L)
                    publishState()
                    invokeFlutter("onSeek", pos)
                }
            })
            isActive = true
        }
        createChannel()
        startForeground(NOTIFICATION_ID, buildNotification("Video playback"))
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PLAY -> {
                playing = true
                invokeFlutter("onPlay")
            }
            ACTION_PAUSE -> {
                playing = false
                invokeFlutter("onPause")
            }
            ACTION_PLAY_PAUSE -> {
                playing = !playing
                invokeFlutter(if (playing) "onPlay" else "onPause")
            }
            ACTION_NEXT -> invokeFlutter("onNext")
            ACTION_PREVIOUS -> invokeFlutter("onPrevious")
            ACTION_SEEK -> {
                positionMs = intent.getLongExtra(EXTRA_POSITION_MS, positionMs)
                invokeFlutter("onSeek", positionMs)
            }
            ACTION_STOP -> {
                playing = false
                stopSelf()
                return START_NOT_STICKY
            }
        }
        title = intent?.getStringExtra(EXTRA_TITLE) ?: title
        artist = intent?.getStringExtra(EXTRA_ARTIST) ?: artist
        durationMs = (intent?.getLongExtra(EXTRA_DURATION_MS, durationMs) ?: durationMs)
            .coerceAtLeast(1L)
        positionMs = intent?.getLongExtra(EXTRA_POSITION_MS, positionMs) ?: positionMs
        playing = intent?.getBooleanExtra(EXTRA_PLAYING, playing) ?: playing
        speed = intent?.getFloatExtra(EXTRA_SPEED, if (playing) 1f else 0f)
            ?: if (playing) 1f else 0f
        val artwork = intent?.getByteArrayExtra(EXTRA_ARTWORK)
            ?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
        val metadata = MediaMetadataCompat.Builder()
            .putString(MediaMetadataCompat.METADATA_KEY_TITLE, title)
            .putString(MediaMetadataCompat.METADATA_KEY_ARTIST, artist)
        if (durationMs > 0) metadata.putLong(MediaMetadataCompat.METADATA_KEY_DURATION, durationMs)
        if (artwork != null) metadata.putBitmap(MediaMetadataCompat.METADATA_KEY_ALBUM_ART, artwork)
        mediaSession?.setMetadata(metadata.build())
        publishState()
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        getSystemService(NotificationManager::class.java)?.cancel(NOTIFICATION_ID)
        mediaSession?.run {
            setPlaybackState(
                PlaybackStateCompat.Builder()
                    .setState(PlaybackStateCompat.STATE_NONE, 0L, 0f)
                    .build(),
            )
            isActive = false
            release()
        }
        mediaSession = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun publishState() {
        mediaSession?.setPlaybackState(
            PlaybackStateCompat.Builder()
                .setActions(
                    PlaybackStateCompat.ACTION_PLAY or PlaybackStateCompat.ACTION_PAUSE or
                        PlaybackStateCompat.ACTION_PLAY_PAUSE or PlaybackStateCompat.ACTION_SKIP_TO_NEXT or
                        PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS or PlaybackStateCompat.ACTION_SEEK_TO,
                )
                .setState(
                    if (playing) PlaybackStateCompat.STATE_PLAYING else PlaybackStateCompat.STATE_PAUSED,
                    positionMs,
                    if (playing) 1f else 0f,
                )
                .build(),
        )
        getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, buildNotification(title))
    }

    private fun invokeFlutter(method: String, position: Long? = null) {
        mainHandler.post {
            MainActivity.current?.forwardMediaSessionAction(method, position)
        }
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "Gallery media playback", NotificationManager.IMPORTANCE_LOW),
        )
    }

    private fun buildNotification(title: String): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val launchPendingIntent = launchIntent?.apply {
            putExtra(MainActivity.EXTRA_OPEN_ACTIVE_MEDIA, true)
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }?.let {
            PendingIntent.getActivity(this, 7202, it, PendingIntent.FLAG_UPDATE_CURRENT or immutableFlag())
        }
        val previousIntent = mediaPendingIntent(ACTION_PREVIOUS, 7204)
        val playPauseIntent = mediaPendingIntent(ACTION_PLAY_PAUSE, 7205)
        val nextIntent = mediaPendingIntent(ACTION_NEXT, 7206)
        val session = mediaSession ?: error("MediaSession not initialized")
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_solarium)
            .setContentTitle(title)
            .setContentText("Solarium Gallery")
            .setContentIntent(launchPendingIntent)
            .setOngoing(playing)
            .setOnlyAlertOnce(true)
            .setStyle(MediaStyle().setMediaSession(session.sessionToken).setShowActionsInCompactView(0, 1, 2))
            .addAction(android.R.drawable.ic_media_previous, "Previous", previousIntent)
            .addAction(if (playing) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play, "Play/Pause", playPauseIntent)
            .addAction(android.R.drawable.ic_media_next, "Next", nextIntent)
            .build()
    }

    private fun mediaPendingIntent(action: String, requestCode: Int): PendingIntent =
        PendingIntent.getBroadcast(
            this,
            requestCode,
            Intent(this, PiPActionReceiver::class.java).setAction(action),
            PendingIntent.FLAG_UPDATE_CURRENT or immutableFlag(),
        )

    private fun immutableFlag(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
}
