package app.untitledplayer

import android.app.Application
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.io.File
import java.io.InputStream
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

class PlayerApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Dolby.start(this)
        Library.start(this)
    }
}

data class Track(
    val id: String, // The file's address, which also stays the same between launches
    val title: String,
    val artist: String,
    val album: String,
    val albumArtist: String,
    val genre: String,
    val year: String,
    val number: Int,
    val seconds: Double,
    val badge: String,
    val art: String?,
    val tint: Int,
    val added: Long,
    val lyrics: String?, // Address of the .lrc file
    val stamp: String,
    // The picture saved in the song itself, kept for when a chosen cover is removed
    val ownArt: String? = art,
    val ownTint: Int = tint,
    // Moving covers: "video" is square, for the library; "banner" is tall, for the album page and Now Playing
    val video: String? = null,
    val banner: String? = null,
    val bannerVideo: String? = null,
) {
    val bigArt get() = banner ?: art
    val bigVideo get() = bannerVideo ?: if (banner == null) video else null
    val tall get() = banner != null || bannerVideo != null
    val filedUnder get() = albumArtist.ifEmpty { artist }

    fun json() = JSONObject().put("id", id).put("title", title).put("artist", artist).put("album", album)
        .put("albumArtist", albumArtist).put("genre", genre).put("year", year).put("number", number)
        .put("seconds", seconds).put("badge", badge).put("art", art).put("tint", tint).put("added", added)
        .put("lyrics", lyrics).put("stamp", stamp).put("ownArt", ownArt).put("ownTint", ownTint)
        .put("video", video).put("banner", banner).put("bannerVideo", bannerVideo)

    companion object {
        fun from(o: JSONObject) = Track(
            o.getString("id"), o.getString("title"), o.getString("artist"), o.getString("album"),
            o.getString("albumArtist"), o.getString("genre"), o.getString("year"), o.getInt("number"),
            o.getDouble("seconds"), o.getString("badge"), o.optString("art").ifEmpty { null }, o.getInt("tint"),
            o.getLong("added"), o.optString("lyrics").ifEmpty { null }, o.getString("stamp"),
            o.optString("ownArt", o.optString("art")).ifEmpty { null }, o.optInt("ownTint", o.getInt("tint")),
            o.optString("video").ifEmpty { null }, o.optString("banner").ifEmpty { null }, o.optString("bannerVideo").ifEmpty { null },
        )
    }
}

data class Album(val name: String, val tracks: List<Track>) {
    val first get() = tracks.first()
    val artist get() = first.filedUnder
    val added get() = tracks.maxOf { it.added }
    val title get() = name.ifEmpty { "Unknown album" }
    // The song whose cover moves: a moving banner first, then a moving square cover
    val mover get() = tracks.firstOrNull { it.bannerVideo != null } ?: tracks.firstOrNull { it.video != null }
    val squareVideo get() = tracks.firstNotNullOfOrNull { it.video }
}

data class Playlist(val id: String, val name: String, val songs: List<String>)

private val movies = setOf("mp4", "mov", "m4v", "webm")
// Marks an address as a GIF, which is shown as a picture and not a video
const val GIF = "#gif"

data class Plays(val count: Int, val last: Long)

object Library {
    private lateinit var app: Application
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val prefs get() = app.getSharedPreferences("library", Context.MODE_PRIVATE)
    private val songFolder get() = File(app.filesDir, "music").apply { mkdirs() }
    private val artFolder get() = File(app.filesDir, "art").apply { mkdirs() }
    private var scanning: Job? = null

    var tracks by mutableStateOf<List<Track>>(emptyList()); private set
    var albums by mutableStateOf<List<Album>>(emptyList()); private set
    var artists by mutableStateOf<List<String>>(emptyList()); private set
    var byId by mutableStateOf<Map<String, Track>>(emptyMap()); private set
    var playlists by mutableStateOf<List<Playlist>>(emptyList()); private set
    var favorites by mutableStateOf<List<String>>(emptyList()); private set
    var plays by mutableStateOf<Map<String, Plays>>(emptyMap()); private set
    var folders by mutableStateOf<List<String>>(emptyList()); private set
    var loading by mutableStateOf(false); private set
    var addingCover by mutableStateOf(false); private set

    private val audio = setOf("mp3", "m4a", "m4b", "mp4", "aac", "flac", "ogg", "opus", "wav", "ec3", "ac3")

    fun start(application: Application) {
        app = application
        read("playlists") { a -> playlists = a.objects().map { Playlist(it.getString("id"), it.getString("name"), it.getJSONArray("songs").strings()) } }
        read("favorites") { favorites = it.strings() }
        read("folders") { folders = it.strings() }
        read("plays") { a -> plays = a.objects().associate { it.getString("id") to Plays(it.getInt("count"), it.getLong("last")) } }
        read("tracks") { a -> show(a.objects().map(Track::from)) }
        rescan()
    }

    private fun file(name: String) = File(app.filesDir, "$name.json")
    private fun read(name: String, use: (JSONArray) -> Unit) {
        val f = file(name)
        if (f.exists()) runCatching { use(JSONArray(f.readText())) }
    }

    // Written beside the old copy first, so a crash half way can't lose the list
    private fun write(name: String, data: JSONArray) {
        val part = File(app.filesDir, "$name.part")
        part.writeText(data.toString())
        part.renameTo(file(name))
    }

    private fun show(list: List<Track>) {
        tracks = list.sortedWith(compareBy<Track, String>(String.CASE_INSENSITIVE_ORDER) { it.album }.thenBy { it.number }.thenBy(String.CASE_INSENSITIVE_ORDER) { it.title })
        byId = tracks.associateBy { it.id }
        albums = tracks.groupBy { it.album }.map { Album(it.key, it.value) }.sortedBy { it.name.isEmpty() }
        artists = tracks.map { it.filedUnder }.filter { it.isNotEmpty() }.distinct().sortedWith(String.CASE_INSENSITIVE_ORDER)
    }

    fun songs(ids: List<String>) = ids.mapNotNull { byId[it] }

    // Favorites

    fun isFavorite(t: Track) = t.id in favorites
    fun toggleFavorite(t: Track) {
        favorites = if (isFavorite(t)) favorites - t.id else favorites + t.id
        write("favorites", JSONArray(favorites))
    }

    // Playlists

    fun newPlaylist(name: String, songs: List<Track> = emptyList()) =
        save(playlists + Playlist(UUID.randomUUID().toString(), name.trim().ifEmpty { "New playlist" }, songs.map { it.id }.distinct()))
    fun add(songs: List<Track>, to: Playlist) = change(to.id) { it.copy(songs = (it.songs + songs.map(Track::id)).distinct()) }
    fun remove(song: Track, from: Playlist) = change(from.id) { it.copy(songs = it.songs - song.id) }
    fun rename(p: Playlist, name: String) = change(p.id) { it.copy(name = name.trim().ifEmpty { it.name }) }
    fun delete(p: Playlist) = save(playlists.filter { it.id != p.id })
    fun move(p: Playlist, song: Track, by: Int) = change(p.id) {
        val list = it.songs.toMutableList()
        val from = list.indexOf(song.id)
        val to = from + by
        if (from >= 0 && to in list.indices) list.add(to, list.removeAt(from))
        it.copy(songs = list)
    }
    private fun change(id: String, edit: (Playlist) -> Playlist) = save(playlists.map { if (it.id == id) edit(it) else it })
    private fun save(list: List<Playlist>) {
        playlists = list
        write("playlists", JSONArray(list.map { JSONObject().put("id", it.id).put("name", it.name).put("songs", JSONArray(it.songs)) }))
    }

    // Play counts

    fun played(id: String) {
        plays = plays + (id to Plays((plays[id]?.count ?: 0) + 1, System.currentTimeMillis()))
        write("plays", JSONArray(plays.map { JSONObject().put("id", it.key).put("count", it.value.count).put("last", it.value.last) }))
    }

    // Covers you choose, one file per album and kind ("album" is the square one, "banner" the tall one)

    private val coverFolder get() = File(app.filesDir, "covers").apply { mkdirs() }
    private fun coverName(kind: String, album: String) = kind + "-" + java.security.MessageDigest.getInstance("SHA-1").digest(album.toByteArray()).joinToString("") { "%02x".format(it) } + "-"
    private fun chosen(kind: String, album: String) = coverFolder.listFiles().orEmpty().firstOrNull { it.name.startsWith(coverName(kind, album)) }
    fun hasOwnCovers(album: String) = chosen("album", album) != null || chosen("banner", album) != null

    fun setCover(kind: String, album: String, uri: Uri) {
        scope.launch {
            addingCover = true
            val ok = withContext(Dispatchers.IO) {
                runCatching {
                    val type = app.contentResolver.getType(uri).orEmpty()
                    val ext = if (type == "image/gif") "gif" else if (type.startsWith("video/")) "mp4" else "jpg"
                    val part = File(coverFolder, ".part")
                    app.contentResolver.openInputStream(uri)!!.use { from -> part.outputStream().use(from::copyTo) }
                    if (!(if (ext in movies) hasVideo(Uri.fromFile(part)) else firstFrame(Uri.fromFile(part), ext) != null)) { part.delete(); error("unreadable") }
                    chosen(kind, album)?.delete()
                    // A new name each time, so the old picture isn't shown from memory
                    part.renameTo(File(coverFolder, coverName(kind, album) + System.currentTimeMillis() + "." + ext))
                }.getOrDefault(false)
            }
            addingCover = false
            if (ok) rescan() else Playback.problem = "That file couldn't be used as a cover."
        }
    }

    fun clearCovers(album: String) {
        chosen("album", album)?.delete()
        chosen("banner", album)?.delete()
        rescan()
    }

    private fun firstFrame(uri: Uri, ext: String): Bitmap? = runCatching {
        if (ext in movies) {
            val info = MediaMetadataRetriever()
            try { info.setDataSource(app, uri); info.getFrameAtTime(0) } finally { info.release() }
        } else app.contentResolver.openInputStream(uri)!!.use(InputStream::readBytes).let { picture(it) }
    }.getOrNull()

    private fun hasVideo(uri: Uri) = runCatching {
        val info = MediaMetadataRetriever()
        try { info.setDataSource(app, uri); info.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO) == "yes" } finally { info.release() }
    }.getOrDefault(false)

    // No still when the phone can't take a picture from the video; the song's own cover is used then
    private class Cover(val still: String?, val tint: Int?, val moving: String?)
    // Read once per file, not once per song
    private fun cover(uri: Uri, ext: String, stamp: String): Cover? {
        val f = File(artFolder, "cover-${(uri.toString() + stamp).hashCode()}.jpg")
        if (!f.exists()) firstFrame(uri, ext)?.let { store(smaller(it), f) }
        val tint = if (f.exists()) tint(f) else null
        if (tint == null && ext !in movies) return null
        return Cover(if (tint == null) null else f.path, tint, if (ext == "gif") "$uri$GIF" else if (ext in movies) uri.toString() else null)
    }

    // cover.mp4, banner.gif, Album.banner.mp4, Song.cover.mp4 and so on, kept beside the songs
    private fun isCoverFile(f: Found) = (f.ext in movies || f.ext == "gif") && f.base.lowercase().let { b -> listOf("cover", "banner").any { b == it || b.endsWith(".$it") } }

    private fun dress(t: Track, song: Found, beside: Map<String, Found>, made: MutableMap<String, Cover?>): Track {
        fun own(kind: String) = chosen(kind, t.album)?.let { f -> made.getOrPut(f.path) { cover(Uri.fromFile(f), f.extension, "") } }
        fun near(kind: String): Cover? {
            val names = mutableListOf("${song.base}.$kind")
            if (t.album.isNotEmpty()) names += t.album.replace('/', '-') + ".$kind"
            // Loose among single files, a plain "banner" could belong to any album
            if (song.folder.isNotEmpty()) names += kind
            val f = names.firstNotNullOfOrNull { beside[song.folder + "/" + it.lowercase()] } ?: return null
            return made.getOrPut(f.uri.toString()) { cover(f.uri, f.ext, f.stamp) }
        }
        val square = own("album") ?: near("cover")
        val banner = own("banner") ?: near("banner")
        // A moving file only lends its first frame when the song has no picture, or when you chose it
        val art = if (own("album") != null || t.ownArt == null) square?.still ?: t.ownArt else t.ownArt
        return t.copy(art = art, tint = banner?.tint ?: (if (art != t.ownArt) square?.tint else null) ?: t.ownTint,
            video = square?.moving, banner = banner?.still, bannerVideo = banner?.moving)
    }

    // Folders and files

    fun addFolder(uri: Uri) {
        app.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        if (uri.toString() !in folders) folders = folders + uri.toString()
        write("folders", JSONArray(folders))
        rescan()
    }

    fun removeFolder(uri: String) {
        runCatching { app.contentResolver.releasePersistableUriPermission(Uri.parse(uri), Intent.FLAG_GRANT_READ_URI_PERMISSION) }
        folders = folders - uri
        write("folders", JSONArray(folders))
        rescan()
    }

    fun addFiles(uris: List<Uri>) {
        scope.launch {
            withContext(Dispatchers.IO) {
                for (uri in uris) runCatching {
                    val name = app.contentResolver.query(uri, arrayOf(Document.COLUMN_DISPLAY_NAME), null, null, null)
                        ?.use { if (it.moveToFirst()) it.getString(0) else null }?.substringAfterLast('/') ?: return@runCatching
                    val ext = name.substringAfterLast('.', "").lowercase()
                    if (ext !in audio && ext != "lrc") return@runCatching
                    val part = File(songFolder, ".$name.part")
                    app.contentResolver.openInputStream(uri)!!.use { from -> part.outputStream().use(from::copyTo) }
                    part.renameTo(File(songFolder, name))
                }
            }
            rescan()
        }
    }

    // Only songs copied in with "Add files" can be deleted; songs in your folders are never touched
    fun isCopy(t: Track) = t.id.startsWith("file:")
    fun delete(t: Track) {
        if (!isCopy(t)) return
        val song = File(Uri.parse(t.id).path!!)
        song.delete()
        File(song.parentFile, song.nameWithoutExtension + ".lrc").delete()
        rescan()
    }

    private class Found(val uri: Uri, val name: String, val folder: String, val stamp: String, val changed: Long) {
        val base = name.substringBeforeLast('.')
        val ext = name.substringAfterLast('.', "").lowercase()
    }

    fun rescan() {
        scanning?.cancel()
        scanning = scope.launch {
            loading = true
            val old = byId
            val made = withContext(Dispatchers.IO) {
                val files = mutableListOf<Found>()
                songFolder.listFiles()?.filter { !it.name.startsWith(".") }?.forEach {
                    files += Found(Uri.fromFile(it), it.name, "", "${it.lastModified()}-${it.length()}", it.lastModified())
                }
                for (folder in folders) {
                    val tree = Uri.parse(folder)
                    runCatching { list(tree, DocumentsContract.getTreeDocumentId(tree), files) }
                }
                val lyrics = files.filter { it.ext == "lrc" }.associate { (it.folder + "/" + it.base) to it.uri.toString() }
                val covers = files.filter { it.ext in setOf("jpg", "jpeg", "png") && it.base.lowercase() in setOf("cover", "folder", "front") }
                    .associate { it.folder to it.uri }
                val beside = files.filter(::isCoverFile).associateBy { it.folder + "/" + it.base.lowercase() }
                // A few at a time: quick, without opening hundreds of files at once
                val slots = Semaphore(6)
                val byFile = files.associateBy { it.uri.toString() }
                val read = coroutineScope {
                    files.filter { it.ext in audio && !isCoverFile(it) }.distinctBy { it.uri }.map { f ->
                        async {
                            slots.withPermit {
                                val words = lyrics[f.folder + "/" + f.base]
                                val known = old[f.uri.toString()]
                                if (known != null && known.stamp == f.stamp) known.copy(lyrics = words)
                                else read(f, words, covers[f.folder])
                            }
                        }
                    }.awaitAll()
                }
                val covered = mutableMapOf<String, Cover?>()
                read.map { dress(it, byFile.getValue(it.id), beside, covered) }
            }
            show(made)
            loading = false
            withContext(Dispatchers.IO) { write("tracks", JSONArray(made.map { it.json() })) }
        }
    }

    private fun list(tree: Uri, folder: String, into: MutableList<Found>) {
        val inside = mutableListOf<String>()
        app.contentResolver.query(
            DocumentsContract.buildChildDocumentsUriUsingTree(tree, folder),
            arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE, Document.COLUMN_LAST_MODIFIED, Document.COLUMN_SIZE),
            null, null, null,
        )?.use {
            while (it.moveToNext()) {
                val id = it.getString(0)
                val name = it.getString(1) ?: continue
                if (name.startsWith(".")) continue
                if (it.getString(2) == Document.MIME_TYPE_DIR) inside += id
                else into += Found(DocumentsContract.buildDocumentUriUsingTree(tree, id), name, folder, "${it.getLong(3)}-${it.getLong(4)}", it.getLong(3))
            }
        }
        inside.forEach { list(tree, it, into) }
    }

    private fun read(f: Found, lyrics: String?, cover: Uri?): Track {
        val info = MediaMetadataRetriever()
        fun text(key: Int) = runCatching { info.extractMetadata(key) }.getOrNull()?.trim().orEmpty()
        try {
            runCatching { info.setDataSource(app, f.uri) }
            val picture = runCatching { info.embeddedPicture }.getOrNull()
                ?: cover?.let { runCatching { app.contentResolver.openInputStream(it)!!.use(InputStream::readBytes) }.getOrNull() }
            val art = picture?.let { runCatching { keep(it) }.getOrNull() }
            return Track(
                id = f.uri.toString(),
                title = text(MediaMetadataRetriever.METADATA_KEY_TITLE).ifEmpty { f.base },
                artist = text(MediaMetadataRetriever.METADATA_KEY_ARTIST).ifEmpty { "Unknown artist" },
                album = text(MediaMetadataRetriever.METADATA_KEY_ALBUM),
                albumArtist = text(MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST),
                genre = text(MediaMetadataRetriever.METADATA_KEY_GENRE),
                year = text(MediaMetadataRetriever.METADATA_KEY_YEAR).ifEmpty { text(MediaMetadataRetriever.METADATA_KEY_DATE) }.take(4),
                number = text(MediaMetadataRetriever.METADATA_KEY_CD_TRACK_NUMBER).substringBefore('/').toIntOrNull() ?: 0,
                seconds = (text(MediaMetadataRetriever.METADATA_KEY_DURATION).toLongOrNull() ?: 0) / 1000.0,
                badge = badge(f),
                art = art?.first,
                tint = art?.second ?: Color.rgb(48, 48, 50),
                added = f.changed,
                lyrics = lyrics,
                stamp = f.stamp,
            )
        } finally { info.release() }
    }

    // Songs on one album share one picture, saved smaller than the original
    private fun keep(data: ByteArray): Pair<String, Int>? {
        val f = File(artFolder, "${data.contentHashCode()}-${data.size}.jpg")
        if (!f.exists()) {
            store(picture(data) ?: return null, f)
        }
        return f.path to (tint(f) ?: return null)
    }

    private fun picture(data: ByteArray): Bitmap? {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(data, 0, data.size, size)
        var step = 1
        while (maxOf(size.outWidth, size.outHeight) / (step * 2) >= 1000) step *= 2
        return BitmapFactory.decodeByteArray(data, 0, data.size, BitmapFactory.Options().apply { inSampleSize = step })
    }

    private fun smaller(b: Bitmap): Bitmap {
        val k = 1400f / maxOf(b.width, b.height)
        return if (k >= 1) b else Bitmap.createScaledBitmap(b, (b.width * k).toInt(), (b.height * k).toInt(), true)
    }

    private fun store(image: Bitmap, f: File) {
        val part = File.createTempFile("art", null, artFolder)
        part.outputStream().use { image.compress(Bitmap.CompressFormat.JPEG, 92, it) }
        part.renameTo(f)
    }

    private fun tint(f: File) = BitmapFactory.decodeFile(f.path, BitmapFactory.Options().apply { inSampleSize = 8 })?.let(::darkAverage)

    // The cover's color, a bit richer, and dark enough for white text
    private fun darkAverage(image: Bitmap): Int {
        val p = IntArray(image.width * image.height)
        image.getPixels(p, 0, image.width, 0, 0, image.width, image.height)
        val hsv = FloatArray(3)
        Color.RGBToHSV(p.sumOf { Color.red(it).toLong() }.div(p.size).toInt(), p.sumOf { Color.green(it).toLong() }.div(p.size).toInt(),
            p.sumOf { Color.blue(it).toLong() }.div(p.size).toInt(), hsv)
        hsv[1] = minOf(hsv[1] * 1.3f, 0.75f)
        hsv[2] = (hsv[2] * 0.5f).coerceIn(0.14f, 0.32f)
        return Color.HSVToColor(hsv)
    }

    private fun badge(f: Found): String {
        if (f.ext == "flac" || f.ext == "wav") return "Lossless"
        val x = MediaExtractor()
        val kind = try {
            x.setDataSource(app, f.uri, null)
            (0 until x.trackCount).map { x.getTrackFormat(it).getString(MediaFormat.KEY_MIME).orEmpty() }.firstOrNull { it.startsWith("audio/") }.orEmpty()
        } catch (_: Exception) { "" } finally { x.release() }
        return when {
            kind == "audio/eac3-joc" -> "Dolby Atmos"
            kind == "audio/eac3" -> if (ends(f).any(::atmosFlag)) "Dolby Atmos" else "Dolby Digital Plus"
            kind == "audio/alac" || kind == "audio/flac" -> "Lossless"
            // Phones without a lossless decoder don't name the format
            kind.isEmpty() && f.ext == "m4a" && ends(f).any { it.find("alac") >= 0 } -> "Lossless"
            else -> ""
        }
    }

    // The part that describes the sound sits near one end of the file, so only those are read
    private fun ends(f: Found): List<ByteArray> = runCatching {
        app.contentResolver.openFileDescriptor(f.uri, "r")!!.use { fd ->
            java.io.FileInputStream(fd.fileDescriptor).channel.use { ch ->
                val window = 1L shl 21
                listOf(0L, maxOf(ch.size() - window, 0)).distinct().map { at ->
                    val b = java.nio.ByteBuffer.allocate(minOf(window, ch.size() - at).toInt())
                    while (b.hasRemaining() && ch.read(b, at + b.position()) > 0) { /* keep filling */ }
                    b.array()
                }
            }
        }
    }.getOrDefault(emptyList())

    private fun ByteArray.find(word: String): Int {
        val w = word.toByteArray()
        return (0..size - w.size).firstOrNull { i -> w.indices.all { this[i + it] == w[it] } } ?: -1
    }

    // Reads the Atmos flag from the file's "dec3" box
    private fun atmosFlag(d: ByteArray): Boolean {
        val tag = d.find("dec3")
        if (tag < 4) return false
        val start = tag - 4
        val size = (0..3).fold(0) { n, i -> (n shl 8) or (d[start + i].toInt() and 255) }
        if (size !in 13..63 || start + size > d.size) return false
        val b = IntArray(size - 8) { d[tag + 4 + it].toInt() and 255 }
        var i = 2
        repeat((b[1] and 7) + 1) {
            if (i + 2 >= b.size) return false
            i += if ((b[i + 2] shr 1) and 15 > 0) 4 else 3
        }
        return i < b.size && b[i] and 1 == 1
    }

    fun lyrics(t: Track): List<LyricLine> = runCatching {
        parseLyrics(app.contentResolver.openInputStream(Uri.parse(t.lyrics!!))!!.use { it.readBytes().decodeToString() })
    }.getOrDefault(emptyList())
}

data class LyricLine(val time: Double?, val text: String)

fun parseLyrics(raw: String): List<LyricLine> = raw.removePrefix("\uFEFF").lines().flatMap { line ->
    val row = line.trim()
    // One line can carry several times when it repeats: [00:10.00][01:10.00]words
    val times = mutableListOf<Double>()
    var rest = row
    while (rest.startsWith("[")) {
        val parts = rest.substring(1).substringBefore("]", "").split(":")
        val m = parts.getOrNull(0)?.toDoubleOrNull()
        val s = parts.getOrNull(1)?.toDoubleOrNull()
        if (parts.size != 2 || m == null || s == null) break
        times += m * 60 + s
        rest = rest.substringAfter("]")
    }
    rest = rest.trim()
    when {
        rest.isEmpty() -> emptyList()
        times.isNotEmpty() -> times.map { LyricLine(it, rest) }
        // Tags such as [ar:Artist]
        rest.startsWith("[") && rest.substringBefore("]").contains(":") -> emptyList()
        else -> listOf(LyricLine(null, rest))
    }
}.let { lines -> if (lines.all { it.time != null }) lines.sortedBy { it.time } else lines }

fun JSONArray.objects() = (0 until length()).map(::getJSONObject)
fun JSONArray.strings() = (0 until length()).map(::getString)
