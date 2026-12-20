package com.kongtube.car.engine

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.IBinder
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.media.app.NotificationCompat.MediaStyle
import androidx.media.session.MediaButtonReceiver
import com.kongtube.car.KongTubeApp
import com.kongtube.car.R
import com.kongtube.car.ui.MainActivity

/**
 * Foreground MediaPlaybackService that:
 * 1. Keeps WebView audio alive when switching to Google Maps / Waze on a car head unit.
 * 2. Binds MediaSessionCompat so steering-wheel buttons (Next / Prev / Play / Pause) work natively!
 * 3. Manages Android AudioFocus (ducks during Maps nav voice prompts and resumes cleanly).
 */
class MediaPlaybackService : Service() {
    companion object {
        private const val CHANNEL_ID = "kong_tube_playback"
        private const val NOTIF_ID = 1001
        private const val ACTION_PREV = "com.kongtube.car.ACTION_PREV"
        private const val ACTION_PLAY_PAUSE = "com.kongtube.car.ACTION_PLAY_PAUSE"
        private const val ACTION_NEXT = "com.kongtube.car.ACTION_NEXT"
        private const val ACTION_SYNC = "com.kongtube.car.ACTION_SYNC"

        fun sync(context: Context) {
            val intent = Intent(context, MediaPlaybackService::class.java).setAction(ACTION_SYNC)
            runCatching {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    ContextCompat.startForegroundService(context, intent)
                } else {
                    context.startService(intent)
                }
            }
        }
    }

    private lateinit var mediaSession: MediaSessionCompat
    private lateinit var audioManager: AudioManager
    private var focusRequest: AudioFocusRequest? = null
    private var pausedByTransientFocusLoss = false

    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        val player = KongTubeApp.instance.player
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                player.engine.setVolumeDuck(true)
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                if (player.isPlaying) {
                    pausedByTransientFocusLoss = true
                    player.pause(fromUser = false)
                }
            }
            AudioManager.AUDIOFOCUS_LOSS -> {
                pausedByTransientFocusLoss = false
                if (player.isPlaying) {
                    player.pause(fromUser = false)
                }
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                player.engine.setVolumeDuck(false)
                if (pausedByTransientFocusLoss && !player.userExplicitlyPaused) {
                    pausedByTransientFocusLoss = false
                    player.play()
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        createChannel()

        mediaSession = MediaSessionCompat(this, "KONG_TUBE_CAR").apply {
            setCallback(object : MediaSessionCompat.Callback() {
                override fun onPlay() {
                    requestAudioFocus()
                    KongTubeApp.instance.player.play()
                }

                override fun onPause() {
                    KongTubeApp.instance.player.pause(fromUser = true)
                }

                override fun onSkipToNext() {
                    requestAudioFocus()
                    KongTubeApp.instance.player.playNext()
                }

                override fun onSkipToPrevious() {
                    requestAudioFocus()
                    KongTubeApp.instance.player.playPrevious()
                }

                override fun onSeekTo(pos: Long) {
                    KongTubeApp.instance.player.seek(pos / 1000.0)
                }

                override fun onStop() {
                    KongTubeApp.instance.player.pause(fromUser = true)
                }
            })
            isActive = true
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        MediaButtonReceiver.handleIntent(mediaSession, intent)
        val player = KongTubeApp.instance.player
        when (intent?.action) {
            ACTION_PREV -> player.playPrevious()
            ACTION_PLAY_PAUSE -> player.togglePlayPause()
            ACTION_NEXT -> player.playNext()
        }
        if (player.isPlaying || player.isLoading) {
            requestAudioFocus()
        }
        updateSessionAndNotification()
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        abandonAudioFocus()
        mediaSession.isActive = false
        mediaSession.release()
        super.onDestroy()
    }

    private fun requestAudioFocus() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val req = focusRequest ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                .setAcceptsDelayedFocusGain(true)
                .setOnAudioFocusChangeListener(focusListener)
                .build().also { focusRequest = it }
            audioManager.requestAudioFocus(req)
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(
                focusListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN
            )
        }
    }

    private fun abandonAudioFocus() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(focusListener)
        }
    }

    private fun updateSessionAndNotification() {
        val player = KongTubeApp.instance.player
        val track = player.currentTrack
        val title = track?.title ?: "KONG_TUBE Car"
        val artist = track?.channel?.ifEmpty { "YouTube" } ?: "พร้อมเล่นเพลง"
        val isPlaying = player.isPlaying
        val art: Bitmap? = player.currentArtwork

        val metaBuilder = MediaMetadataCompat.Builder()
            .putString(MediaMetadataCompat.METADATA_KEY_TITLE, title)
            .putString(MediaMetadataCompat.METADATA_KEY_ARTIST, artist)
            .putString(MediaMetadataCompat.METADATA_KEY_ALBUM, "KONG_TUBE")
            .putLong(MediaMetadataCompat.METADATA_KEY_DURATION, (player.duration * 1000.0).toLong().coerceAtLeast(0L))
        if (art != null) {
            metaBuilder.putBitmap(MediaMetadataCompat.METADATA_KEY_ALBUM_ART, art)
        }
        mediaSession.setMetadata(metaBuilder.build())

        val stateCode = when {
            player.isLoading -> PlaybackStateCompat.STATE_BUFFERING
            isPlaying -> PlaybackStateCompat.STATE_PLAYING
            else -> PlaybackStateCompat.STATE_PAUSED
        }
        val actions = PlaybackStateCompat.ACTION_PLAY or
            PlaybackStateCompat.ACTION_PAUSE or
            PlaybackStateCompat.ACTION_PLAY_PAUSE or
            PlaybackStateCompat.ACTION_SKIP_TO_NEXT or
            PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS or
            PlaybackStateCompat.ACTION_SEEK_TO

        mediaSession.setPlaybackState(
            PlaybackStateCompat.Builder()
                .setActions(actions)
                .setState(stateCode, (player.currentTime * 1000.0).toLong().coerceAtLeast(0L), player.settings.playbackSpeed.toFloat())
                .build()
        )

        val notif = buildNotification(title, artist, isPlaying, art)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(NOTIF_ID, notif)
        }
    }

    private fun buildNotification(title: String, artist: String, isPlaying: Boolean, art: Bitmap?): Notification {
        val openIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).apply { flags = Intent.FLAG_ACTIVITY_SINGLE_TOP },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        fun actionPi(action: String, reqCode: Int): PendingIntent = PendingIntent.getService(
            this,
            reqCode,
            Intent(this, MediaPlaybackService::class.java).setAction(action),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val playPauseIcon = if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play
        val playPauseLabel = if (isPlaying) "หยุด" else "เล่น"

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setLargeIcon(art)
            .setContentTitle(title)
            .setContentText(artist)
            .setContentIntent(openIntent)
            .setOngoing(isPlaying)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .addAction(android.R.drawable.ic_media_previous, "ก่อนหน้า", actionPi(ACTION_PREV, 1))
            .addAction(playPauseIcon, playPauseLabel, actionPi(ACTION_PLAY_PAUSE, 2))
            .addAction(android.R.drawable.ic_media_next, "ถัดไป", actionPi(ACTION_NEXT, 3))
            .setStyle(
                MediaStyle()
                    .setMediaSession(mediaSession.sessionToken)
                    .setShowActionsInCompactView(0, 1, 2)
            )
            .build()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val ch = NotificationChannel(CHANNEL_ID, "KONG_TUBE Playback", NotificationManager.IMPORTANCE_LOW).apply {
                description = "ควบคุมการเล่นเพลงและวิดีโอพื้นหลัง"
                setShowBadge(false)
            }
            nm.createNotificationChannel(ch)
        }
    }
}
