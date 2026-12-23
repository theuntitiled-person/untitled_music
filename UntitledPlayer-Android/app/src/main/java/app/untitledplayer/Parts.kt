package app.untitledplayer

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.PlaylistAdd
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Album
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.PlaylistPlay
import androidx.compose.material.icons.rounded.RemoveCircleOutline
import androidx.compose.material.icons.rounded.SpeakerGroup
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarBorder
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import java.io.File

fun timeText(seconds: Float): String {
    val s = maxOf(seconds.toInt(), 0)
    return if (s >= 3600) "%d:%02d:%02d".format(s / 3600, s % 3600 / 60, s % 60) else "%d:%02d".format(s / 60, s % 60)
}

fun lengthText(songs: List<Track>): String {
    val m = (songs.sumOf { it.seconds } / 60).toInt()
    val n = "${songs.size} ${if (songs.size == 1) "song" else "songs"}"
    return if (m < 60) "$n, $m min" else "$n, ${m / 60} hr ${m % 60} min"
}

// Room for the status bar and for the mini player and tabs
val pageBottom = 190.dp

@Composable fun Art(path: String?, modifier: Modifier, round: Int = 10, shape: Shape = RoundedCornerShape(round.dp)) {
    Box(modifier.clip(shape).background(Brush.linearGradient(listOf(Color(0xFF4D4D4D), Color(0xFF2B2B2B)))), Alignment.Center) {
        if (path == null) Icon(Icons.Rounded.MusicNote, null, Modifier.fillMaxSize(0.45f), tint = Color.White.copy(alpha = 0.4f))
        else AsyncImage(File(path), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
    }
}

fun logoFor(badge: String) = when (badge) { "Dolby Atmos" -> R.drawable.dolby; "Lossless" -> R.drawable.lossless; else -> null }

// The logo sits before the word, in the same color
@Composable fun Badge(text: String, size: Int, modifier: Modifier = Modifier) = Row(modifier, Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
    logoFor(text)?.let { Icon(painterResource(it), null, Modifier.height((size * 0.8f).dp), tint = Dim) }
    Text(text, fontSize = size.sp, fontWeight = FontWeight.SemiBold, color = Dim)
}

@Composable fun Heading(text: String, count: Int? = null, modifier: Modifier = Modifier) = Row(modifier.padding(horizontal = 18.dp), verticalAlignment = Alignment.Bottom) {
    Text(text, fontSize = 22.sp, fontWeight = FontWeight.Bold)
    if (count != null) Text("$count", Modifier.padding(start = 8.dp), fontSize = 20.sp, color = Color.White.copy(alpha = 0.3f))
}

@Composable fun BigTitle(text: String, modifier: Modifier = Modifier) = Text(text, modifier.padding(horizontal = 18.dp), fontSize = 34.sp, fontWeight = FontWeight.Bold)

@OptIn(ExperimentalFoundationApi::class)
@Composable fun Card(art: String?, title: String, subtitle: String, modifier: Modifier, round: Boolean = false, video: String? = null, menu: (@Composable (() -> Unit) -> Unit)? = null, open: () -> Unit) {
    var held by remember { mutableStateOf(false) }
    Column(modifier.combinedClickable(onLongClick = menu?.let { { held = true } }, onLongClickLabel = "Options", onClick = open),
        horizontalAlignment = if (round) Alignment.CenterHorizontally else Alignment.Start) {
        if (video != null) MovingArt(art, video, Modifier.fillMaxWidth().aspectRatio(1f), 10)
        else Art(art, Modifier.fillMaxWidth().aspectRatio(1f), shape = if (round) CircleShape else RoundedCornerShape(10.dp))
        Text(title, Modifier.padding(top = 7.dp), fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (subtitle.isNotEmpty()) Text(subtitle, fontSize = 14.sp, color = Dim, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (menu != null) DropdownMenu(held, { held = false }) { menu { held = false } }
    }
}


@Composable fun Choice(text: String, icon: ImageVector, tint: Color = Color.White, run: () -> Unit) =
    DropdownMenuItem({ Text(text, color = tint) }, run, leadingIcon = { Icon(icon, null, tint = tint) })

// Everything a song or album can do. "close" runs before each choice.
@Composable fun SongChoices(songs: List<Track>, playlist: Playlist? = null, close: () -> Unit, addTo: () -> Unit, delete: () -> Unit, levels: (() -> Unit)? = null) {
    val t = songs.singleOrNull()
    Choice("Play next", Icons.Rounded.PlaylistPlay) { close(); Playback.playNext(songs) }
    Choice("Add to queue", Icons.AutoMirrored.Rounded.QueueMusic) { close(); Playback.addLast(songs) }
    if (t != null) {
        val liked = Library.isFavorite(t)
        Choice(if (liked) "Remove favorite" else "Favorite", if (liked) Icons.Rounded.Star else Icons.Rounded.StarBorder) { close(); Library.toggleFavorite(t) }
    }
    Choice("Add to playlist", Icons.AutoMirrored.Rounded.PlaylistAdd) { close(); addTo() }
    if (t != null) {
        if (t.album.isNotEmpty()) Choice("Go to album", Icons.Rounded.Album) { close(); Router.open(Place.AlbumAt(t.album)) }
        Choice("Go to artist", Icons.Rounded.Person) { close(); Router.open(Place.Artist(t.filedUnder)) }
        if (levels != null && t.badge == ATMOS) Choice("Speaker levels", Icons.Rounded.SpeakerGroup) { close(); levels() }
        if (playlist != null) Choice("Remove from playlist", Icons.Rounded.RemoveCircleOutline, Pink) { close(); Library.remove(t, playlist) }
        if (Library.isCopy(t)) Choice("Delete from library", Icons.Rounded.Delete, Pink) { close(); delete() }
    }
}

@Composable fun SongMenu(songs: List<Track>, playlist: Playlist? = null, tint: Color = Color.White, levels: (() -> Unit)? = null) {
    var open by remember { mutableStateOf(false) }
    var adding by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf(false) }
    Box {
        IconButton({ open = true }) { Icon(Icons.Rounded.MoreHoriz, "More", tint = tint) }
        DropdownMenu(open, { open = false }) { SongChoices(songs, playlist, { open = false }, { adding = true }, { deleting = true }, levels) }
    }
    if (adding) AddToPlaylist(songs) { adding = false }
    if (deleting) Ask("Delete ${songs.first().title}?", "The copy inside the app is permanently removed.", "Delete", { deleting = false }) { Library.delete(songs.first()) }
}

@Composable fun SongRow(t: Track, number: Int? = null, playlist: Playlist? = null, play: () -> Unit) {
    val on = Playback.current?.id == t.id
    Row(Modifier.fillMaxWidth().clickable(onClickLabel = "Play", onClick = play).padding(start = 18.dp, end = 6.dp, top = 5.dp, bottom = 5.dp), verticalAlignment = Alignment.CenterVertically) {
        if (number != null) Box(Modifier.width(28.dp), Alignment.Center) {
            if (on) Icon(Icons.Rounded.GraphicEq, "Playing", tint = Pink) else Text("$number", color = Dim, fontSize = 15.sp)
        } else Box(contentAlignment = Alignment.Center) {
            Art(t.art, Modifier.size(50.dp), 8)
            if (on) Icon(Icons.Rounded.GraphicEq, "Playing", Modifier.background(Color.Black.copy(alpha = 0.55f), CircleShape).padding(5.dp), tint = Pink)
        }
        Column(Modifier.weight(1f).padding(horizontal = 14.dp)) {
            Text(t.title, fontSize = 17.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(t.artist, fontSize = 15.sp, color = Dim, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Text(timeText(t.seconds.toFloat()), fontSize = 12.sp, color = Color.White.copy(alpha = 0.4f))
        SongMenu(listOf(t), playlist)
    }
}

@Composable fun BackButton(modifier: Modifier = Modifier) =
    IconButton(Router::back, modifier.padding(6.dp).background(Color.Black.copy(alpha = 0.35f), CircleShape)) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, "Back") }

@Composable fun Ask(title: String, text: String, yes: String, close: () -> Unit, run: () -> Unit) = AlertDialog(
    close, { TextButton({ close(); run() }) { Text(yes) } }, dismissButton = { TextButton(close) { Text("Cancel") } },
    title = { Text(title) }, text = { Text(text) },
)

@Composable fun Note(text: String, close: () -> Unit) = AlertDialog(close, { TextButton(close) { Text("OK") } }, text = { Text(text) })

@Composable fun NameBox(title: String, start: String, close: () -> Unit, done: (String) -> Unit) {
    var name by remember { mutableStateOf(start) }
    AlertDialog(close, { TextButton({ close(); done(name) }, enabled = name.isNotBlank()) { Text("Save") } },
        dismissButton = { TextButton(close) { Text("Cancel") } }, title = { Text(title) },
        text = { OutlinedTextField(name, { name = it }, label = { Text("Name") }, singleLine = true) })
}

@Composable fun AddToPlaylist(songs: List<Track>, close: () -> Unit) {
    var naming by remember { mutableStateOf(false) }
    if (naming) NameBox("New playlist", "", close) { Library.newPlaylist(it, songs) }
    else AlertDialog(close, { TextButton(close) { Text("Cancel") } }, title = { Text("Add to playlist") }, text = {
        LazyColumn {
            item { PickRow("New playlist", Icons.Rounded.Add) { naming = true } }
            items(Library.playlists, { it.id }) { p -> PickRow(p.name, Icons.AutoMirrored.Rounded.QueueMusic) { Library.add(songs, p); close() } }
        }
    })
}

@Composable private fun PickRow(text: String, icon: ImageVector, run: () -> Unit) =
    Row(Modifier.fillMaxWidth().clickable(onClick = run).padding(vertical = 13.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        Icon(icon, null, tint = Pink); Text(text, fontSize = 17.sp, color = Color.White)
    }

@Composable fun Empty(title: String, text: String, modifier: Modifier = Modifier, buttons: @Composable () -> Unit = {}) =
    Column(modifier.fillMaxWidth().padding(PaddingValues(32.dp)), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
        Icon(Icons.Rounded.MusicNote, null, Modifier.size(52.dp), tint = Dim)
        Text(title, fontSize = 22.sp, fontWeight = FontWeight.Bold)
        Text(text, color = Dim, textAlign = TextAlign.Center)
        buttons()
    }
