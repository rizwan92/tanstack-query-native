package querynative

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Ports of TanStack `onlineManager.test.tsx` (commit 40991b1). */
class TqOnlineManagerTest {

    @Test
    fun TQ_onlineManager_11_listenersRunOncePerChange() {
        val online = OnlineManager()
        val calls = mutableListOf<Boolean>()
        online.subscribe { calls += it }
        online.setOnline(false)
        online.setOnline(false)
        assertEquals(listOf(false), calls)
        online.setOnline(true)
        online.setOnline(true)
        assertEquals(listOf(false, true), calls)
    }

    @Test
    fun TQ_onlineManager_4_replacingTheEventListenerRunsThePreviousCleanup() {
        val online = OnlineManager()
        var remove1 = 0
        var remove2 = 0
        online.setEventListener { { remove1++ } }
        online.setEventListener { { remove2++ } }
        assertEquals(1, remove1)
        assertEquals(0, remove2)
    }

    @Test
    fun TQ_onlineManager_3_setupGetsTheOnlineSetter() {
        val online = OnlineManager()
        var setOnline: ((Boolean) -> Unit)? = null
        online.setEventListener { set -> setOnline = set; null }
        setOnline!!(false)
        assertFalse(online.isOnline)
        setOnline!!(true)
        assertTrue(online.isOnline)
    }

    @Test
    fun TQ_onlineManager_8_cleanupRunsWhenTheLastListenerLeaves() {
        val online = OnlineManager()
        var setups = 0
        var cleanups = 0
        val a = online.subscribe { }
        online.setEventListener { setups++; { cleanups++ } }
        val b = online.subscribe { }
        assertEquals(1, setups)
        a.dispose()
        assertEquals(0, cleanups)
        b.dispose()
        assertEquals(1, cleanups)
    }

    @Test
    fun TQ_onlineManager_9_setupIsKeptAfterTheLastListenerLeaves() {
        val online = OnlineManager()
        var setups = 0
        online.setEventListener { setups++; { } }
        val a = online.subscribe { }
        assertEquals(1, setups)
        a.dispose()
        val b = online.subscribe { }
        assertEquals(2, setups)
        b.dispose()
    }
}
