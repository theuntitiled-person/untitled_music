package app.untitledplayer

import android.content.Context
import android.graphics.Matrix
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import android.view.TextureView
import androidx.annotation.OptIn
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import coil3.compose.AsyncImage

// True inside Now Playing, so covers on the page hidden behind it can rest
val LocalInPlayer = compositionLocalOf { false }

// Phones can only play a few videos at once. Small covers wait for a free place; big ones always play.
private object Places {
    const val MOST = 3
    var used by mutableIntStateOf(0)
}

// A cover that moves if it has a video or GIF, with the still picture underneath until it starts
@Composable fun MovingArt(still: String?, moving: String?, modifier: Modifier, round: Int = 0, big: Boolean = false) {
    val shape: Shape = RoundedCornerShape(round.dp)
    val context = LocalContext.current
    val calm = remember {
        context.getSystemService(PowerManager::class.java).isPowerSaveMode ||
            Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    }
    val life by LocalLifecycleOwner.current.lifecycle.currentStateAsState()
    val seen = life.isAtLeast(Lifecycle.State.STARTED) && (LocalInPlayer.current || !Router.player)
    Box(modifier.clip(shape)) {
        Art(still, Modifier.fillMaxSize(), 0)
        if (moving != null && !calm && seen) key(moving) {
            if (moving.endsWith(GIF)) AsyncImage(Uri.parse(moving.removeSuffix(GIF)), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            else {
                var mine by remember { mutableStateOf(big) }
                val free = Places.used < Places.MOST
                if (mine || free) {
                    if (!big) DisposableEffect(Unit) { mine = true; Places.used++; onDispose { Places.used-- } }
                    LoopingVideo(moving)
                }
            }
        }
    }
}

@OptIn(UnstableApi::class)
@Composable private fun LoopingVideo(address: String) {
    val context = LocalContext.current
    var ready by remember { mutableStateOf(false) }
    var broken by remember { mutableStateOf(false) }
    if (broken) return
    val view = remember { TextureView(context).apply { isOpaque = false } }
    DisposableEffect(address) {
        val player = player(context)
        var size = VideoSize.UNKNOWN
        fun fit() {
            val w = view.width.toFloat(); val h = view.height.toFloat()
            if (w == 0f || h == 0f || size.width == 0 || size.height == 0) return
            // Fills the space and trims what sticks out
            val shape = size.width * size.pixelWidthHeightRatio / size.height
            val k = maxOf(w / (h * shape), h * shape / w)
            view.setTransform(Matrix().apply { if (shape > w / h) setScale(k, 1f, w / 2, h / 2) else setScale(1f, w / shape / h, w / 2, h / 2) })
        }
        val resized = android.view.View.OnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> fit() }
        view.addOnLayoutChangeListener(resized)
        player.addListener(object : Player.Listener {
            override fun onVideoSizeChanged(s: VideoSize) { size = s; fit() }
            override fun onRenderedFirstFrame() { ready = true }
            // The still cover stays when a phone can't play the video
            override fun onPlayerError(e: PlaybackException) { broken = true }
        })
        player.setVideoTextureView(view)
        player.setMediaItem(MediaItem.fromUri(address))
        player.prepare()
        player.play()
        onDispose { view.removeOnLayoutChangeListener(resized); player.release() }
    }
    AndroidView({ view }, Modifier.fillMaxSize().alpha(if (ready) 1f else 0f))
}

@OptIn(UnstableApi::class)
private fun player(c: Context): ExoPlayer = ExoPlayer.Builder(c, DefaultRenderersFactory(c).setEnableDecoderFallback(true))
    // Cover videos can be huge, so little is kept in memory
    .setLoadControl(DefaultLoadControl.Builder().setTargetBufferBytes(12 shl 20).setPrioritizeTimeOverSizeThresholds(false).build())
    .build().apply {
        trackSelectionParameters = trackSelectionParameters.buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true).build()
        repeatMode = Player.REPEAT_MODE_ONE
        volume = 0f
    }
