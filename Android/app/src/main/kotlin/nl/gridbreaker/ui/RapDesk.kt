package nl.gridbreaker.ui

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import nl.gridbreaker.core.Charge
import nl.gridbreaker.core.RapSheet
import nl.gridbreaker.core.Tally

/// Where charges come in: from a run, from a shop or from an older save. Puts them in the save
/// and shows what is new. It decides nothing: that is `RapSheet`.
object RapDesk {
    /// What the banner shows right now. More than one when a lot came in at once.
    var banner by mutableStateOf(listOf<Charge>())
        private set
    var waiting by mutableStateOf(listOf<Charge>())
        private set
    private var store: GameStore? = null
    /// Filed since the run began, for its recap.
    private var caught = listOf<Charge>()

    val sheet: RapSheet get() = store?.rapSheet ?: RapSheet()

    /// What the save already earned is old news: it waits on the sheet, marked as new, without a banner.
    fun open(store: GameStore) {
        this.store = store
        store.updateSheet()
        caught = listOf()
        dismiss()
    }

    // MARK: Runs

    fun beginRun() { caught = listOf() }

    /// Charges filed in the middle of a run on BREACH rules, or its last word.
    fun commit(copy: RapSheet, filed: List<Charge>) = take(filed + store?.updateSheet { merge(copy) }.orEmpty())

    /// Classic has no witness: its few charges are noted one by one.
    fun note(tally: Tally, value: Int = 1) {
        if (sheet[tally] < value) { take(store?.updateSheet { raise(tally, value) }.orEmpty()) }
    }

    /// The end of a run, after it was banked. Returns everything it brought; the recap shows it, so the banner goes.
    fun close(): List<Charge> {
        take(store?.updateSheet().orEmpty())
        dismiss()
        return caught
    }

    // MARK: Menus

    /// Picks up what happened outside a run: a purchase, a look, an update of the game.
    fun review() = take(store?.updateSheet().orEmpty())

    fun markRead() { store?.updateSheet { unread.clear() } }

    // MARK: Banner

    private fun take(filed: List<Charge>) {
        caught = caught + filed
        waiting = waiting + filed
    }

    /// Puts up the next one, or all of them when there are many. The banner itself keeps the time.
    fun showNext(): List<Charge> {
        val batch = if (waiting.size > 2) waiting else waiting.take(1)
        waiting = waiting.drop(batch.size)
        banner = batch
        if (batch.isNotEmpty()) {
            AudioEngine.play(Sfx.milestone)
            Haptics.success()
        }
        return batch
    }

    fun takeDown(batch: List<Charge>) { if (banner === batch) { banner = listOf() } }

    private fun dismiss() {
        waiting = listOf()
        banner = listOf()
    }
}
