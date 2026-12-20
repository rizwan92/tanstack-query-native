package querynative

import kotlin.test.Test
import kotlin.test.assertEquals

/** Ports of TanStack `notifyManager.test.tsx` (commit 40991b1). The default scheduler delivers at once (W3-12). */
class TqNotifyManagerTest {

    @Test
    fun TQ_notifyManager_1_defaultNotifyFunctionCallsTheCallback() {
        val manager = NotifyManager()
        var calls = 0
        manager.schedule { calls++ }
        assertEquals(1, calls)
    }

    @Test
    fun TQ_notifyManager_2_nestedBatchesDeliverOnceAfterTheOutermost() {
        val manager = NotifyManager()
        var level1 = 0
        var level2 = 0
        var scheduled = 0
        manager.batch {
            level1++
            manager.batch {
                level2++
                manager.schedule { scheduled++ }
            }
            assertEquals(0, scheduled)
        }
        assertEquals(1, level1)
        assertEquals(1, level2)
        assertEquals(1, scheduled)
    }

    @Test
    fun TQ_notifyManager_3_customSchedulerIsUsed() {
        val manager = NotifyManager()
        val queued = mutableListOf<() -> Unit>()
        var notified = 0
        manager.setScheduler { queued += it }
        manager.setNotifyFunction { notified++ }
        manager.batch { manager.schedule { } }
        assertEquals(1, queued.size)
        assertEquals(0, notified)
        queued.single()()
        assertEquals(1, notified)
    }

    @Test
    fun TQ_notifyManager_4_notifiesWhenTheBatchThrows() {
        val manager = NotifyManager()
        var notified = 0
        manager.setNotifyFunction { notified++ }
        runCatching {
            manager.batch {
                manager.schedule { }
                error("Foo")
            }
        }
        assertEquals(1, notified)
    }

    @Test
    fun TQ_notifyManager_5_customBatchNotifyFunctionWrapsTheBatch() {
        val manager = NotifyManager()
        var batches = 0
        val calls = mutableListOf<Int>()
        manager.setBatchNotifyFunction { batches++; it() }
        manager.batch {
            manager.schedule { calls += 1 }
            manager.schedule { calls += 2 }
        }
        assertEquals(1, batches)
        assertEquals(listOf(1, 2), calls)
    }

    @Test
    fun TQ_notifyManager_6_batchCallsPassesTheArguments() {
        val manager = NotifyManager()
        val seen = mutableListOf<Pair<Int, String>>()
        val batched = manager.batchCalls { a: Int, b: String -> seen += a to b }
        batched(1, "test")
        assertEquals(listOf(1 to "test"), seen)
    }
}
