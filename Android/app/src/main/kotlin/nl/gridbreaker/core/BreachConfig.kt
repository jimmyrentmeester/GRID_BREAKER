package nl.gridbreaker.core

import kotlin.math.*

/// Everything that can sit on a BREACH grid: five kinds in a run, and the pieces that
/// campaign rules add. The raw value doubles as the shape index the renderer uses, so
/// the order is part of the contract.
enum class BreachKind {
    daemon, armored, cache, firewall, worm,
    packet, port, segment, key, bar, ice;

    val title: String get() {
        when (this) {
            daemon -> return "DAEMON"
            armored -> return "ARMORED"
            cache -> return "DATA CACHE"
            firewall -> return "FIREWALL"
            worm -> return "WORM"
            packet -> return "PACKET"
            port -> return "PORT"
            segment -> return "SEGMENT"
            key -> return "KEY"
            bar -> return "GOLD"
            ice -> return "ICE"
        }
    }

    /// One line for the first time you meet it in a run. A daemon needs none.
    val introduction: String? get() {
        when (this) {
            daemon, packet, port, segment, key, bar, ice -> return null
            armored -> return "Link two others first, then this one"
            cache -> return "Pays the most, leaves the soonest"
            firewall -> return "Cuts your line. Draw around it"
            worm -> return "Coils up, then hops one cell"
        }
    }
}

/// Roguelite upgrades for a single BREACH run: after every breached core you draft
/// one of three. They stack up to `maxLevel` and are gone when the run ends. No
/// rarity tiers and nothing to buy: every exploit is equally likely to show up.
///
/// The case order is the draft pool order, so it is load-bearing for replays.
enum class BreachExploit {
    fork, amp, ghost, cold, leech, circuit, buffer, honeypot, reboot, surge, primer, burner;

    val id: String get() = name

    val maxLevel: Int get() {
        when (this) {
            reboot, burner -> return 1
            circuit, honeypot, primer -> return 2
            else -> return 3
        }
    }

    val title: String get() {
        when (this) {
            fork -> return "Fork"
            amp -> return "Amplifier"
            ghost -> return "Ghost line"
            cold -> return "Cold boot"
            leech -> return "Leech"
            circuit -> return "Short circuit"
            buffer -> return "Deep buffer"
            honeypot -> return "Honeypot"
            reboot -> return "Reboot"
            surge -> return "Surge"
            primer -> return "Primer"
            burner -> return "Burner"
        }
    }

    val detail: String get() {
        when (this) {
            fork -> return "Every detonation arcs to a neighbouring daemon."
            amp -> return "Each extra link multiplies harder."
            ghost -> return "Pass through one firewall per layer."
            cold -> return "The grid slows down while you hold a line."
            leech -> return "Every link feeds you more RAM."
            circuit -> return "Close a loop with 3 links. Loops hit harder."
            buffer -> return "+5s maximum RAM, filled now."
            honeypot -> return "Gold caches spawn far more often."
            reboot -> return "Once per run: survive running out of RAM."
            surge -> return "Fever charges 35% faster."
            primer -> return "Every line starts one link stronger."
            burner -> return "Lines of 5+ burn the firewalls beside them."
        }
    }

    /// SF Symbol shown on the draft card and in the HUD.
    val symbol: String get() {
        when (this) {
            fork -> return "arrow.triangle.branch"
            amp -> return "waveform.path.ecg"
            ghost -> return "eye.slash.fill"
            cold -> return "snowflake"
            leech -> return "drop.fill"
            circuit -> return "arrow.triangle.2.circlepath"
            buffer -> return "memorychip"
            honeypot -> return "cube.fill"
            reboot -> return "power"
            surge -> return "bolt.fill"
            primer -> return "plus.diamond.fill"
            burner -> return "flame.fill"
        }
    }
}

/// Every balance number of BREACH. Tuned with scripted bots (docs/CONCEPTS.md); the
/// golden traces in `scripts/enginecheck` pin the behaviour, so changing a value here
/// means regenerating them.
data class BreachConfig(
    // RAM: the clock you are always racing.
    var ramBase: Double = 20.0,
    var drain: Double = 1.0,
    var drainPerLayer: Double = 0.07,
    var drainAccel: Double = 0.008,
    /// Extra drain per second while a line is held: greed has a price.
    var holdDrain: Double = 0.5,
    var refillLink: Double = 0.42,
    var refillSolo: Double = 0.25,
    var refillLong: Double = 0.22,
    var refillLayer: Double = 12.0,
    var cutCost: Double = 3.0,
    // Node lifespans.
    var baseLife: Double = 3.6,
    var lifeDecay: Double = 0.93,
    var minLife: Double = 1.7,
    var firewallLife: Double = 3.4,
    // Spawning.
    var spawn: Double = 0.50,
    var spawnDecay: Double = 0.94,
    var minSpawn: Double = 0.24,
    var targetBase: Double = 5.0,
    var targetPerLayer: Double = 0.55,
    var firewallChance: Double = 0.05,
    var firewallPerLayer: Double = 0.012,
    var firewallMax: Double = 0.15,
    var cacheChance: Double = 0.05,
    var armoredChance: Double = 0.16,
    var armoredFrom: Int = 2,
    var wormChance: Double = 0.10,
    var wormFrom: Int = 3,
    var wormHop: Double = 0.8,
    var cooldown: Double = 0.32,
    // Scoring. Damage to the core and score are the same number.
    var multPerLink: Double = 0.5,
    var ampPerLevel: Double = 0.12,
    /// Early cores take several lines from a good player, also in Fever (DECISIONS D30).
    var coreBase: Double = 480.0,
    var coreGrowth: Double = 1.34,
    var bossFactor: Double = 1.35,
    var bossEvery: Int = 4,
    var breachBonus: Int = 50,
    // Fever and closed circuits.
    var heatPerLink: Double = 0.034,
    var feverTime: Double = 6.0,
    var feverMult: Double = 1.5,
    var circuitMin: Int = 4,
    var circuitMult: Double = 1.5,
    // Trace sweeps.
    var sweepFrom: Int = 3,
    var sweepEvery: Double = 7.0,
    var sweepBoss: Double = 3.4,
    var sweepWarn: Double = 1.25,
    var sweepLive: Double = 0.28,
    /// CLUTCH: let go within this many seconds of a trace hitting your line.
    var clutchWindow: Double = 0.4,
    var clutchMult: Double = 1.5,
    /// OVERKILL: leftover damage carries into the next core, up to this share of it.
    var carryMax: Double = 0.2,
    // Grid and touch.
    var gridGrowLayer: Int = 6,
    var linkRadius: Double = 0.47,
    var wallRadius: Double = 0.31,
    var breachTime: Double = 1.5,
) {
    companion object

    /// Credits a finished run pays, before the Salvage bonus. A slow curve: scores grow
    /// with every layer, what they buy should not.
    fun credits(score: Int): Double {
        return if (score > 0) 3.2 * score.toDouble().pow(0.55) else 0.0
    }

    fun points(kind: BreachKind): Int {
        when (kind) {
            daemon -> return 10
            armored -> return 25
            cache -> return 40
            worm -> return 20
            firewall, packet, port, ice -> return 0
            segment -> return 15
            key, bar -> return 20
        }
    }
}

/// What the player's permanent Cyberdeck contributes to a BREACH run. Smaller per
/// level than in Endless, because exploits already grow a run from the inside.
data class BreachDeck(
    var ramBonus: Double = 0.0,
    var linkBonus: Double = 0.0,
    /// Firewalls the line may pass through, once each, for the whole run.
    var ghosts: Int = 0,
    var feverBonus: Double = 0.0,
    /// An exploit that is installed before the first layer.
    var start: BreachExploit? = null,
) {
    constructor(deck: Cyberdeck) : this(
        ramBonus = ramPerLevel * deck.ramLevel.toDouble(),
        linkBonus = linkPerLevel * deck.decodeSpeedLevel.toDouble(),
        ghosts = deck.shieldLevel,
        feverBonus = feverPerLevel * deck.feverLevel.toDouble(),
        start = deck.start?.takeIf { it.isMaxed(deck) }?.startExploit,
    )

    companion object {
        val starter: BreachDeck = BreachDeck()
        /// The daily: the same for everyone, or bought upgrades would decide the score.
        val daily: BreachDeck = BreachDeck(ramBonus = 4.0, linkBonus = 0.05, ghosts = 1, feverBonus = 1.0)

        const val ramPerLevel = 1.5
        const val linkPerLevel = 0.025
        const val feverPerLevel = 0.75
    }
}

