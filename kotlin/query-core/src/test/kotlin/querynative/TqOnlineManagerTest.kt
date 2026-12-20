package querynative

import kotlin.test.Test
import kotlin.test.assertEquals

/** Ports of TanStack `onlineManager.test.tsx` (commit 40991b1). */
class TqOnlineManagerTest {

    @Test
    fun TQ_onlineManager_11_listenersRunOncePerChange() {
        val online = OnlineManager()
        val calls = mutableListOf<Boolean>()
        online.addListener { calls += it }
        online.setOnline(false)
        online.setOnline(false)
        assertEquals(listOf(false), calls)
        online.setOnline(true)
        online.setOnline(true)
        assertEquals(listOf(false, true), calls)
    }
}
