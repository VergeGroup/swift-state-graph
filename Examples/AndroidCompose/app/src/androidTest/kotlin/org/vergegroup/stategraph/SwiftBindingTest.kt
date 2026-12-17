package org.vergegroup.stategraph

import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Test

class SwiftBindingTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    @Test
    fun coalescedNotificationsCannotUndoAnEditOrReadAClosedHandle() {
        // Control the callback order explicitly, including a notification that
        // a Swift worker had already started when the model was released.
        lateinit var notify: Runnable
        var nativeValue = 0
        var reads = 0
        var releases = 0
        lateinit var binding: SwiftBinding<Int>
        instrumentation.runOnMainSync {
            binding = SwiftBinding(
                open = {
                    notify = it
                    1L
                },
                read = {
                    reads++
                    nativeValue
                },
                release = { releases++ },
            )
            val state = binding.mutableState({ it }) { _, value -> nativeValue = value }
            nativeValue = 1
            notify.run()
            nativeValue = 2
            notify.run()
            state.value = 3
        }
        instrumentation.runOnMainSync {
            assertEquals(3, binding.state { it }.value)
            assertEquals(3, reads) // Initial read, synchronous write, one queued refresh.
            notify.run()
            binding.close()
            binding.close()
        }
        notify.run()
        instrumentation.runOnMainSync {
            assertEquals(3, reads)
            assertEquals(1, releases)
        }
    }
}
