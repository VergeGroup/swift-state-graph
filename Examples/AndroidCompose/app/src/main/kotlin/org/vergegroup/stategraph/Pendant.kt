package org.vergegroup.stategraph

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import kotlin.math.PI
import kotlin.math.sin

/** The output is computed by the Swift model, including every step of the fade. */
@Composable
internal fun Pendant(output: Int, modifier: Modifier = Modifier) {
    val intensity by animateFloatAsState(output / 100f, label = "Lamp output")
    Canvas(modifier) {
        val unit = minOf(size.width / 390f, size.height / 440f)
        val glow = Color(0xFFFFAC53)
        val light = intensity.coerceIn(0f, 1f)
        val socket = Offset(center.x, size.height * .39f)
        drawRect(Brush.radialGradient(
            colors = listOf(glow.copy(alpha = .58f * light), Color.Transparent),
            center = socket + Offset(0f, unit * 95), radius = unit * 171,
        ))
        drawLine(Color(0xFF675F57), Offset(center.x, 0f), socket, unit * 3f)
        translate(socket.x, socket.y) {
            scale(unit, unit, Offset.Zero) {
                drawRect(Brush.horizontalGradient(
                    listOf(Color(0xFF694629), Color(0xFFF4CEA1), Color(0xFF785137), Color(0xFF302420)), -14f, 14f,
                ), Offset(-14f, -35f), Size(28f, 40f))
                // A pleated shade with an elliptical opening.
                val shade = Path().apply {
                    moveTo(-115f, 86f)
                    cubicTo(-112f, 26f, -67f, -18f, 0f, -18f)
                    cubicTo(67f, -18f, 112f, 26f, 115f, 86f)
                    cubicTo(75f, 108f, -75f, 108f, -115f, 86f)
                    close()
                }
                clipPath(shade) {
                    drawRect(Brush.horizontalGradient(listOf(
                        Color(0xFF4B3324), Color(0xFFC89057), Color(0xFFEEBD84),
                        Color(0xFF946039), Color(0xFF3E291E),
                    ), -115f, 115f), Offset(-115f, -20f), Size(230f, 130f))
                    for (i in -16..16) {
                        val t = sin(i * PI / 34).toFloat()
                        val pleat = Path().apply {
                            moveTo(t * 12, -20f)
                            cubicTo(t * 86, -2f, t * 108, 40f, t * 116, 105f)
                        }
                        drawPath(pleat, Color.Black.copy(alpha = .24f), style = Stroke(2f))
                    }
                    drawRect(Color.Black.copy(alpha = (1f - light) * .52f),
                        Offset(-115f, -20f), Size(230f, 130f))
                    drawRect(Brush.verticalGradient(
                        listOf(Color.Transparent, glow.copy(alpha = light * .84f)), -18f, 94f,
                    ), Offset(-115f, -20f), Size(230f, 130f))
                }
                drawOval(Color(0xFF3B281B), Offset(-115f, 72f), Size(230f, 31f))
                drawOval(Color(0xFFFFDA88).copy(alpha = light), Offset(-115f, 72f), Size(230f, 31f))
                val bulb = Offset(0f, 86f)
                val glass = (light * 1.6f).coerceAtMost(1f)
                drawCircle(Brush.radialGradient(
                    listOf(lerp(Color(0xFF9B958D), Color.White, glass),
                        lerp(Color(0xFF403B35), Color(0xFFFFEDBC), glass)),
                    center = bulb + Offset(-8f, 8f), radius = 42f,
                ), 33f, bulb)
                drawCircle(Brush.radialGradient(
                    listOf(Color(0xFFFFF4C1).copy(alpha = light), Color.Transparent),
                    center = Offset(0f, 96f), radius = 105f,
                ), 105f, Offset(0f, 96f))
            }
        }
    }
}
