package app.untitledplayer

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.rounded.PlaylistAdd
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.CreateNewFolder
import androidx.compose.material.icons.rounded.CropPortrait
import androidx.compose.material.icons.rounded.CropSquare
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.FileDownload
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.KeyboardArrowUp
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Shuffle
import androidx.compose.material.icons.rounded.SpeakerGroup
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import android.net.Uri
import java.time.LocalDate
import kotlin.random.Random

@Composable fun page() = PaddingValues(top = WindowInsets.statusBars.asPaddingValues().calculateTopPadding() + 18.dp, bottom = pageBottom)

private class Adders(val folder: () -> Unit, val files: () -> Unit)

@Composable private fun adders(): Adders {
    val folder = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { if (it != null) Library.addFolder(it) }
    val files = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { if (it.isNotEmpty()) Library.addFiles(it) }
    return Adders({ folder.launch(null) }, { files.launch(arrayOf("*/*")) })
}

@Composable private fun NoMusic() {
    val add = adders()
    if (Library.loading) Empty("Reading your music", "One moment.")
    else Empty("No music yet", "Choose the folder your songs are in. Lyrics (.lrc files) next to them are found too.") {
        Button(add.folder) { Text("Choose a folder") }
        TextButton(add.files) { Text("Or add single files") }
    }
}

// Home

@Composable fun HomePage() {
    val day = LocalDate.now().toEpochDay()
    // Chosen once a day, so the page doesn't change while you use it
    val picks = remember(Library.albums, day) { Library.albums.filter { it.name.isNotEmpty() }.shuffled(Random(day)).sortedBy { it.mover == null }.take(3) }
    val mixes = remember(Library.tracks, day) { mixes(day) }
    val recent = remember(Library.plays, Library.tracks) { Library.songs(Library.plays.entries.sortedByDescending { it.value.last }.map { it.key }).take(12) }
    val fresh = remember(Library.albums) { Library.albums.sortedByDescending { it.added }.take(12) }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = page(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item { BigTitle("Home") }
        if (Library.tracks.isEmpty()) { item { NoMusic() }; return@LazyColumn }
        shelf("Top picks for you", picks) { PickCard(it) }
        shelf("Made for you", mixes) { m ->
            Card(m.second.firstOrNull()?.art, m.first, "${m.second.size} songs", Modifier.width(170.dp)) { Router.open(Place.Mix(m.first, m.second.map { it.id })) }
        }
        shelf("Recently played", recent) { t -> Card(t.art, t.title, t.artist, Modifier.width(142.dp)) { Playback.play(recent, recent.indexOf(t)) } }
        shelf("Recently added", fresh) { a -> Card(a.first.art, a.title, a.artist, Modifier.width(142.dp)) { Router.open(Place.AlbumAt(a.name)) } }
    }
}

private fun <T> LazyListScope.shelf(title: String, things: List<T>, count: Int? = null, card: @Composable (T) -> Unit) {
    if (things.isEmpty()) return
    item(title) {
        Column(Modifier.padding(top = 8.dp)) {
            Heading(title, count)
            LazyRow(Modifier.padding(top = 12.dp), contentPadding = PaddingValues(horizontal = 18.dp), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                items(things) { card(it) }
            }
        }
    }
}

private fun mixes(day: Long): List<Pair<String, List<Track>>> {
    fun pick(songs: List<Track>, name: String) = songs.shuffled(Random(day + name.hashCode())).take(25)
    val made = mutableListOf<Pair<String, List<Track>>>()
    val loved = Library.songs((Library.favorites + Library.plays.entries.sortedByDescending { it.value.count }.take(30).map { it.key }).distinct())
    if (loved.size >= 5) made += "Favorites mix" to pick(loved, "favorites")
    val unheard = Library.tracks.filter { it.id !in Library.plays }
    if (unheard.size >= 5) made += "Not played yet" to pick(unheard, "unheard")
    Library.tracks.groupBy { it.filedUnder }.filter { it.value.size >= 5 }.entries.sortedByDescending { it.value.size }.take(5)
        .forEach { made += "${it.key} mix" to pick(it.value, it.key) }
    return made
}

@Composable private fun PickCard(a: Album) {
    val t = a.mover ?: a.first
    val tint = Color(t.tint)
    // A banner fills the card; a square cover sits at the top and melts into its color
    val tall = t.tall
    val height = if (tall) 374.dp else 280.dp
    val plays = a.tracks.sumOf { Library.plays[it.id]?.count ?: 0 }
    Box(Modifier.size(280.dp, 374.dp).clip(RoundedCornerShape(20.dp)).background(tint).clickable { Router.open(Place.AlbumAt(a.name)) }) {
        MovingArt(t.bigArt, t.bannerVideo ?: t.video, Modifier.size(280.dp, height))
        Box(Modifier.size(280.dp, height).background(Brush.verticalGradient(0.55f to Color.Transparent, (if (tall) 0.85f else 1f) to tint)))
        Row(Modifier.align(Alignment.BottomStart).padding(16.dp), verticalAlignment = Alignment.Bottom) {
            Column(Modifier.weight(1f)) {
                Text(if (plays == 0) "Not played yet" else if (plays >= 10) "One of your favorites" else "Keep listening", fontSize = 13.sp, color = Color.White.copy(alpha = 0.75f))
                Text(a.title, fontSize = 20.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(listOf(a.artist, a.first.year).filter { it.isNotEmpty() }.joinToString(" · "), fontSize = 15.sp, color = Color.White.copy(alpha = 0.75f), maxLines = 1)
            }
            IconButton({ Playback.play(a.tracks) }, Modifier.background(Color.White.copy(alpha = 0.2f), CircleShape)) { Icon(Icons.Rounded.PlayArrow, "Play ${a.title}") }
        }
    }
}

// Library

@Composable fun LibraryPage() {
    val add = adders()
    var naming by remember { mutableStateOf(false) }
    LazyVerticalGrid(GridCells.Adaptive(150.dp), Modifier.fillMaxSize(), contentPadding = page(),
        horizontalArrangement = Arrangement.spacedBy(0.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
        item(span = { GridItemSpan(maxLineSpan) }) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                BigTitle("Library", Modifier.weight(1f))
                IconButton({ naming = true }) { Icon(Icons.AutoMirrored.Rounded.PlaylistAdd, "New playlist", tint = Pink) }
                IconButton(add.files) { Icon(Icons.Rounded.FileDownload, "Add files", tint = Pink) }
                IconButton(add.folder, Modifier.padding(end = 8.dp)) { Icon(Icons.Rounded.CreateNewFolder, "Add a folder", tint = Pink) }
            }
        }
        if (Library.tracks.isEmpty()) { item(span = { GridItemSpan(maxLineSpan) }) { NoMusic() }; return@LazyVerticalGrid }
        item(span = { GridItemSpan(maxLineSpan) }) {
            Column(Modifier.padding(horizontal = 18.dp).clip(RoundedCornerShape(14.dp)).background(Color.White.copy(alpha = 0.07f))) {
                LinkRow("Favorites", Icons.Rounded.Star) { Router.open(Place.Favorites) }
                HorizontalDivider(Modifier.padding(start = 52.dp), color = Color.White.copy(alpha = 0.1f))
                LinkRow("All songs", Icons.Rounded.MusicNote) { Router.open(Place.Songs) }
                HorizontalDivider(Modifier.padding(start = 52.dp), color = Color.White.copy(alpha = 0.1f))
                LinkRow("Genres", Icons.Rounded.LibraryMusic) { Router.open(Place.Genres) }
            }
        }
        if (Library.playlists.isNotEmpty()) item(span = { GridItemSpan(maxLineSpan) }) {
            Column {
                Heading("Playlists", Library.playlists.size)
                LazyRow(Modifier.padding(top = 12.dp), contentPadding = PaddingValues(horizontal = 18.dp), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    items(Library.playlists, { it.id }) { p ->
                        val songs = Library.songs(p.songs)
                        Card(songs.firstOrNull()?.art, p.name, "${songs.size} songs", Modifier.width(142.dp)) { Router.open(Place.List(p.id)) }
                    }
                }
            }
        }
        item(span = { GridItemSpan(maxLineSpan) }) {
            Column {
                Heading("Artists", Library.artists.size)
                LazyRow(Modifier.padding(top = 12.dp), contentPadding = PaddingValues(horizontal = 18.dp), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    items(Library.artists) { a ->
                        Card(Library.tracks.firstOrNull { it.filedUnder == a }?.art, a, "", Modifier.width(98.dp), true) { Router.open(Place.Artist(a)) }
                    }
                }
            }
        }
        item(span = { GridItemSpan(maxLineSpan) }) { Heading("Albums", Library.albums.size) }
        items(Library.albums, { it.name }) { AlbumCard(it, Modifier.padding(horizontal = 12.dp)) }
    }
    if (naming) NameBox("New playlist", "", { naming = false }) { Library.newPlaylist(it) }
}

// Asks for a picture, GIF or video, then uses it for "album" (square) or "banner" (tall)
@Composable private fun coverPicker(a: Album): (String) -> Unit {
    var kind by rememberSaveable { mutableStateOf("album") }
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { if (it != null) Library.setCover(kind, a.name, it) }
    return { kind = it; pick.launch(arrayOf("image/*", "video/*")) }
}

@Composable private fun CoverChoices(a: Album, close: () -> Unit, pick: (String) -> Unit) {
    Choice("Square cover (library)", Icons.Rounded.CropSquare) { close(); pick("album") }
    Choice("Banner cover (album page)", Icons.Rounded.CropPortrait) { close(); pick("banner") }
    if (Library.hasOwnCovers(a.name)) Choice("Remove custom covers", Icons.Rounded.Delete, Pink) { close(); Library.clearCovers(a.name) }
}

@Composable private fun AlbumCard(a: Album, modifier: Modifier) {
    var adding by remember { mutableStateOf(false) }
    val cover = coverPicker(a)
    Card(a.first.art, a.title, a.artist, modifier, video = a.squareVideo, menu = { close ->
        Choice("Play", Icons.Rounded.PlayArrow) { close(); Playback.play(a.tracks) }
        Choice("Shuffle", Icons.Rounded.Shuffle) { close(); Playback.play(a.tracks, shuffled = true) }
        Choice("Add to playlist", Icons.AutoMirrored.Rounded.PlaylistAdd) { close(); adding = true }
        CoverChoices(a, close, cover)
    }) { Router.open(Place.AlbumAt(a.name)) }
    if (adding) AddToPlaylist(a.tracks) { adding = false }
}

@Composable private fun LinkRow(text: String, icon: ImageVector, tint: Color = Pink, open: () -> Unit) =
    Row(Modifier.fillMaxWidth().clickable(onClick = open).padding(horizontal = 14.dp, vertical = 13.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = tint)
        Text(text, Modifier.weight(1f).padding(horizontal = 14.dp), color = tint, fontSize = 17.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = Color.White.copy(alpha = 0.3f))
    }

@Composable fun GenresPage() {
    val genres = remember(Library.tracks) { Library.tracks.filter { it.genre.isNotEmpty() }.groupBy { it.genre }.toSortedMap(String.CASE_INSENSITIVE_ORDER).toList() }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = page()) {
        item { BackButton(); BigTitle("Genres", Modifier.padding(vertical = 8.dp)) }
        if (genres.isEmpty()) item { Empty("No genres", "None of your songs have a genre saved in them.") }
        items(genres) { (name, songs) -> LinkRow("$name  (${songs.size})", Icons.Rounded.LibraryMusic, Color.White) { Router.open(Place.Genre(name)) } }
    }
}

@Composable private fun PlayButtons(songs: List<Track>, tint: Color) {
    var adding by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().padding(vertical = 16.dp), Arrangement.spacedBy(18.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
        RoundButton(Icons.Rounded.Shuffle, "Shuffle") { Playback.play(songs, shuffled = true) }
        Row(Modifier.size(190.dp, 54.dp).clip(CircleShape).background(Color.White).clickable { Playback.play(songs) }, Arrangement.Center, Alignment.CenterVertically) {
            Icon(Icons.Rounded.PlayArrow, null, Modifier.size(28.dp), tint = tint)
            Text("Play", Modifier.padding(start = 6.dp), color = tint, fontSize = 19.sp, fontWeight = FontWeight.Bold)
        }
        RoundButton(Icons.AutoMirrored.Rounded.PlaylistAdd, "Add to playlist") { adding = true }
    }
    if (adding) AddToPlaylist(songs) { adding = false }
}

@Composable private fun RoundButton(icon: ImageVector, label: String, run: () -> Unit) =
    IconButton(run, Modifier.size(54.dp).background(Color.White.copy(alpha = 0.12f), CircleShape)) { Icon(icon, label, Modifier.size(27.dp)) }

@Composable private fun Length(songs: List<Track>) =
    Text(lengthText(songs), Modifier.fillMaxWidth().padding(18.dp), textAlign = TextAlign.Center, color = Dim, fontSize = 13.sp)

@Composable fun AlbumPage(name: String) {
    val a = Library.albums.firstOrNull { it.name == name }
    if (a == null) { Column(Modifier.statusBarsPadding()) { BackButton(); if (Library.tracks.isEmpty()) NoMusic() else Empty("Album not found", "Its songs aren't in your library any more.") }; return }
    val t = a.mover ?: a.first
    val tint = Color(t.tint)
    val cover = coverPicker(a)
    var covers by remember { mutableStateOf(false) }
    val info = listOf(a.first.genre, a.first.year).filter { it.isNotEmpty() }
    val badges = a.tracks.map { it.badge }.filter { it.isNotEmpty() }.distinct()
    Box(Modifier.fillMaxSize().background(tint)) {
        LazyColumn(contentPadding = PaddingValues(bottom = pageBottom)) {
            item {
                Box(Modifier.fillMaxWidth().aspectRatio(0.86f)) {
                    MovingArt(t.bigArt, t.bigVideo, Modifier.fillMaxSize(), big = true)
                    Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.4f to Color.Transparent, 0.75f to tint.copy(alpha = 0.75f), 1f to tint)))
                    Column(Modifier.align(Alignment.BottomCenter).padding(horizontal = 24.dp), Arrangement.spacedBy(3.dp), Alignment.CenterHorizontally) {
                        Text(a.title, fontSize = 27.sp, fontWeight = FontWeight.ExtraBold, textAlign = TextAlign.Center, lineHeight = 31.sp)
                        Text(a.artist, Modifier.clickable { Router.open(Place.Artist(a.artist)) }, fontSize = 21.sp)
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), itemVerticalAlignment = Alignment.CenterVertically) {
                            if (info.isNotEmpty()) Text(info.joinToString(" · "), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = Dim)
                            badges.forEach { Badge(it, 14) }
                        }
                    }
                }
            }
            item { PlayButtons(a.tracks, tint) }
            itemsIndexed(a.tracks, { _, t -> t.id }) { i, t -> SongRow(t, if (t.number > 0) t.number else i + 1) { Playback.play(a.tracks, i) } }
            item { Length(a.tracks) }
        }
        BackButton(Modifier.statusBarsPadding())
        Box(Modifier.align(Alignment.TopEnd).statusBarsPadding().padding(6.dp)) {
            IconButton({ covers = true }, Modifier.background(Color.Black.copy(alpha = 0.35f), CircleShape)) { Icon(Icons.Rounded.Add, "Choose cover") }
            DropdownMenu(covers, { covers = false }) { CoverChoices(a, { covers = false }, cover) }
        }
    }
}

@Composable fun ArtistPage(name: String) {
    val songs = remember(Library.tracks, name) { Library.tracks.filter { it.filedUnder == name || it.artist == name } }
    val top = remember(songs, Library.plays) { songs.sortedByDescending { Library.plays[it.id]?.count ?: 0 }.take(5) }
    val albums = remember(songs) { Library.albums.filter { al -> al.tracks.any { it.filedUnder == name } }.sortedByDescending { it.first.year } }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = page()) {
        item { BackButton() }
        item {
            Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                Art(songs.firstOrNull()?.art, Modifier.size(170.dp), shape = CircleShape)
                Text(name, Modifier.padding(top = 12.dp), fontSize = 30.sp, fontWeight = FontWeight.Bold)
                PlayButtons(songs, Color.Black)
            }
        }
        shelf("Albums", albums, albums.size) { AlbumCard(it, Modifier.width(142.dp)) }
        item { Heading("Top songs", modifier = Modifier.padding(top = 22.dp, bottom = 8.dp)) }
        items(top, { it.id }) { t -> SongRow(t) { Playback.play(top, top.indexOf(t)) } }
    }
}

@Composable fun SongsPage(title: String, songs: List<Track>) = LazyColumn(Modifier.fillMaxSize(), contentPadding = page()) {
    item { BackButton(); BigTitle(title, Modifier.padding(top = 8.dp)) }
    if (songs.isEmpty()) item { Empty("Nothing here yet", if (title == "Favorites") "Tap the star in Now Playing to add a song." else "No songs to show.") }
    else {
        item { PlayButtons(songs, Color.Black) }
        itemsIndexed(songs, { _, t -> t.id }) { i, t -> SongRow(t) { Playback.play(songs, i) } }
        item { Length(songs) }
    }
}

@Composable fun PlaylistPage(id: String) {
    val p = Library.playlists.firstOrNull { it.id == id } ?: return
    val songs = Library.songs(p.songs)
    var menu by remember { mutableStateOf(false) }
    var sorting by remember { mutableStateOf(false) }
    var naming by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf(false) }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = page()) {
        item {
            Row(verticalAlignment = Alignment.CenterVertically) {
                BackButton()
                Spacer(Modifier.weight(1f))
                if (sorting) TextButton({ sorting = false }) { Text("Done") }
                else Box {
                    IconButton({ menu = true }) { Icon(Icons.Rounded.MoreHoriz, "Playlist options") }
                    DropdownMenu(menu, { menu = false }) {
                        Choice("Rename", Icons.Rounded.Edit) { menu = false; naming = true }
                        if (songs.size > 1) Choice("Change order", Icons.Rounded.KeyboardArrowUp) { menu = false; sorting = true }
                        Choice("Delete playlist", Icons.Rounded.Delete, Pink) { menu = false; deleting = true }
                    }
                }
            }
        }
        item {
            Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                Art(songs.firstOrNull()?.art, Modifier.size(230.dp), 14)
                Text(p.name, Modifier.padding(top = 14.dp, start = 24.dp, end = 24.dp), fontSize = 27.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
            }
        }
        if (songs.isEmpty()) item { Empty("No songs yet", "Tap ••• next to any song, then Add to playlist.") }
        else {
            item { PlayButtons(songs, Color.Black) }
            itemsIndexed(songs, { _, t -> t.id }) { i, t ->
                if (sorting) MoveRow(t, i, songs.lastIndex, Modifier.animateItem()) { Library.move(p, t, it) }
                else SongRow(t, playlist = p) { Playback.play(songs, i) }
            }
            item { Length(songs) }
        }
    }
    if (naming) NameBox("Rename playlist", p.name, { naming = false }) { Library.rename(p, it) }
    if (deleting) Ask("Delete ${p.name}?", "The songs stay in your library.", "Delete", { deleting = false }) { Router.back(); Library.delete(p) }
}

@Composable fun MoveRow(t: Track, i: Int, last: Int, modifier: Modifier = Modifier, move: (Int) -> Unit) =
    Row(modifier.fillMaxWidth().padding(start = 18.dp, end = 6.dp, top = 5.dp, bottom = 5.dp), verticalAlignment = Alignment.CenterVertically) {
        Art(t.art, Modifier.size(44.dp), 8)
        Text(t.title, Modifier.weight(1f).padding(horizontal = 14.dp), fontSize = 17.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        IconButton({ move(-1) }, enabled = i > 0) { Icon(Icons.Rounded.KeyboardArrowUp, "Move up") }
        IconButton({ move(1) }, enabled = i < last) { Icon(Icons.Rounded.KeyboardArrowDown, "Move down") }
    }

// Search and Settings

@Composable fun SearchPage() {
    var text by rememberSaveable { mutableStateOf("") }
    val q = text.trim()
    val songs = remember(q, Library.tracks) { if (q.isEmpty()) emptyList() else Library.tracks.filter { it.title.contains(q, true) || it.artist.contains(q, true) || it.album.contains(q, true) }.sortedBy { !it.title.contains(q, true) }.take(60) }
    val albums = remember(q, Library.albums) { if (q.isEmpty()) emptyList() else Library.albums.filter { it.name.contains(q, true) || it.artist.contains(q, true) } }
    val artists = remember(q, Library.artists) { if (q.isEmpty()) emptyList() else Library.artists.filter { it.contains(q, true) } }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = page()) {
        item {
            BigTitle("Search")
            OutlinedTextField(text, { text = it }, Modifier.fillMaxWidth().padding(18.dp), placeholder = { Text("Songs, albums and artists") }, singleLine = true, shape = CircleShape)
        }
        shelf("Artists", artists) { a -> Card(Library.tracks.firstOrNull { it.filedUnder == a }?.art, a, "", Modifier.width(98.dp), true) { Router.open(Place.Artist(a)) } }
        shelf("Albums", albums) { AlbumCard(it, Modifier.width(142.dp)) }
        if (songs.isNotEmpty()) item { Heading("Songs", modifier = Modifier.padding(top = 18.dp, bottom = 8.dp)) }
        items(songs, { it.id }) { t -> SongRow(t) { Playback.play(songs, songs.indexOf(t)) } }
        if (q.isNotEmpty() && songs.isEmpty() && albums.isEmpty() && artists.isEmpty()) item { Empty("No results", "Nothing in your library matches \"$q\".") }
    }
}

@Composable fun SettingsPage() {
    val add = adders()
    var removing by remember { mutableStateOf<String?>(null) }
    val names = { uri: String -> Uri.parse(uri).lastPathSegment.orEmpty().substringAfter(':').ifEmpty { "Music" } }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = page()) {
        item { BigTitle("Settings", Modifier.padding(bottom = 18.dp)); Heading("Music folders", modifier = Modifier.padding(bottom = 8.dp)) }
        items(Library.folders) { f ->
            Row(Modifier.fillMaxWidth().padding(start = 18.dp, end = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.Folder, null, tint = Pink)
                Text(names(f), Modifier.weight(1f).padding(horizontal = 14.dp), fontSize = 17.sp)
                IconButton({ removing = f }) { Icon(Icons.Rounded.Delete, "Remove ${names(f)}", tint = Dim) }
            }
        }
        item {
            LinkRow("Add a folder", Icons.Rounded.CreateNewFolder, open = add.folder)
            LinkRow("Add single files", Icons.Rounded.FileDownload, open = add.files)
            LinkRow(if (Library.loading) "Reading your music" else "Look for new songs", Icons.Rounded.Refresh) { if (!Library.loading) Library.rescan() }
            Text("Songs in a folder stay where they are. Single files are copied into the app. ${lengthText(Library.tracks)} in your library.",
                Modifier.padding(18.dp), color = Dim, fontSize = 14.sp)
            Row(Modifier.fillMaxWidth().toggleable(Dolby.advanced, role = Role.Switch, onValueChange = Dolby::showAdvanced).padding(horizontal = 18.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("Advanced options", Modifier.weight(1f), fontSize = 17.sp)
                Switch(Dolby.advanced, null)
            }
            if (Dolby.advanced) {
                LinkRow(ATMOS, Icons.Rounded.SpeakerGroup) { Router.open(Place.Atmos) }
                Text("How Atmos plays, what's playing now, and speaker levels.", Modifier.padding(horizontal = 18.dp), color = Dim, fontSize = 14.sp)
            }
            Text("Untitled Player 1.1 for Android", Modifier.padding(18.dp), color = Dim, fontSize = 14.sp)
        }
    }
    removing?.let { f -> Ask("Remove ${names(f)}?", "Its songs leave the library. The files on your phone aren't deleted.", "Remove", { removing = null }) { Library.removeFolder(f) } }
}
