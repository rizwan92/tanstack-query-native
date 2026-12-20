package querynative

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Ports of TanStack `subscribable.test.tsx` (commit 40991b1), through the managers' listeners. */
class TqSubscribableTest {

    @Test
    fun TQ_subscribable_8_sameListenerIsRegisteredOnce() {
        val online = OnlineManager()
        var calls = 0
        val listener: (Boolean) -> Unit = { calls++ }
        online.subscribe(listener)
        online.subscribe(listener)
        online.setOnline(false)
        assertEquals(1, calls)
        val handle = online.subscribe(listener)
        handle.dispose()
        online.setOnline(true)
        assertEquals(1, calls) // one dispose removes the single registration
    }

    private class Counting : Subscribable<() -> Unit>() {
        var subscribes = 0
        var unsubscribes = 0

        override fun onSubscribe() {
            subscribes++
        }

        override fun onUnsubscribe() {
            unsubscribes++
        }
    }

    @Test
    fun TQ_subscribable_1_onSubscribeRunsWhenAListenerSubscribes() {
        val s = Counting()
        s.subscribe { }
        assertEquals(1, s.subscribes)
        assertEquals(0, s.unsubscribes)
    }

    @Test
    fun TQ_subscribable_2_onSubscribeRunsOncePerSubscribeCall() {
        val s = Counting()
        s.subscribe { }
        s.subscribe { }
        assertEquals(2, s.subscribes)
    }

    @Test
    fun TQ_subscribable_3_onUnsubscribeRunsWhenAListenerLeaves() {
        val s = Counting()
        s.subscribe { }.dispose()
        assertEquals(1, s.unsubscribes)
    }

    @Test
    fun TQ_subscribable_4_noListenersAtFirst() {
        assertFalse(Counting().hasListeners())
    }

    @Test
    fun TQ_subscribable_5_hasListenersWhileSubscribed() {
        val s = Counting()
        s.subscribe { }
        assertTrue(s.hasListeners())
    }

    @Test
    fun TQ_subscribable_6_noListenersAfterTheLastLeaves() {
        val s = Counting()
        s.subscribe { }.dispose()
        assertFalse(s.hasListeners())
    }

    @Test
    fun TQ_subscribable_7_stillHasListenersWhileOneRemains() {
        val s = Counting()
        val first = s.subscribe { }
        s.subscribe { }
        first.dispose()
        assertTrue(s.hasListeners())
    }
}
