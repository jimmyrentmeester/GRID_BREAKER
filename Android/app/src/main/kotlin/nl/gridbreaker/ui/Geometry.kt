package nl.gridbreaker.ui

import androidx.compose.ui.graphics.Color
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

// The small number types of the stage. Everything is in dp of the full screen.

data class Vec(val x: Double, val y: Double) {
    constructor(x: Number, y: Number) : this(x.toDouble(), y.toDouble())
    constructor(both: Double) : this(both, both)

    operator fun plus(o: Vec) = Vec(x + o.x, y + o.y)
    operator fun minus(o: Vec) = Vec(x - o.x, y - o.y)
    operator fun times(k: Double) = Vec(x * k, y * k)
    operator fun div(k: Double) = Vec(x / k, y / k)

    companion object { val zero = Vec(0.0, 0.0) }
}

fun length(v: Vec) = hypot(v.x, v.y)
fun distance(a: Vec, b: Vec) = hypot(a.x - b.x, a.y - b.y)
fun dot(a: Vec, b: Vec) = a.x * b.x + a.y * b.y

/// A colour as the shaders want it, or any other three numbers that belong together.
data class Tint(val x: Double, val y: Double, val z: Double) {
    constructor(x: Number, y: Number, z: Number) : this(x.toDouble(), y.toDouble(), z.toDouble())

    operator fun plus(o: Tint) = Tint(x + o.x, y + o.y, z + o.z)
    operator fun times(k: Double) = Tint(x * k, y * k, z * k)
    operator fun div(k: Double) = Tint(x / k, y / k, z / k)
    val peak: Double get() = max(x, max(y, z))
}

fun distance(a: Tint, b: Tint) = kotlin.math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) + (a.z - b.z) * (a.z - b.z))
fun mix(a: Tint, b: Tint, t: Double) = Tint(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)

val Color.tint: Tint get() = Tint(red, green, blue)
fun Color(tint: Tint): Color = Color(channel(tint.x), channel(tint.y), channel(tint.z))
private fun channel(v: Double) = min(1.0, max(0.0, v)).toFloat()

data class Extent(val width: Double, val height: Double)

/// A rectangle: origin and size.
data class Area(val x: Double, val y: Double, val width: Double, val height: Double) {
    val minX: Double get() = x
    val minY: Double get() = y
    val maxX: Double get() = x + width
    val maxY: Double get() = y + height
    val midX: Double get() = x + width / 2
    val midY: Double get() = y + height / 2

    companion object { val zero = Area(0.0, 0.0, 0.0, 0.0) }
}

/// Only for looks: nothing the rules can see is ever random here.
fun between(low: Number, high: Number) = low.toDouble() + (high.toDouble() - low.toDouble()) * kotlin.random.Random.nextDouble()
