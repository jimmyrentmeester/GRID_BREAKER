package nl.gridbreaker.core

import kotlin.math.*

/// The three daemon/node archetypes that can occupy a grid cell.
///
/// Pure value type — no UI, no I/O (ground-truth Part 3.1, "Models").
/// Mechanical properties (lifespan, hit cost, score) live in `GameConfig`,
/// not here, so balancing stays in one deterministic place.
enum class NodeType {
    /// Decodes in a single tap. Adds score + replenishes the RAM buffer.
    standardDaemon,

    /// "Security shell" — needs two taps. The first tap breaches the shell
    /// (visual change), the second eliminates it. Inspired by HardHat moles.
    armoredDaemon,

    /// Must NOT be touched. Explodes ONLY on active tap (ends the run);
    /// natural expiry is always safe (brief 10.3 — anti-frustration rule).
    firewallBomb,

    /// A rare, short-lived bonus "data cache": one tap for a big score (and RAM)
    /// spike — a tempting grab under time pressure. Harvestable like a daemon.
    dataCache,

    /// A "worm" that scuttles to an adjacent free cell on a timer — a moving target.
    /// One tap to decode (wherever it currently is); a real daemon otherwise.
    wormDaemon,

    /// A rare power-up pickup. One tap triggers its `PowerUpKind` effect (it carries
    /// no score). Harvestable; a missed one expires harmlessly.
    powerUp,

    /// A hostile node in a DMZ PURGE objective (PROTOCOL): one tap to clear. Fills a
    /// DMZ zone at spawn and creeps across the rest of the grid (overrun) while the
    /// zone is active. Doesn't expire — it waits, and the grid filling up ends the run.
    intrusion;

    /// How many taps are required to fully clear this node.
    val requiredTaps: Int get() {
        when (this) {
            standardDaemon -> return 1
            armoredDaemon -> return 2
            firewallBomb -> return 0 // never a valid target
            dataCache -> return 1
            wormDaemon -> return 1
            powerUp -> return 1
            intrusion -> return 1
        }
    }

    /// Whether tapping this node is a scoring action (vs. a mistake/hazard).
    val isHarvestable: Boolean get() = this != firewallBomb

    /// Whether letting this node expire costs you (RAM + combo). Only real daemons
    /// punish a timeout — a bomb expires safely (brief 10.3) and a missed bonus
    /// cache is just a missed opportunity, not a failure.
    val penalizesOnExpiry: Boolean get() {
        return this == standardDaemon || this == armoredDaemon || this == wormDaemon
    }
}

/// The effect a `.powerUp` node grants when tapped.
enum class PowerUpKind {
    timeFreeze, // RAM + node decay pause for a few seconds (a safe window)
    overclock, // score multiplier ×N for a few seconds
    purge; // instantly clears all firewall bombs on the board
}
