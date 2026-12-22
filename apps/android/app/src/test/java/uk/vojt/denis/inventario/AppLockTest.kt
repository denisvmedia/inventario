package uk.vojt.denis.inventario

import org.junit.Assert.*
import org.junit.Test

class AppLockTest {
    private class Memory(var saved: LockState? = null) : LockStore {
        override fun read() = saved
        override fun write(value: LockState?) { saved = value }
    }

    private var now = 1_000_000L
    private fun lock(store: Memory) = AppLock(store, { "proof of $it" }, { now })
    private fun locked(store: Memory = Memory()): AppLock {
        lock(store).choose("2580")
        return lock(store)
    }

    @Test fun asksForThePinAfterAStart() {
        val store = Memory()
        val first = lock(store)
        assertFalse(first.locked)
        first.choose("2580")
        assertFalse("setting a PIN does not lock the open app", first.locked)
        assertFalse("the store never holds the PIN itself", store.saved!!.salt.contains("2580"))

        val next = lock(store)
        assertTrue(next.locked)
        assertFalse(next.check("2581"))
        assertTrue(next.check("2580"))
        next.unlock()
        assertFalse(next.locked)
    }

    @Test fun locksOnlyWhenTheAppWasAwayLongEnough() {
        val lock = locked()
        lock.unlock()
        lock.leave()
        now += 59_999
        lock.comeBack()
        assertFalse(lock.locked)
        lock.leave()
        now += 60_000
        lock.comeBack()
        assertTrue(lock.locked)
        lock.unlock()
        lock.change(minutes = 0)
        lock.leave()
        lock.comeBack()
        assertTrue("0 minutes means right away", lock.locked)
    }

    @Test fun wrongPinsCostTimeThatARestartDoesNotGiveBack() {
        val store = Memory()
        val lock = locked(store)
        repeat(4) { assertFalse(lock.check("0000")) }
        assertEquals(0, lock.wait())
        assertFalse(lock.check("0000"))
        assertEquals(30_000, lock.wait())
        assertFalse("the right PIN waits as well", lock.check("2580"))
        assertEquals("an attempt during the wait does not count", 5, store.saved!!.misses)
        now += 10_000
        assertEquals(20_000, lock(store).wait())
        now += 20_000
        assertFalse(lock.check("0000"))
        assertEquals(60_000, lock.wait())
        now += 60_000
        assertTrue(lock.check("2580"))
        assertEquals(0, store.saved!!.misses)
    }

    @Test fun aRestartOfThePhoneKeepsTheWaitWithinItsLength() {
        val store = Memory()
        val lock = locked(store)
        repeat(5) { lock.check("0000") }
        now = 500
        assertEquals(30_000, lock(store).wait())
    }

    @Test fun theWaitGrowsToAQuarterOfAnHour() {
        assertEquals(listOf(0L, 0L, 30_000L, 60_000L, 120_000L, 240_000L, 480_000L, 900_000L, 900_000L),
            listOf(0, 4, 5, 6, 7, 8, 9, 10, 60).map(AppLock::pause))
    }

    @Test fun aNewPinKeepsTheSettingsAndRemovingItOpensTheApp() {
        val store = Memory()
        val lock = locked(store)
        lock.change(minutes = 15, fingerprint = true)
        lock.choose("135790")
        assertEquals(6, store.saved!!.digits)
        assertEquals(15, store.saved!!.minutes)
        assertTrue(store.saved!!.fingerprint)
        assertFalse(lock.check("2580"))
        assertTrue(lock.check("135790"))
        lock.remove()
        assertNull(store.saved)
        assertFalse(lock.locked)
    }

    @Test fun aBrokenKeyStoreDoesNotOpenTheApp() {
        val store = Memory()
        locked(store)
        val lock = AppLock(store, { error("no key store") }, { now })
        assertFalse(lock.check("2580"))
        assertTrue(lock.locked)
    }

    @Test fun refusesThePinsAChildTriesFirst() {
        listOf("1111", "1234", "4321", "012345").forEach { assertTrue(it, AppLock.isEasy(it)) }
        listOf("2580", "1357", "1123", "9870").forEach { assertFalse(it, AppLock.isEasy(it)) }
    }
}
