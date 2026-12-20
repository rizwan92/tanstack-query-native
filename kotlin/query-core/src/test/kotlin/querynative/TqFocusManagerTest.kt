package querynative

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Ports of TanStack `focusManager.test.tsx` (commit 40991b1). */
class TqFocusManagerTest {

    @Test
    fun TQ_focusManager_9_listenersRunOncePerChange() {
        val focus = FocusManager()
        val calls = mutableListOf<Boolean>()
        focus.subscribe { calls += it }
        focus.setFocused(true) // already focused: no change
        assertEquals(emptyList(), calls)
        focus.setFocused(false)
        focus.setFocused(false)
        assertEquals(listOf(false), calls)
        focus.setFocused(true)
        focus.setFocused(true)
        assertEquals(listOf(false, true), calls)
    }

    @Test
    fun TQ_focusManager_1_replacingTheEventListenerRunsThePreviousCleanup() {
        val focus = FocusManager()
        var remove1 = 0
        var remove2 = 0
        focus.setEventListener { { remove1++ } }
        focus.setEventListener { { remove2++ } }
        assertEquals(1, remove1)
        assertEquals(0, remove2)
    }

    @Test
    fun TQ_focusManager_2_setupGetsTheFocusedSetter() {
        val focus = FocusManager()
        var setFocused: ((Boolean) -> Unit)? = null
        focus.setEventListener { set -> setFocused = set; null }
        setFocused!!(false)
        assertFalse(focus.isFocused)
        setFocused!!(true)
        assertTrue(focus.isFocused)
    }

    @Test
    fun TQ_focusManager_7_cleanupRunsWhenTheLastListenerLeaves() {
        val focus = FocusManager()
        var setups = 0
        var cleanups = 0
        val a = focus.subscribe { }
        focus.setEventListener { setups++; { cleanups++ } }
        val b = focus.subscribe { }
        assertEquals(1, setups)
        a.dispose()
        assertEquals(0, cleanups)
        b.dispose()
        assertEquals(1, cleanups)
    }

    @Test
    fun TQ_focusManager_8_setupIsKeptAfterTheLastListenerLeaves() {
        val focus = FocusManager()
        var setups = 0
        focus.setEventListener { setups++; { } }
        val a = focus.subscribe { }
        assertEquals(1, setups)
        a.dispose()
        val b = focus.subscribe { }
        assertEquals(2, setups)
        b.dispose()
    }
}
