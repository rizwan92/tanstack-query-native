package querynative

import kotlin.test.Test
import kotlin.test.assertEquals

/** Ports of TanStack `subscribable.test.tsx` (commit 40991b1), through the managers' listeners. */
class TqSubscribableTest {

    @Test
    fun TQ_subscribable_8_sameListenerIsRegisteredOnce() {
        val online = OnlineManager()
        var calls = 0
        val listener: (Boolean) -> Unit = { calls++ }
        online.addListener(listener)
        online.addListener(listener)
        online.setOnline(false)
        assertEquals(1, calls)
        val handle = online.addListener(listener)
        handle.dispose()
        online.setOnline(true)
        assertEquals(1, calls) // one dispose removes the single registration
    }
}
