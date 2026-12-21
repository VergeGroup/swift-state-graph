package org.vergegroup.stategraph

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
        )
        setContent { LightScreen(rememberReadingLight()) }
    }
}

private val palette = darkColorScheme(
    background = Color(0xFF161517),
    onBackground = Color(0xFFFCF4E9),
    primary = Color(0xFFFFBC70),
    onPrimary = Color(0xFF452B0C),
    secondaryContainer = Color(0xFF382F28),
    onSecondaryContainer = Color(0xFFFFD6A5),
    surfaceVariant = Color(0xFF403B38),
)

@Composable
fun LightScreen(light: ReadingLight) {
    MaterialTheme(colorScheme = palette) {
        Surface(color = palette.background, modifier = Modifier.fillMaxSize()) {
            BoxWithConstraints {
                val illustrationHeight = (maxHeight * 0.53f).coerceIn(220.dp, 520.dp)
                Column(
                    Modifier.fillMaxWidth().verticalScroll(rememberScrollState())
                        .navigationBarsPadding().padding(bottom = 32.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Pendant(light.output, Modifier.fillMaxWidth().height(illustrationHeight))
                    Column(Modifier.widthIn(max = 520.dp).padding(horizontal = 28.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(light.name, Modifier.weight(1f), style = MaterialTheme.typography.headlineLarge)
                            Switch(
                                checked = light.isEnabled,
                                onCheckedChange = { light.isEnabled = it },
                                modifier = Modifier.semantics { contentDescription = "Power" },
                            )
                        }
                        Spacer(Modifier.height(36.dp))
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text("Brightness", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                            Text(light.status, color = palette.primary, style = MaterialTheme.typography.titleMedium,
                                modifier = Modifier.testTag("status"))
                        }
                        Slider(
                            value = light.brightness.toFloat(),
                            onValueChange = { light.brightness = it.roundToInt() },
                            valueRange = 1f..100f,
                            enabled = light.isEnabled,
                            modifier = Modifier.padding(top = 8.dp).semantics { contentDescription = "Brightness" },
                        )
                        Spacer(Modifier.height(32.dp))
                        FilledTonalButton(
                            onClick = light::toggleFade,
                            enabled = light.isEnabled,
                            modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp),
                        ) {
                            val ink = LocalContentColor.current
                            Canvas(Modifier.size(20.dp)) {
                                val line = 1.6.dp.toPx()
                                drawCircle(ink, size.width * .42f, style = Stroke(width = line))
                                drawLine(ink, center, Offset(center.x, size.height * .25f), line, StrokeCap.Round)
                                drawLine(ink, center, Offset(size.width * .68f, size.height * .62f), line, StrokeCap.Round)
                            }
                            Spacer(Modifier.width(12.dp))
                            Text(if (light.isFading) "Cancel fade" else "Fade out in 5 seconds")
                        }
                    }
                }
            }
        }
    }
}
