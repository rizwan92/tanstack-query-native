package querynative

import kotlin.test.Test
import kotlin.test.assertEquals

/** Ports of TanStack `focusManager.test.tsx` (commit 40991b1). */
class TqFocusManagerTest {

    @Test
    fun TQ_focusManager_9_listenersRunOncePerChange() {
        val focus = FocusManager()
        val calls = mutableListOf<Boolean>()
        focus.addListener { calls += it }
        focus.setFocused(true) // already focused: no change
        assertEquals(emptyList(), calls)
        focus.setFocused(false)
        focus.setFocused(false)
        assertEquals(listOf(false), calls)
        focus.setFocused(true)
        focus.setFocused(true)
        assertEquals(listOf(false, true), calls)
    }
}
