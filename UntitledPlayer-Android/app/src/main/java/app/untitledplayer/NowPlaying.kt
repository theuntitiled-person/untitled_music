package app.untitledplayer

import android.content.Context
import android.media.AudioManager
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.FastForward
import androidx.compose.material.icons.rounded.FastRewind
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.KeyboardArrowUp
import androidx.compose.material.icons.rounded.Lyrics
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Repeat
import androidx.compose.material.icons.rounded.RepeatOne
import androidx.compose.material.icons.rounded.Shuffle
import androidx.compose.material.icons.rounded.SpeakerGroup
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarBorder
import androidx.compose.material.icons.rounded.VolumeMute
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.media3.common.Player
import androidx.mediarouter.app.SystemOutputSwitcherDialogController
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@Composable fun NowPlaying(t: Track) {
    val tint by animateColorAsState(Color(t.tint), label = "tint")
    var lyrics by remember { mutableStateOf(false) }
    var queue by remember { mutableStateOf(false) }
    var levels by remember { mutableStateOf(false) }
    val drop = remember { Animatable(0f) }
    val scope = rememberCoroutineScope()
    // The time only needs to move while someone can see it
    LaunchedEffect(Unit) { while (true) { Playback.tick(); delay(200) } }
    Box(Modifier.fillMaxSize().offset { IntOffset(0, drop.value.toInt()) }.background(tint)
        // Stops taps falling through to the page behind
        .clickable(remember { MutableInteractionSource() }, null) {}
        .pointerInput(Unit) {
            detectVerticalDragGestures(onDragEnd = {
                if (drop.value > size.height / 6) Router.player = false else scope.launch { drop.animateTo(0f) }
            }, onDragCancel = { scope.launch { drop.animateTo(0f) } }) { _, by -> scope.launch { drop.snapTo(maxOf(drop.value + by, 0f)) } }
        }) {
        Box(Modifier.fillMaxWidth().fillMaxHeight(0.64f)) {
            MovingArt(t.bigArt, t.bigVideo, Modifier.fillMaxSize(), big = true)
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.55f to Color.Transparent, 1f to tint)))
        }
        StatusShade()
        Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(horizontal = 28.dp).padding(bottom = 10.dp), Arrangement.spacedBy(14.dp)) {
            Box(Modifier.align(Alignment.CenterHorizontally).padding(top = 6.dp).size(44.dp, 5.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.5f)))
            Spacer(Modifier.weight(1f))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(t.title, fontSize = 23.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(t.artist, fontSize = 20.sp, color = Color.White.copy(alpha = 0.7f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                val liked = Library.isFavorite(t)
                IconButton({ Library.toggleFavorite(t) }) {
                    Icon(if (liked) Icons.Rounded.Star else Icons.Rounded.StarBorder, if (liked) "Remove favorite" else "Favorite", Modifier.size(28.dp), tint = if (liked) Pink else Color.White)
                }
                SongMenu(listOf(t), levels = { levels = true })
            }
            TimeBar(t)
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(38.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
                Big(Icons.Rounded.FastRewind, "Previous", 46, Playback::back)
                Big(if (Playback.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, if (Playback.isPlaying) "Pause" else "Play", 68, Playback::toggle)
                Big(Icons.Rounded.FastForward, "Next", 46, Playback::next)
            }
            VolumeRow()
            val context = LocalContext.current
            // Two on each side, so the speaker button stays in the middle
            Row(Modifier.fillMaxWidth()) {
                Foot(Icons.Rounded.Lyrics, "Lyrics") { lyrics = true }
                Foot(Icons.Rounded.Shuffle, "Shuffle", Playback.shuffle, Playback::toggleShuffle)
                Foot(Icons.Rounded.SpeakerGroup, "Choose speaker") {
                    if (!SystemOutputSwitcherDialogController.showDialog(context)) Playback.problem = "This phone doesn't have a speaker switcher. You can choose a speaker in Bluetooth settings."
                }
                Foot(if (Playback.repeat == Player.REPEAT_MODE_ONE) Icons.Rounded.RepeatOne else Icons.Rounded.Repeat,
                    listOf("Repeat off", "Repeat one", "Repeat all")[Playback.repeat], Playback.repeat != Player.REPEAT_MODE_OFF, Playback::nextRepeat)
                Foot(Icons.AutoMirrored.Rounded.QueueMusic, "Queue") { queue = true }
            }
        }
        AnimatedVisibility(lyrics, enter = slideInVertically { it }, exit = slideOutVertically { it }) {
            BackHandler { lyrics = false }
            LyricsPage(t, tint) { lyrics = false }
        }
        AnimatedVisibility(queue, enter = slideInVertically { it }, exit = slideOutVertically { it }) {
            BackHandler { queue = false }
            QueuePage { queue = false }
        }
        AnimatedVisibility(levels, enter = slideInVertically { it }, exit = slideOutVertically { it }) {
            BackHandler { levels = false }
            Column(Modifier.fillMaxSize().background(Color(0xFF161618)).clickable(remember { MutableInteractionSource() }, null) {}.statusBarsPadding().navigationBarsPadding()) {
                Row(Modifier.padding(end = 8.dp, top = 8.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Heading("Speaker levels", modifier = Modifier.weight(1f))
                    IconButton({ levels = false }) { Icon(Icons.Rounded.Close, "Close speaker levels") }
                }
                Column(Modifier.verticalScroll(rememberScrollState())) { SpeakerRows() }
            }
        }
    }
}

@Composable private fun Big(icon: ImageVector, label: String, size: Int, run: () -> Unit) =
    IconButton(run, Modifier.size(72.dp)) { Icon(icon, label, Modifier.size(size.dp)) }

@Composable private fun androidx.compose.foundation.layout.RowScope.Foot(icon: ImageVector, label: String, on: Boolean = false, run: () -> Unit) =
    Box(Modifier.weight(1f), Alignment.Center) { IconButton(run) { Icon(icon, label, tint = if (on) Pink else Color.White.copy(alpha = 0.85f)) } }

@Composable private fun TimeBar(t: Track) {
    var held by remember(t.id) { mutableStateOf<Float?>(null) }
    val total = t.seconds.toFloat()
    val now = held ?: Playback.time.coerceIn(0f, maxOf(total, 0f))
    Column {
        Slide(if (total > 0) now / total else 0f, "Song position", { held = it * total }) { Playback.seek(it * total); held = null }
        Box(Modifier.fillMaxWidth()) {
            Text(timeText(now), fontSize = 12.sp, color = Dim)
            Badge(t.badge, 12, Modifier.align(Alignment.Center))
            Text("-" + timeText(total - now), Modifier.align(Alignment.CenterEnd), fontSize = 12.sp, color = Dim)
        }
    }
}

@Composable private fun Slide(value: Float, label: String, change: (Float) -> Unit, done: (Float) -> Unit) {
    var held by remember { mutableStateOf(false) }
    val tall by animateFloatAsState(if (held) 12f else 7f, label = "bar")
    val move by rememberUpdatedState(change)
    val end by rememberUpdatedState(done)
    Box(Modifier.fillMaxWidth().height(26.dp)
        .semantics { contentDescription = label; progressBarRangeInfo = ProgressBarRangeInfo(value, 0f..1f); setProgress { end(it); true } }
        .pointerInput(Unit) {
            awaitEachGesture {
                val down = awaitFirstDown()
                down.consume()
                held = true
                var at = (down.position.x / size.width).coerceIn(0f, 1f)
                move(at)
                drag(down.id) { it.consume(); at = (it.position.x / size.width).coerceIn(0f, 1f); move(at) }
                held = false
                end(at)
            }
        }, Alignment.CenterStart) {
        Box(Modifier.fillMaxWidth().height(tall.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.25f))) {
            Box(Modifier.fillMaxWidth(value.coerceIn(0f, 1f)).fillMaxHeight().background(Color.White))
        }
    }
}

@Composable private fun VolumeRow() {
    val audio = LocalContext.current.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    val top = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).toFloat()
    var level by remember { mutableFloatStateOf(audio.getStreamVolume(AudioManager.STREAM_MUSIC) / top) }
    var held by remember { mutableStateOf(false) }
    // Follows the phone's own volume buttons
    LaunchedEffect(held) { while (!held) { level = audio.getStreamVolume(AudioManager.STREAM_MUSIC) / top; delay(400) } }
    fun set(v: Float) { level = v; audio.setStreamVolume(AudioManager.STREAM_MUSIC, Math.round(v * top), 0) }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(Icons.Rounded.VolumeMute, null, Modifier.size(18.dp), tint = Dim)
        Box(Modifier.weight(1f)) { Slide(level, "Volume", { held = true; set(it) }) { set(it); held = false } }
        Icon(Icons.AutoMirrored.Rounded.VolumeUp, null, Modifier.size(18.dp), tint = Dim)
    }
}

@Composable private fun LyricsPage(t: Track, tint: Color, close: () -> Unit) {
    var lines by remember(t.id) { mutableStateOf<List<LyricLine>?>(null) }
    LaunchedEffect(t.id, t.lyrics) { lines = withContext(Dispatchers.IO) { if (t.lyrics == null) emptyList() else Library.lyrics(t) } }
    val words = lines.orEmpty()
    val now by remember(words) { derivedStateOf { words.indexOfLast { it.time != null && it.time <= Playback.time + 0.15f } } }
    val list = rememberLazyListState()
    // Leaves the list alone while a finger is scrolling it
    LaunchedEffect(now, words) {
        if (now >= 0 && !list.isScrollInProgress) list.animateScrollToItem(now, -list.layoutInfo.viewportSize.height / 3)
    }
    Column(Modifier.fillMaxSize().background(tint).background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.35f))))
        .clickable(remember { MutableInteractionSource() }, null) {}.statusBarsPadding().navigationBarsPadding()) {
        Row(Modifier.padding(start = 20.dp, end = 8.dp, top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Art(t.art, Modifier.size(48.dp), 8)
            Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
                Text(t.title, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(t.artist, color = Dim, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            IconButton(close) { Icon(Icons.Rounded.Close, "Close lyrics") }
        }
        Box(Modifier.weight(1f), Alignment.Center) {
            if (lines?.isEmpty() == true) Empty("No lyrics", "Put a .lrc file with the same name next to the song, then tap Look for new songs in Settings.")
            LazyColumn(Modifier.fillMaxSize(), list, PaddingValues(horizontal = 26.dp, vertical = 30.dp), verticalArrangement = Arrangement.spacedBy(22.dp)) {
                itemsIndexed(words) { i, line ->
                    val lit = line.time == null || i == now
                    val glow by animateFloatAsState(if (lit) 1f else 0.4f, label = "line")
                    Text(line.text, Modifier.fillMaxWidth()
                        .graphicsLayer { alpha = glow; val k = if (i == now) 1f + (glow - 0.4f) * 0.05f else 1f; scaleX = k; scaleY = k; transformOrigin = TransformOrigin(0f, 0.5f) }
                        .clickable(remember { MutableInteractionSource() }, null, enabled = line.time != null) { line.time?.let { Playback.seek(it.toFloat()) } },
                        fontSize = 28.sp, lineHeight = 34.sp, fontWeight = FontWeight.Bold)
                }
            }
        }
        Column(Modifier.padding(horizontal = 28.dp).padding(top = 12.dp)) {
            TimeBar(t)
            Row(Modifier.fillMaxWidth(), Arrangement.Center) {
                Big(Icons.Rounded.FastRewind, "Previous", 34, Playback::back)
                Big(if (Playback.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, if (Playback.isPlaying) "Pause" else "Play", 48, Playback::toggle)
                Big(Icons.Rounded.FastForward, "Next", 34, Playback::next)
            }
        }
    }
}

@Composable private fun QueuePage(close: () -> Unit) {
    val list = rememberLazyListState(maxOf(Playback.index - 1, 0))
    Column(Modifier.fillMaxSize().background(Color(0xFF161618)).clickable(remember { MutableInteractionSource() }, null) {}.statusBarsPadding().navigationBarsPadding()) {
        Row(Modifier.padding(start = 0.dp, end = 8.dp, top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Heading("Queue", modifier = Modifier.weight(1f))
            TextButton(Playback::clearUpcoming) { Text("Clear upcoming") }
            IconButton(close) { Icon(Icons.Rounded.Close, "Close queue") }
        }
        LazyColumn(Modifier.weight(1f), list, PaddingValues(vertical = 10.dp)) {
            itemsIndexed(Playback.queue) { i, id ->
                val t = Library.byId[id] ?: return@itemsIndexed
                val on = i == Playback.index
                Row(Modifier.fillMaxWidth().clickable { Playback.jump(i) }.padding(start = 18.dp, end = 4.dp, top = 4.dp, bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                    Art(t.art, Modifier.size(42.dp), 7)
                    Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
                        Text(t.title, color = if (on) Pink else Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(t.artist, color = Dim, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    if (!on) {
                        IconButton({ Playback.move(i, i - 1) }, enabled = i > 0) { Icon(Icons.Rounded.KeyboardArrowUp, "Move up", tint = Dim) }
                        IconButton({ Playback.move(i, i + 1) }, enabled = i < Playback.queue.lastIndex) { Icon(Icons.Rounded.KeyboardArrowDown, "Move down", tint = Dim) }
                        IconButton({ Playback.drop(i) }) { Icon(Icons.Rounded.Close, "Remove", tint = Dim) }
                    }
                }
            }
        }
    }
}
