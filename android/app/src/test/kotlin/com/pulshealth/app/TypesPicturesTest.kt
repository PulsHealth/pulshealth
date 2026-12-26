package com.pulshealth.app

import android.graphics.Bitmap
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Surface
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import com.pulshealth.app.types.QuickChoices
import com.pulshealth.app.types.TypeCategory
import com.pulshealth.app.types.TypePicker
import com.pulshealth.app.types.category
import com.pulshealth.app.types.commonTypes
import com.pulshealth.app.types.label
import com.pulshealth.app.ui.PulsTheme
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.RecordType
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.ParameterizedRobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Uses the type picker without a phone, and draws it into `app/build/pictures`. */
@RunWith(ParameterizedRobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36])
class TypesPicturesTest(private val look: String) {
    @get:Rule val screen = createComposeRule()

    private var chosen by mutableStateOf(commonTypes.toSet())

    private fun text(id: Int) = RuntimeEnvironment.getApplication().getString(id)

    private fun open(height: Int = 915) {
        RuntimeEnvironment.setQualifiers("w412dp-h${height}dp-${if (look == "dark") "night" else "notnight"}-420dpi")
        screen.setContent {
            PulsTheme {
                Surface(Modifier.fillMaxSize()) {
                    val types = remember { RecordType.entries.toList() }
                    Screen(text(R.string.raw_samples), {}, actions = { QuickChoices(types, chosen, { chosen = it }) }) {
                        TypePicker(chosen, { chosen = it }, types)
                    }
                }
            }
        }
    }

    private fun picture(name: String) {
        screen.waitForIdle()
        val file = File("build/pictures", "$name-$look.png").apply { parentFile!!.mkdirs() }
        file.outputStream().use {
            screen.onRoot().captureToImage().asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, it)
        }
    }

    @Test
    fun `a category opens in place, and a tap on a type chooses it`() {
        open()
        picture("20-types")
        screen.onNodeWithText(text(TypeCategory.HEART.label)).performClick()
        screen.onNodeWithText(text(RecordType.HEART_RATE.label)).assertIsDisplayed()
        picture("21-types-heart")
        val before = RecordType.HEART_RATE in chosen
        screen.onNodeWithText(text(RecordType.HEART_RATE.label)).performClick()
        screen.runOnIdle { assertEquals(!before, RecordType.HEART_RATE in chosen) }
    }

    @Test
    fun `search finds types in every category`() {
        open()
        screen.onNode(hasSetTextAction()).performTextInput("blood")
        screen.onNodeWithText(text(RecordType.BLOOD_PRESSURE.label)).assertIsDisplayed()
        picture("22-types-search")
    }

    @Test
    fun `the menu chooses everything and nothing`() {
        open()
        fun choose(id: Int) {
            screen.onNodeWithContentDescription(text(R.string.types_quick)).performClick()
            screen.onNodeWithText(text(id)).performClick()
        }
        choose(R.string.types_every)
        screen.runOnIdle { assertEquals(RecordType.entries.toSet(), chosen) }
        choose(R.string.types_clear_all)
        screen.runOnIdle { assertEquals(emptySet<RecordType>(), chosen) }
    }

    @Test
    fun `every type has its row`() {
        open(height = 4200)
        TypeCategory.entries.filter { category -> RecordType.entries.any { it.category == category } }
            .forEach { screen.onNodeWithText(text(it.label)).performClick() }
        RecordType.entries.forEach { type ->
            screen.onAllNodes(hasText(text(type.label))).fetchSemanticsNodes().let {
                assert(it.isNotEmpty()) { "no row for $type" }
            }
        }
        picture("23-types-every")
    }

    companion object {
        @JvmStatic
        @ParameterizedRobolectricTestRunner.Parameters(name = "{0}")
        fun looks() = listOf("dark", "light")
    }
}
