package app.untitledplayer

import android.content.Intent
import android.provider.Settings
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay

@Composable private fun Box(content: @Composable () -> Unit) =
    Column(Modifier.fillMaxWidth().padding(horizontal = 18.dp).clip(RoundedCornerShape(14.dp)).background(Color.White.copy(alpha = 0.07f)).padding(horizontal = 16.dp, vertical = 4.dp)) { content() }

@Composable private fun Small(text: String) = Text(text, Modifier.padding(horizontal = 32.dp, vertical = 8.dp), color = Dim, fontSize = 13.sp, lineHeight = 18.sp)

@Composable private fun Fact(name: String, value: String) = Row(Modifier.fillMaxWidth().padding(vertical = 11.dp), Arrangement.spacedBy(16.dp)) {
    Text(name, Modifier.weight(1f)); Text(value, color = Dim)
}

@Composable fun AtmosPage() {
    val context = LocalContext.current
    // Headphones can be plugged in, and Spatial Audio turned on, while this page is open
    var beat by remember { mutableIntStateOf(0) }
    LaunchedEffect(Unit) { while (true) { delay(1000); beat++ } }
    val spatial = remember(beat) { Dolby.spatial() }
    val output = remember(beat) { Dolby.output() }
    val own = remember { Dolby.phoneDecoder() }
    val song = Playback.current
    LazyColumn(Modifier.fillMaxSize(), contentPadding = page()) {
        item { BackButton(); BigTitle(ATMOS, Modifier.padding(top = 8.dp, bottom = 16.dp)) }
        item {
            Box {
                listOf("auto" to "Automatic", "only" to "Atmos songs only", "off" to "Off").forEach { (key, name) ->
                    val on = Dolby.mode == key
                    Row(Modifier.fillMaxWidth().clickable(role = Role.RadioButton) { Dolby.choose(key) }.semantics { selected = on }.padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(name, Modifier.weight(1f), fontSize = 17.sp)
                        if (on) Icon(Icons.Rounded.Check, null, tint = Pink)
                    }
                }
            }
            Small(when (Dolby.mode) {
                "only" -> "Atmos songs play around you. Stereo songs stay stereo."
                "off" -> "Atmos songs play as stereo."
                else -> "Atmos plays whenever your phone and speakers or headphones can. With Spatial Audio on, some phones surround you with stereo songs too."
            })
        }
        item {
            Heading("Right now", modifier = Modifier.padding(top = 14.dp, bottom = 10.dp))
            Box {
                Fact("Song", if (song == null) "Nothing playing" else song.badge.ifEmpty { "Stereo" })
                Fact("Playing as", Dolby.playingAs(song))
                Fact("Playing on", output)
                Fact("Spatial Audio", spatial)
                Fact("Dolby decoder in phone", if (own) "Yes" else "No")
                Fact("Atmos songs in library", "${Library.tracks.count { it.badge == ATMOS }}")
            }
            TextButton({ runCatching { context.startActivity(Intent(Settings.ACTION_SOUND_SETTINGS)) } }, Modifier.padding(horizontal = 18.dp)) { Text("Open the phone's sound settings") }
            Small("Some phones, such as Samsung's, have their own Dolby Atmos switch there." + if (own) "" else " This phone can't unpack Dolby itself, so the app does it and plays Atmos songs as 5.1 surround.")
        }
        item { Heading("Speaker levels", modifier = Modifier.padding(top = 14.dp, bottom = 10.dp)); SpeakerRows() }
    }
}

@Composable fun SpeakerRows() = Column {
    Box {
        Dolby.names.forEachIndexed { i, name ->
            val v = Dolby.levels[i]
            Row(Modifier.padding(top = 10.dp)) { Text(name, Modifier.weight(1f), fontSize = 15.sp); Text("${Math.round(v * 100)}%", color = Dim, fontSize = 15.sp) }
            // Steps of 5%
            Slider(v, { Dolby.setLevel(i, Math.round(it * 20) / 20f) }, Modifier.semantics { contentDescription = name }, valueRange = 0f..Dolby.tops[i])
        }
        if (Dolby.levelsOn) TextButton(Dolby::reset) { Text("Back to normal Atmos") }
    }
    Small(when {
        Dolby.mode == "off" -> "Dolby Atmos is off, so these change how the speakers are mixed into stereo."
        Dolby.levelsOn -> "Your speaker levels are on. Atmos songs play as surround instead of full Atmos until you go back to normal."
        else -> "For Dolby Atmos songs. Keep everything at 100% for full Atmos. Changing a level plays the song as surround instead."
    })
}
