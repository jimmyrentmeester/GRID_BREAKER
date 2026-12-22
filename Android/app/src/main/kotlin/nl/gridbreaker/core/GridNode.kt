package nl.gridbreaker.core

import kotlin.math.*

/// A live entity occupying one cell of the grid for a bounded lifespan.
///
/// Pure value type. The engine (next milestone) owns spawning/expiry; this
/// model only describes a node's current state so any shell can render it.
data class GridNode(
    /// Flattened grid position: `row * columns + column`. Mutable: a worm hops cells
    /// and the grid escalation remaps positions.
    var cellIndex: Int,
    val type: NodeType,
    /// Seconds this node stays active before it expires on its own.
    val lifespan: Double,
    /// Session clock value (seconds) at which this node became active.
    val spawnedAt: Double,
    /// For a worm: the next clock value at which it hops to an adjacent cell.
    var nextHopAt: Double? = null,
    /// For a `powerUp`: which effect it grants when tapped.
    val powerKind: PowerUpKind? = null,
    /// DAEMON SET (PROTOCOL): 1-based position in an ordered chain that must be tapped
    /// in sequence (null = not part of a set). `setSize` is the chain length, for the
    /// order pips the renderer draws. Set nodes don't expire — they wait for the player.
    val setOrder: Int? = null,
    val setSize: Int? = null,
    val id: Int = nextID++,
    /// Remaining taps before the node is cleared (armored starts at 2).
    var hitsRemaining: Int = type.requiredTaps,
) {
    private companion object {
        var nextID = 1
    }

    /// True if this node is part of an ordered DAEMON SET chain.
    val isSetMember: Boolean get() = setOrder != null

    /// True for nodes that don't time out — they wait for the player. DAEMON SET
    /// members and DMZ PURGE `intrusion` nodes are both objective targets, so the
    /// expiry sweep skips them (the threat is the DMZ overrun, not a timeout).
    val isPersistent: Boolean get() = isSetMember || type == intrusion

    /// True once an armored daemon's shell has been breached (1 hit taken).
    val isBreached: Boolean get() = type == armoredDaemon && hitsRemaining == 1

    /// Session clock value at which this node expires if untouched.
    val expiresAt: Double get() = spawnedAt + lifespan
}
