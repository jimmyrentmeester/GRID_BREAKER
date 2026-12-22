package nl.gridbreaker.ui

/// One picture of the stage, ready for the graphics chip: the uniforms and the quads.
/// Reused from frame to frame, so drawing leaves no garbage behind.
class StageFrame {
    /// Seventeen vectors, in the order of `names`.
    val uniforms = FloatArray(17 * 4)
    /// Sixteen numbers per quad: frame, info, colour, params.
    val quads = FloatArray(maxQuads * 16)
    var count = 0

    fun set(index: Int, x: Double, y: Double, z: Double, w: Double) {
        val i = index * 4
        uniforms[i] = x.toFloat(); uniforms[i + 1] = y.toFloat(); uniforms[i + 2] = z.toFloat(); uniforms[i + 3] = w.toFloat()
    }

    fun set(index: Int, tint: Tint) = set(index, tint.x, tint.y, tint.z, 1.0)

    fun copyTo(other: StageFrame) {
        uniforms.copyInto(other.uniforms)
        quads.copyInto(other.quads, endIndex = count * 16)
        other.count = count
    }

    companion object {
        const val maxQuads = 1600
        /// The names in common.glsl; `uWaves` takes four places.
        val names = listOf("uRes", "uCA", "uCB", "uCC", "uCBG", "uCoreTint", "uWallTint", "uCore", "uBoard", "uMotion",
            "uState", "uWaves", "uFx", "uFlash")
    }
}
