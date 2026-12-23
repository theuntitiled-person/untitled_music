package app.untitledplayer

import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import androidx.annotation.OptIn
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaController
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.MoreExecutors
import java.io.File
import org.json.JSONArray

fun Track.item(): MediaItem = MediaItem.Builder().setMediaId(id).setUri(id).setMediaMetadata(
    MediaMetadata.Builder().setTitle(title).setArtist(artist).setAlbumTitle(album)
        .setArtworkUri(art?.let { Uri.fromFile(File(it)) }).build()
).build()

// Remembers the queue, so the app opens where you left off
private object Spot {
    fun prefs(c: Context) = c.getSharedPreferences("spot", Context.MODE_PRIVATE)
    fun save(c: Context, p: Player) {
        // Closing before the songs have loaded must not wipe what was saved
        if (p.mediaItemCount == 0) return
        val ids = (0 until p.mediaItemCount).map { p.getMediaItemAt(it).mediaId }
        prefs(c).edit().putString("queue", JSONArray(ids).toString()).putInt("index", p.currentMediaItemIndex)
            .putLong("at", p.currentPosition).putInt("repeat", p.repeatMode).apply()
    }
    fun read(c: Context): MediaSession.MediaItemsWithStartPosition {
        val ids = runCatching { JSONArray(prefs(c).getString("queue", "[]")).strings() }.getOrDefault(emptyList())
        val songs = Library.songs(ids)
        val index = songs.indexOfFirst { it.id == ids.getOrNull(prefs(c).getInt("index", 0)) }
        return MediaSession.MediaItemsWithStartPosition(songs.map(Track::item), maxOf(index, 0), if (index < 0) 0 else prefs(c).getLong("at", 0))
    }
}

@OptIn(UnstableApi::class)
class PlaybackService : MediaSessionService() {
    private var session: MediaSession? = null

    override fun onCreate() {
        super.onCreate()
        val player = ExoPlayer.Builder(this, Decoders(this))
            .setAudioAttributes(Dolby.attributes(null), true)
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_LOCAL)
            .build()
        player.repeatMode = Spot.prefs(this).getInt("repeat", Player.REPEAT_MODE_OFF)
        player.addAnalyticsListener(Dolby.listener)
        val song = { player.currentMediaItem?.let { Library.byId[it.mediaId] } }
        Dolby.restyle = {
            val new = Dolby.attributes(song())
            if (new != player.audioAttributes) player.setAudioAttributes(new, true)
        }
        // Picks the decoder again, keeping the place in the song
        Dolby.reload = {
            if ((Dolby.surround || song()?.badge?.startsWith("Dolby") == true) && player.playbackState != Player.STATE_IDLE) { player.stop(); player.prepare() }
        }
        player.addListener(object : Player.Listener {
            override fun onMediaItemTransition(item: MediaItem?, reason: Int) = Dolby.restyle()
            override fun onEvents(p: Player, events: Player.Events) {
                if (p.mediaItemCount > 0 && events.containsAny(Player.EVENT_IS_PLAYING_CHANGED, Player.EVENT_MEDIA_ITEM_TRANSITION,
                        Player.EVENT_TIMELINE_CHANGED, Player.EVENT_REPEAT_MODE_CHANGED)) Spot.save(this@PlaybackService, p)
            }
            // Counts as a play after half the song or 30 seconds
            override fun onPositionDiscontinuity(old: Player.PositionInfo, new: Player.PositionInfo, reason: Int) {
                val left = reason == Player.DISCONTINUITY_REASON_AUTO_TRANSITION || old.mediaItemIndex != new.mediaItemIndex
                val id = old.mediaItem?.mediaId
                if (left && id != null && old.positionMs >= minOf(30_000.0, (Library.byId[id]?.seconds ?: 60.0) * 500)) Library.played(id)
            }
            override fun onPlaybackStateChanged(state: Int) {
                if (state == Player.STATE_ENDED) player.currentMediaItem?.let { Library.played(it.mediaId) }
            }
            // A broken or missing file shouldn't stop the rest of the queue
            override fun onPlayerError(e: PlaybackException) {
                if (player.hasNextMediaItem()) { player.seekToNextMediaItem(); player.prepare() }
            }
        })
        // Keeps the saved spot close, even if the phone closes the app suddenly
        val timer = Handler(mainLooper)
        timer.post(object : Runnable {
            override fun run() {
                if (session == null) return
                if (player.isPlaying) Spot.save(this@PlaybackService, player)
                timer.postDelayed(this, 5000)
            }
        })
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        session = MediaSession.Builder(this, player).setSessionActivity(open).setCallback(object : MediaSession.Callback {
            override fun onAddMediaItems(s: MediaSession, c: MediaSession.ControllerInfo, items: List<MediaItem>): ListenableFuture<List<MediaItem>> =
                Futures.immediateFuture(items.mapNotNull { Library.byId[it.mediaId]?.item() })
            // The play button on headphones, or in the media panel after a restart
            override fun onPlaybackResumption(s: MediaSession, c: MediaSession.ControllerInfo, forPlayback: Boolean) =
                Futures.immediateFuture(Spot.read(this@PlaybackService))
        }).build()
    }

    override fun onGetSession(c: MediaSession.ControllerInfo) = session
    override fun onDestroy() {
        Dolby.restyle = {}
        Dolby.reload = {}
        session?.run { Spot.save(this@PlaybackService, player); player.release(); release() }
        session = null
        super.onDestroy()
    }
}

// What the screens show and press
object Playback {
    private var waiting: ListenableFuture<MediaController>? = null
    private var player: MediaController? = null
    private var original: List<String> = emptyList()

    var current by mutableStateOf<Track?>(null); private set
    var isPlaying by mutableStateOf(false); private set
    var queue by mutableStateOf<List<String>>(emptyList()); private set
    var index by mutableIntStateOf(0); private set
    var shuffle by mutableStateOf(false); private set
    var repeat by mutableIntStateOf(Player.REPEAT_MODE_OFF); private set
    // Kept apart, so only the time bar and lyrics redraw as it moves
    var time by mutableFloatStateOf(0f); private set
    var problem by mutableStateOf<String?>(null)

    private val listener = object : Player.Listener {
        override fun onEvents(p: Player, events: Player.Events) = refresh()
        override fun onPlayerError(error: PlaybackException) { problem = "Couldn't play ${current?.title ?: "that song"}" }
    }

    fun connect(c: Context) {
        val app = c.applicationContext
        val f = MediaController.Builder(app, SessionToken(app, ComponentName(app, PlaybackService::class.java))).buildAsync()
        waiting = f
        f.addListener({
            if (waiting === f && !f.isCancelled) runCatching { f.get() }.getOrNull()?.let { p ->
                player = p
                p.addListener(listener)
                restore(app)
            }
        }, MoreExecutors.directExecutor())
    }

    // Called again when the songs have been read, which can be after the player is ready
    fun restore(c: Context) {
        val p = player ?: return
        if (p.mediaItemCount == 0) Spot.read(c).let {
            if (it.mediaItems.isNotEmpty()) { p.setMediaItems(it.mediaItems, it.startIndex, it.startPositionMs); p.prepare() }
        }
        refresh()
    }

    fun disconnect() {
        waiting?.let(MediaController::releaseFuture)
        waiting = null
        player = null
    }

    fun tick() { player?.let { time = it.currentPosition / 1000f } }

    fun refresh() {
        val p = player ?: return
        queue = (0 until p.mediaItemCount).map { p.getMediaItemAt(it).mediaId }
        index = p.currentMediaItemIndex
        current = p.currentMediaItem?.let { Library.byId[it.mediaId] }
        isPlaying = p.playWhenReady && p.playbackState != Player.STATE_ENDED && p.playbackState != Player.STATE_IDLE
        repeat = p.repeatMode
        tick()
    }

    fun play(songs: List<Track>, at: Int = 0, shuffled: Boolean = false) {
        val p = player ?: return
        if (songs.isEmpty()) return
        original = songs.map { it.id }
        shuffle = shuffled
        val list = if (shuffled) songs.shuffled() else songs
        p.setMediaItems(list.map(Track::item), if (shuffled) 0 else at, 0)
        p.prepare()
        p.play()
    }

    fun jump(to: Int) { player?.run { seekTo(to, 0); prepare(); play() } }
    fun toggle() { player?.run {
        if (isPlaying) pause() else {
            if (playbackState == Player.STATE_ENDED) seekTo(0, 0)
            prepare(); play()
        }
    } }
    fun next() { player?.seekToNext() }
    fun back() { player?.seekToPrevious() }
    fun seek(seconds: Float) { player?.seekTo((seconds * 1000).toLong()); time = seconds }
    fun nextRepeat() { player?.run {
        repeatMode = when (repeatMode) {
            Player.REPEAT_MODE_OFF -> Player.REPEAT_MODE_ALL
            Player.REPEAT_MODE_ALL -> Player.REPEAT_MODE_ONE
            else -> Player.REPEAT_MODE_OFF
        }
    } }

    // Reorders the real queue around the playing song, so the Queue page always shows what comes next
    fun toggleShuffle() {
        val p = player ?: return
        val now = p.currentMediaItem?.mediaId ?: return
        shuffle = !shuffle
        val list: List<String>
        val at: Int
        if (shuffle) {
            original = queue
            list = listOf(now) + queue.filterIndexed { i, _ -> i != p.currentMediaItemIndex }.shuffled()
            at = 0
        } else {
            val left = queue.toMutableList()
            // Songs added or removed while shuffled are respected
            list = original.filter { left.remove(it) } + left
            at = list.indexOf(now)
        }
        val items = Library.songs(list).map(Track::item)
        if (items.size != list.size) return
        if (p.currentMediaItemIndex + 1 < p.mediaItemCount) p.removeMediaItems(p.currentMediaItemIndex + 1, p.mediaItemCount)
        if (p.currentMediaItemIndex > 0) p.removeMediaItems(0, p.currentMediaItemIndex)
        p.addMediaItems(items.drop(at + 1))
        p.addMediaItems(0, items.take(at))
    }

    fun playNext(songs: List<Track>) = insert(songs, (player?.currentMediaItemIndex ?: 0) + 1)
    fun addLast(songs: List<Track>) = insert(songs, player?.mediaItemCount ?: 0)
    private fun insert(songs: List<Track>, at: Int) {
        val p = player ?: return
        if (p.mediaItemCount == 0) play(songs) else p.addMediaItems(at.coerceAtMost(p.mediaItemCount), songs.map(Track::item))
    }
    fun drop(at: Int) { player?.removeMediaItem(at) }
    fun move(from: Int, to: Int) { player?.run { if (to in 0 until mediaItemCount) moveMediaItem(from, to) } }
    fun clearUpcoming() { player?.run { if (currentMediaItemIndex + 1 < mediaItemCount) removeMediaItems(currentMediaItemIndex + 1, mediaItemCount) } }
}
