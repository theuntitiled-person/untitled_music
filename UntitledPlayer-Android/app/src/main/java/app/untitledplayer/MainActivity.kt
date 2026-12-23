package app.untitledplayer

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.FastForward
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog

val Pink = Color(0xFFFF375F)
val Dim = Color.White.copy(alpha = 0.6f)

class MainActivity : ComponentActivity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val clear = SystemBarStyle.dark(Color.Transparent.toArgb())
        enableEdgeToEdge(clear, clear)
        setContent {
            MaterialTheme(darkColorScheme(secondaryContainer = Color(0xFF3A3A3C), 
                primary = Pink, onPrimary = Color.White, background = Color.Black, surface = Color.Black, onBackground = Color.White,
                onSurface = Color.White, onSurfaceVariant = Dim, surfaceContainer = Color(0xFF1C1C1E), surfaceContainerLow = Color(0xFF1C1C1E),
                surfaceContainerHigh = Color(0xFF242426), surfaceContainerHighest = Color(0xFF2C2C2E),
            )) { Surface(Modifier.fillMaxSize(), color = Color.Black) { Shell() } }
        }
    }
    override fun onStart() { super.onStart(); Playback.connect(this) }
    override fun onStop() { Playback.disconnect(); super.onStop() }
}

sealed interface Place {
    data class AlbumAt(val name: String) : Place
    data class Artist(val name: String) : Place
    data class List(val id: String) : Place
    data class Genre(val name: String) : Place
    data class Mix(val name: String, val songs: kotlin.collections.List<String>) : Place
    data object Songs : Place
    data object Genres : Place
    data object Favorites : Place
    data object Atmos : Place
}

// Each tab keeps its own trail of open pages
object Router {
    var tab by mutableStateOf("Home")
    var player by mutableStateOf(false)
    val trails = mutableStateMapOf<String, List<Place>>()
    val trail get() = trails[tab].orEmpty()

    fun open(p: Place) {
        if (tab == "Settings" && p != Place.Atmos) tab = "Library"
        if (trail.lastOrNull() != p) trails[tab] = trail + p
        player = false
    }
    fun back() { trails[tab] = trail.dropLast(1) }
}

@Composable fun Shell() {
    val saved = rememberSaveableStateHolder()
    BackHandler(Router.trail.isNotEmpty()) { Router.back() }
    BackHandler(Router.trail.isEmpty() && Router.tab != "Home") { Router.tab = "Home" }
    val context = LocalContext.current
    LaunchedEffect(Library.byId) { Playback.restore(context) }
    Box(Modifier.fillMaxSize()) {
        AnimatedContent(Router.tab to Router.trail, transitionSpec = { fadeIn() togetherWith fadeOut() }, label = "page") { (tab, trail) ->
            saved.SaveableStateProvider("$tab ${trail.size} ${trail.lastOrNull()}") {
                when (val p = trail.lastOrNull()) {
                    null -> when (tab) {
                        "Home" -> HomePage()
                        "Library" -> LibraryPage()
                        "Search" -> SearchPage()
                        else -> SettingsPage()
                    }
                    is Place.AlbumAt -> AlbumPage(p.name)
                    is Place.Artist -> ArtistPage(p.name)
                    is Place.List -> PlaylistPage(p.id)
                    is Place.Genre -> SongsPage(p.name, Library.tracks.filter { it.genre == p.name })
                    is Place.Mix -> SongsPage(p.name, Library.songs(p.songs))
                    Place.Songs -> SongsPage("All songs", Library.tracks)
                    Place.Favorites -> SongsPage("Favorites", Library.songs(Library.favorites))
                    Place.Genres -> GenresPage()
                    Place.Atmos -> AtmosPage()
                }
            }
        }
        StatusShade()
        Column(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth()
                .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.85f))))
                .navigationBarsPadding().padding(horizontal = 14.dp).padding(top = 20.dp, bottom = 8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Playback.current?.let { MiniPlayer(it) }
            Tabs()
        }
        AnimatedVisibility(Router.player && Playback.current != null, enter = slideInVertically { it }, exit = slideOutVertically { it }) {
            BackHandler { Router.player = false }
            CompositionLocalProvider(LocalInPlayer provides true) { Playback.current?.let { NowPlaying(it) } }
        }
    }
    if (Library.addingCover) Dialog({}) {
        Row(Modifier.floating(20).padding(24.dp), Arrangement.spacedBy(18.dp), Alignment.CenterVertically) { CircularProgressIndicator(); Text("Adding the cover") }
    }
    Playback.problem?.let { Note(it) { Playback.problem = null } }
}

private val bar = Color(0xF2202022)
private fun Modifier.floating(round: Int) = shadow(12.dp, RoundedCornerShape(round.dp)).clip(RoundedCornerShape(round.dp))
    .background(bar).border(0.5.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(round.dp))

// Keeps the clock readable over bright covers and scrolled pages
@Composable fun StatusShade() = Box(Modifier.fillMaxWidth().height(WindowInsets.statusBars.asPaddingValues().calculateTopPadding() + 14.dp)
    .background(Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.7f), 0.65f to Color.Black.copy(alpha = 0.45f), 1f to Color.Transparent)))

@Composable private fun Tabs() {
    Row(Modifier.fillMaxWidth().floating(32).padding(5.dp)) {
        listOf("Home" to Icons.Rounded.Home, "Library" to Icons.Rounded.LibraryMusic,
            "Settings" to Icons.Rounded.Settings, "Search" to Icons.Rounded.Search).forEach { (name, icon) -> TabButton(name, icon, Modifier.weight(1f)) }
    }
}

@Composable private fun TabButton(name: String, icon: ImageVector, m: Modifier) {
    val on = Router.tab == name
    Column(
        m.clip(RoundedCornerShape(27.dp)).background(if (on) Color.White.copy(alpha = 0.1f) else Color.Transparent)
            .clickable(role = Role.Tab) { if (on) Router.trails[name] = emptyList() else Router.tab = name }
            .semantics { selected = on }.padding(vertical = 7.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Icon(icon, null, Modifier.size(25.dp), tint = if (on) Pink else Color.White)
        Text(name, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = if (on) Pink else Color.White)
    }
}

@Composable private fun MiniPlayer(t: Track) {
    var moved = 0f
    Row(
        Modifier.fillMaxWidth().floating(26).clickable(onClickLabel = "Open Now Playing") { Router.player = true }
            // Swipe across to change songs
            .pointerInput(Unit) {
                detectHorizontalDragGestures(onDragStart = { moved = 0f }, onDragEnd = {
                    if (moved < -80) Playback.next() else if (moved > 80) Playback.back()
                }) { _, by -> moved += by }
            }.padding(start = 10.dp, end = 6.dp, top = 6.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Art(t.art, Modifier.size(40.dp), 9)
        Column(Modifier.weight(1f).padding(horizontal = 11.dp)) {
            Text(t.title, fontWeight = FontWeight.SemiBold, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(t.artist, color = Dim, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        IconButton(Playback::toggle) {
            Icon(if (Playback.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, if (Playback.isPlaying) "Pause" else "Play", Modifier.size(30.dp))
        }
        IconButton(Playback::next) { Icon(Icons.Rounded.FastForward, "Next", Modifier.size(28.dp)) }
    }
}
