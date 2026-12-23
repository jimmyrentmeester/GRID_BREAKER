package nl.gridbreaker.core

import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.withSign

/// The few standard-library habits of the Swift rules that Kotlin does differently.

/// Halves round away from zero, as on the iPhone. `Math.round` rounds them up.
fun Double.rounded(): Double = floor(abs(this) + 0.5).let { if (it - abs(this) > 0.5) it - 1 else it }.withSign(this)

/// The index of the first match, or null.
inline fun <T> List<T>.indexWhere(test: (T) -> Boolean): Int? = indexOfFirst(test).takeIf { it >= 0 }
