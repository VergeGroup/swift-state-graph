package org.vergegroup.stategraph.compose

import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Test

@OptIn(StateGraphInterop::class)
class SwiftBindingTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    @Test
    fun aFailedInitialReadReleasesTheNativeHandle() {
        instrumentation.runOnMainSync {
            val failure = IllegalStateException("read failed")
            val released = mutableListOf<Long>()
            val caught = assertThrows(IllegalStateException::class.java) {
                SwiftBinding<Int>(
                    open = { 42L },
                    read = { throw failure },
                    release = { released.add(it) },
                )
            }
            assertSame(failure, caught)
            assertEquals(listOf(42L), released)
        }
    }

    @Test
    fun backgroundWritesAndDisposalCannotAccessTheHandle() {
        lateinit var binding: SwiftBinding<Int>
        var writes = 0
        var releases = 0
        instrumentation.runOnMainSync {
            binding = SwiftBinding(open = { 42L }, read = { 0 }, release = { releases++ })
        }
        // The instrumentation test thread is distinct from Android's main looper.
        assertThrows(IllegalStateException::class.java) { binding.perform { writes++ } }
        assertThrows(IllegalStateException::class.java) { binding.close() }
        instrumentation.runOnMainSync {
            assertEquals(0, writes)
            assertEquals(0, releases)
            binding.close()
            assertEquals(1, releases)
        }
    }

    @Test
    fun abandonmentAndForgettingBothReleaseExactlyOnce() {
        instrumentation.runOnMainSync {
            for (abandoned in listOf(true, false)) {
                val released = mutableListOf<Long>()
                val binding = SwiftBinding(open = { 42L }, read = { false }, release = { released.add(it) })
                if (abandoned) {
                    binding.onAbandoned()
                } else {
                    binding.onRemembered()
                    binding.onForgotten()
                }
                binding.close()
                assertEquals(listOf(42L), released)
            }
        }
    }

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
