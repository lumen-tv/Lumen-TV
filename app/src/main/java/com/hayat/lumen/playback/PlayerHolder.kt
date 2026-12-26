package com.hayat.lumen.playback

import android.content.Context
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import okhttp3.OkHttpClient

/**
 * Owns the app's single ExoPlayer. Screens [acquire] it and [stop] it when they leave;
 * MainActivity calls [release] when the app goes to the background, freeing decoders and memory.
 *
 * Two screens can briefly hold it at once (Home's preview and the player, during the
 * screen fade), so [stop] only acts if the caller is still the latest to acquire it.
 */
@OptIn(UnstableApi::class)
class PlayerHolder(
    private val context: Context,
    private val http: OkHttpClient,
) {
    private var player: ExoPlayer? = null
    private var owner: Any? = null

    /**
     * The User-Agent the player sends, or null for the app's own. Live channels switch it
     * when a provider refuses ours (see [liveAttempts]); everything else uses the default.
     */
    @Volatile private var userAgent: String? = null

    private val prefs = context.getSharedPreferences("live_playback", Context.MODE_PRIVATE)

    fun acquire(owner: Any): ExoPlayer {
        this.owner = owner
        return player ?: build().also { player = it }
    }

    /** Stops and clears playback, unless another screen has acquired the player since. */
    fun stop(owner: Any) {
        if (this.owner !== owner) return
        player?.run {
            stop()
            clearMediaItems()
        }
        this.owner = null
    }

    fun release() {
        player?.release()
        player = null
        owner = null
    }

    private fun build(): ExoPlayer {
        // Live TV wants a fast start over a deep buffer: begin playing after 1 s
        // of media instead of ExoPlayer's default 2.5 s.
        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(
                /* minBufferMs = */ 15_000,
                /* maxBufferMs = */ 40_000,
                /* bufferForPlaybackMs = */ 1_000,
                /* bufferForPlaybackAfterRebufferMs = */ 2_500,
            )
            // 40 s of a high-bitrate 4K channel is up to 200 MB; the default cap is about 140 MB, too
            // much for a 2 GB TV. Ordinary streams never reach this.
            .setTargetBufferBytes(MAX_BUFFER_BYTES)
            .build()

        // OkHttp follows http -> https redirects, which IPTV servers love and
        // Media3's default HTTP stack refuses.
        // The resolver adds the User-Agent of the current live attempt, if any, to every request.
        val dataSource = ResolvingDataSource.Factory(OkHttpDataSource.Factory(http)) { spec ->
            userAgent?.let { spec.withAdditionalHeaders(mapOf("User-Agent" to it)) } ?: spec
        }

        return ExoPlayer.Builder(context)
            .setRenderersFactory(DefaultRenderersFactory(context).setEnableDecoderFallback(true))
            .setLoadControl(loadControl)
            .setMediaSourceFactory(DefaultMediaSourceFactory(context).setDataSourceFactory(dataSource))
            .setAudioAttributes(
                AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(),
                /* handleAudioFocus = */ true,
            )
            .build()
    }

    /**
     * The ways to open a live channel, best first. Some providers refuse a stream type or a
     * player's User-Agent for live TV while films still work (Hayat's did, Dec 2026), so when
     * one fails the player moves on to the next. The one that worked last time on this server
     * comes first, so later channels open straight away.
     */
    fun liveAttempts(url: String): List<LiveAttempt> {
        // MPEG-TS first for Xtream: one steady connection. HLS fetches a new playlist and new
        // segment every few seconds, and providers that allow one connection cut that off,
        // which showed as a channel playing briefly and then buffering over and over.
        val urls = listOfNotNull(tsFirst(url), otherLiveFormat(tsFirst(url))).distinct()
        val all = buildList {
            for (agent in listOf(null, PLAYER_USER_AGENT)) for (u in urls) add(LiveAttempt(u, agent, size))
        }
        val best = prefs.getInt(hostKey(url), 0)
        return if (best in all.indices) listOf(all[best]) + (all - all[best]) else all
    }

    /** Sets up [player] for one live [attempt]; call prepare() after. */
    fun setLive(player: ExoPlayer, attempt: LiveAttempt) {
        userAgent = attempt.userAgent
        player.setMediaItem(mediaItem(attempt.url))
    }

    /** Films and series: the app's own User-Agent, as before. */
    fun setVod(player: ExoPlayer, url: String, startMs: Long) {
        userAgent = null
        player.setMediaItem(mediaItem(url), startMs)
    }

    /** [attempt] played: try it first on this server from now on. */
    fun rememberLive(originalUrl: String, attempt: LiveAttempt) {
        if (prefs.getInt(hostKey(originalUrl), 0) != attempt.index) {
            prefs.edit().putInt(hostKey(originalUrl), attempt.index).apply()
        }
    }

    private fun hostKey(url: String) = "host:" + url.substringAfter("://").substringBefore('/').substringAfter('@')

    /** One way to open a live channel. [index] is its place in the full list, for [rememberLive]. */
    data class LiveAttempt(val url: String, val userAgent: String?, val index: Int)

    companion object {
        private const val MAX_BUFFER_BYTES = 80 * 1024 * 1024
        /** A common player's User-Agent, which providers that block unknown apps still let through. */
        const val PLAYER_USER_AGENT = "VLC/3.0.21 LibVLC/3.0.21"

        private val xtreamLive = Regex("(/live/[^/]+/[^/]+/\\d+)\\.(m3u8|ts)$", RegexOption.IGNORE_CASE)

        /** An Xtream live address in the other format: `…/123.m3u8` ⇄ `…/123.ts`. Null for other addresses. */
        fun otherLiveFormat(url: String): String? {
            val path = url.substringBefore('?')
            val query = url.substring(path.length)
            val m = xtreamLive.find(path) ?: return null
            val other = if (m.groupValues[2].equals("m3u8", ignoreCase = true)) "ts" else "m3u8"
            return path.substring(0, m.range.first) + m.groupValues[1] + "." + other + query
        }

        /** The `.ts` form of an Xtream live `.m3u8` address; anything else unchanged. */
        fun tsFirst(url: String): String =
            if (url.substringBefore('?').endsWith(".m3u8", ignoreCase = true)) otherLiveFormat(url) ?: url else url

        /** A short, login-free reason for a failure, e.g. "server said 403", to show under the error. */
        fun reason(error: PlaybackException): String? {
            var cause: Throwable? = error
            while (cause != null) {
                if (cause is HttpDataSource.InvalidResponseCodeException) return "server said ${cause.responseCode}"
                cause = cause.cause
            }
            return error.errorCodeName.removePrefix("ERROR_CODE_").lowercase().replace('_', ' ')
        }

        /** HLS URLs without a .m3u8 extension aren't detected automatically, so hint when we can. */
        fun mediaItem(url: String): MediaItem {
            val path = url.substringBefore('?').lowercase()
            val mime = when {
                path.endsWith(".m3u8") || "output=hls" in url.lowercase() -> MimeTypes.APPLICATION_M3U8
                path.endsWith(".ts") -> MimeTypes.VIDEO_MP2T
                else -> null
            }
            return MediaItem.Builder().setUri(url).setMimeType(mime).build()
        }
    }
}
