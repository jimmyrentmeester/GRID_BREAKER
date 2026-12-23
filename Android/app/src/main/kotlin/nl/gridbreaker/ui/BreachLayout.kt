package nl.gridbreaker.ui

import kotlin.math.max
import kotlin.math.min

/// Where everything sits, in points of the full screen. Shared by the scene,
/// the HUD and touch input, so the three can never disagree.
class BreachLayout {
    var size: Extent = Extent(width = 390.0, height = 844.0)
    var top: Double = 14.0
    var board: Area = Area.zero
    var core: Vec = Vec.zero
    var coreRadius: Double = 100.0
    /// Height of the big words, clear of what they talk about.
    var headlineY: Double = 0.0

    constructor()

    constructor(size: Extent, safeTop: Double, safeBottom: Double) {
        this.size = size
        top = max(14.0, safeTop + 4.0)
        val side = minOf(size.width - 24.0, size.height * 0.485, 620.0)
        board = Area(x = (size.width - side) / 2.0, y = size.height - side - max(18.0, safeBottom + 8.0), width = side,
            height = side)
        headlineY = board.minY - 84.0
        val upper = top + 54; val lower = board.minY - 52.0
        core = Vec(x = size.width / 2.0, y = (upper + lower) / 2.0)
        coreRadius = max(40.0, minOf((lower - upper - 24.0) / 3.0, size.width * 0.32, 190.0))
    }

    /// The small screen of an example: no words, so a bigger board and the target close above it.
    private constructor(size: Extent, side: Double) {
        this.size = size
        board = Area(x = (size.width - side) / 2.0, y = size.height - side - 8.0, width = side, height = side)
        headlineY = board.minY - 14.0
        core = Vec(x = size.width / 2.0, y = board.minY / 2.0)
        coreRadius = max(16.0, (board.minY / 2.0 - 6.0) / 1.5)
    }

    /// Top edge of the RAM bar.
    val barY: Double get() = board.minY - 34.0

    fun cellSize(columns: Int): Double = board.width / columns

    fun center(cell: Int, columns: Int): Vec {
        val side = cellSize(columns)
        return Vec(x = board.minX + ((cell % columns) + 0.5) * side,
            y = board.minY + ((cell / columns) + 0.5) * side)
    }

    /// Screen point to grid units, the only coordinates the engine understands.
    fun grid(point: Vec, columns: Int): Vec {
        val side = cellSize(columns)
        return Vec(x = (point.x - board.minX) / side, y = (point.y - board.minY) / side)
    }

    companion object {
        fun example(size: Extent) = BreachLayout(size, min(size.width - 16, size.height * 0.66))
    }
}
