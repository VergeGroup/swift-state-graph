package org.vergegroup.stategraph

import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.structuralEqualityPolicy
import java.util.concurrent.atomic.AtomicBoolean

/** One native subscription per model, with a single atomic Compose snapshot. */
internal class SwiftBinding<V : Any>(
    open: (Runnable) -> Long,
    private val read: (Long) -> V,
    private val release: (Long) -> Unit,
) : AutoCloseable {
    private val main = Handler(Looper.getMainLooper())
    private val pending = AtomicBoolean()
    private var handle = 0L
    private val values: MutableState<V>

    // A notification carries no data. Even a late callback reads the latest graph
    // rather than overwriting a newer local edit with an older snapshot.
    private val refresh = Runnable {
        pending.set(false)
        if (handle != 0L) refreshValues()
    }

    init {
        checkMainThread()
        handle = open(Runnable {
            if (pending.compareAndSet(false, true)) main.post(refresh)
        })
        check(handle != 0L) { "Could not attach the StateGraph observer" }
        try {
            values = mutableStateOf(read(handle))
        } catch (failure: Throwable) {
            close()
            throw failure
        }
    }

    private fun refreshValues() {
        values.value = read(handle)
    }

    fun perform(action: (Long) -> Unit) {
        checkMainThread()
        check(handle != 0L) { "The Swift model has been closed" }
        action(handle)
        // Read back Swift's committed result before returning to the caller.
        refreshValues()
    }

    fun <T> state(get: (V) -> T): State<T> =
        derivedStateOf(structuralEqualityPolicy()) { get(values.value) }

    fun <T> mutableState(get: (V) -> T, set: (Long, T) -> Unit): MutableState<T> {
        val projection = state(get)
        return object : MutableState<T> {
            override var value: T
                get() = projection.value
                set(value) = perform { set(it, value) }
            override fun component1() = value
            override fun component2(): (T) -> Unit = { value = it }
        }
    }

    override fun close() {
        checkMainThread()
        val current = handle
        if (current == 0L) return
        handle = 0L
        main.removeCallbacks(refresh)
        release(current)
    }

    private fun checkMainThread() {
        check(Looper.myLooper() == main.looper) { "Access the Swift binding on the Android main thread" }
    }
}
