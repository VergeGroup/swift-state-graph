package org.vergegroup.stategraph

import androidx.compose.runtime.MutableState
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.material3.Text
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

class ReadingLightTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun composeControlsWriteToSwiftAndReadBackComputedValues() {
        compose.setContent { LightScreen(rememberReadingLight()) }
        val power = compose.onNodeWithContentDescription("Power")
        val slider = compose.onNodeWithContentDescription("Brightness")
        val status = compose.onNodeWithTag("status")

        power.assertIsOn()
        status.assertTextEquals("72%")
        slider.performSemanticsAction(SemanticsActions.SetProgress) { it(40f) }
        status.assertTextEquals("40%")
        power.performClick()
        power.assertIsOff()
        status.assertTextEquals("Off")
        slider.assertIsNotEnabled()
        power.performClick()
        status.assertTextEquals("40%")
    }

    @Test
    fun swiftTaskRecomposesTheScreenAndSwitchesOffWithoutKotlinWrites() {
        compose.setContent { LightScreen(rememberReadingLight()) }
        compose.onNodeWithText("Fade out in 5 seconds").performClick()
        compose.onNodeWithText("Cancel fade").assertIsDisplayed()
        compose.waitUntil(8_000) {
            compose.onAllNodesWithText("Off").fetchSemanticsNodes().isNotEmpty()
        }
        compose.onNodeWithContentDescription("Power").assertIsOff()
        compose.onNodeWithText("Fade out in 5 seconds").assertIsNotEnabled()
    }

    @Test
    fun delegatesAndStatesShareASnapshotAndEachModelIsIndependent() {
        compose.runOnIdle {
            ReadingLight().use { light ->
                ReadingLight().use { other ->
                    val power: MutableState<Boolean> = light.isEnabledState
                    val status: State<String> = light.statusState
                    var brightness by light.brightnessState

                    brightness = 37
                    assertEquals(37, light.brightness)
                    assertEquals("37%", status.value)
                    light.toggleFade()
                    assertTrue(light.isFading)
                    power.value = false
                    assertFalse(light.isEnabled)
                    assertFalse(light.isFading)
                    assertEquals(0, light.output)
                    assertEquals("Off", status.value)
                    assertEquals("72%", other.status)
                }
            }
        }
    }

    @Test
    fun textDelegatesRoundTripUnicodeThroughSwift() {
        compose.runOnIdle {
            ReadingLight().use { light ->
                var name by light.nameState
                assertEquals("Reading light", name)
                for (label in listOf("読書灯 💡", "a\u0000b", "")) {
                    name = label
                    assertEquals(label, light.name)
                }
            }
        }
    }

    @Test
    fun brightnessDoesNotRecomposeAReaderOfOnlyPower() {
        var compositions = 0
        lateinit var light: ReadingLight
        compose.setContent {
            light = rememberReadingLight()
            Text(if (light.isEnabled) "On" else "Off")
            SideEffect { compositions++ }
        }
        val before = compose.runOnIdle {
            light.brightness = 31
            compositions
        }
        compose.runOnIdle {
            assertEquals(31, light.output)
            assertEquals(before, compositions)
            light.isEnabled = false
        }
        compose.onNodeWithText("Off").assertIsDisplayed()
        compose.runOnIdle { assertTrue(compositions > before) }
    }

    @Test
    fun leavingCompositionClosesTheOldBindingDuringAFade() {
        var show by mutableStateOf(true)
        lateinit var model: ReadingLight
        compose.setContent {
            if (show) {
                model = rememberReadingLight()
                LightScreen(model)
            }
        }
        val original = compose.runOnIdle {
            model.toggleFade()
            model
        }
        compose.runOnIdle { show = false }
        compose.runOnIdle {
            val result = runCatching { original.isEnabled = false }
            assertTrue(result.exceptionOrNull() is IllegalStateException)
            original.close() // idempotent
            show = true
        }
        compose.onNodeWithTag("status").assertTextEquals("72%")
        compose.runOnIdle { assertNotSame(original, model) }
    }
}
