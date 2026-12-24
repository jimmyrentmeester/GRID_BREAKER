package nl.gridbreaker.platform

import android.content.res.AssetManager
import android.graphics.BitmapFactory
import android.opengl.GLES30.*
import android.opengl.GLUtils
import android.util.Log
import nl.gridbreaker.ui.StageFrame
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.max

/// Draws one picture of the stage: the tunnel, everything on the board, the glow around it, and
/// the finish. The same five steps as BreachRenderer.swift. Lives on one graphics thread.
class StageRenderer(private val assets: AssetManager) {
    private class Program(val id: Int) {
        val uniforms = StageFrame.names.map { glGetUniformLocation(id, it) }
        val step = glGetUniformLocation(id, "uStep")
        val bloom = glGetUniformLocation(id, "uBloom")
    }
    private class Target(val texture: Int, val buffer: Int, val width: Int, val height: Int)

    private val tunnel: Program
    /// The four parts of quad.frag. All but the first are only built once they are needed.
    private val quad = arrayOfNulls<Program>(4)
    private val down: Program
    private val up: Program
    private val finish: Program
    private val vertices = IntArray(2)      // one empty, one for the quads
    private val quads = IntArray(1)
    private val upload = ByteBuffer.allocateDirect(StageFrame.maxQuads * 64).order(ByteOrder.nativeOrder()).asFloatBuffer()
    private val rich: Boolean
    /// The signs of Runes and Neo-Tokyo.
    private val signs = IntArray(1)
    private var scene: Target? = null
    private var glow = listOf<Target>()
    /// How bright light may get in the pictures in between.
    var format = ""
        private set

    init {
        tunnel = program("screen.vert", "tunnel.frag")
        quad[0] = program("quad.vert", "quad.frag", 0)
        down = program("screen.vert", "down.frag")
        up = program("screen.vert", "up.frag")
        finish = program("screen.vert", "finish.frag")

        glGenVertexArrays(2, vertices, 0)
        glGenBuffers(1, quads, 0)
        glBindVertexArray(vertices[1])
        glBindBuffer(GL_ARRAY_BUFFER, quads[0])
        for (i in 0 until 4) {
            glEnableVertexAttribArray(i)
            glVertexAttribDivisor(i, 1)
        }
        glGenTextures(1, signs, 0)
        glBindTexture(GL_TEXTURE_2D, signs[0])
        smooth()
        assets.open("shaders/signs.png").use(BitmapFactory::decodeStream).let {
            GLUtils.texImage2D(GL_TEXTURE_2D, 0, it, 0)
            it.recycle()
        }
        glDisable(GL_DEPTH_TEST)
        glDisable(GL_DITHER)
        val extensions = glGetString(GL_EXTENSIONS).orEmpty()
        rich = "EXT_color_buffer_float" in extensions || "EXT_color_buffer_half_float" in extensions
    }

    private fun text(name: String) = assets.open("shaders/$name").use { it.readBytes().decodeToString() }

    private fun shader(kind: Int, name: String, part: Int): Int {
        val id = glCreateShader(kind)
        glShaderSource(id, text("common.glsl") + "\n#define PART $part\n" + text(name))
        glCompileShader(id)
        val ok = IntArray(1)
        glGetShaderiv(id, GL_COMPILE_STATUS, ok, 0)
        check(ok[0] != 0) { "$name $part: ${glGetShaderInfoLog(id)}" }
        return id
    }

    private fun program(vertex: String, fragment: String, part: Int = 0): Program {
        val id = glCreateProgram()
        val parts = listOf(shader(GL_VERTEX_SHADER, vertex, part), shader(GL_FRAGMENT_SHADER, fragment, part))
        parts.forEach { glAttachShader(id, it) }
        glLinkProgram(id)
        parts.forEach { glDeleteShader(it) }
        val ok = IntArray(1)
        glGetProgramiv(id, GL_LINK_STATUS, ok, 0)
        check(ok[0] != 0) { "$fragment $part: ${glGetProgramInfoLog(id)}" }
        return Program(id)
    }

    private fun smooth() {
        for (k in intArrayOf(GL_TEXTURE_MIN_FILTER, GL_TEXTURE_MAG_FILTER)) { glTexParameteri(GL_TEXTURE_2D, k, GL_LINEAR) }
        for (k in intArrayOf(GL_TEXTURE_WRAP_S, GL_TEXTURE_WRAP_T)) { glTexParameteri(GL_TEXTURE_2D, k, GL_CLAMP_TO_EDGE) }
    }

    private fun target(width: Int, height: Int): Target {
        val ids = IntArray(2)
        glGenTextures(1, ids, 0)
        glGenFramebuffers(1, ids, 1)
        glBindTexture(GL_TEXTURE_2D, ids[0])
        // A chip that cannot draw into half floats loses only the brightest highlights.
        glTexStorage2D(GL_TEXTURE_2D, 1, if (rich) GL_RGBA16F else GL_RGB10_A2, width, height)
        format = if (rich) "RGBA16F" else "RGB10_A2"
        smooth()
        glBindFramebuffer(GL_FRAMEBUFFER, ids[1])
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, ids[0], 0)
        val state = glCheckFramebufferStatus(GL_FRAMEBUFFER)
        if (state != GL_FRAMEBUFFER_COMPLETE) { Log.w(StageThread.TAG, "target ${width}x$height incomplete: $state") }
        return Target(ids[0], ids[1], width, height)
    }

    private fun drop(target: Target) {
        glDeleteFramebuffers(1, intArrayOf(target.buffer), 0)
        glDeleteTextures(1, intArrayOf(target.texture), 0)
    }

    private fun size(width: Int, height: Int): Target {
        scene?.let { if (it.width == width && it.height == height) return it }
        scene?.let(::drop)
        glow.forEach(::drop)
        val made = target(width, height)
        val levels = mutableListOf<Target>()
        var w = width; var h = height
        while ((levels.size < 5 || h > 54) && levels.size < 9) {
            w = max(2, w / 2); h = max(2, h / 2)
            levels.add(target(w, h))
        }
        scene = made
        glow = levels
        return made
    }

    private fun use(program: Program, frame: StageFrame) {
        glUseProgram(program.id)
        var at = 0
        for ((i, name) in StageFrame.names.withIndex()) {
            val n = if (name == "uWaves") 4 else 1
            val place = program.uniforms[i]
            if (place >= 0) { glUniform4fv(place, n, frame.uniforms, at * 4) }
            at += n
        }
    }

    private fun into(target: Target) {
        glBindFramebuffer(GL_FRAMEBUFFER, target.buffer)
        glViewport(0, 0, target.width, target.height)
    }

    /// The part of quad.frag that a quad needs, or -1 when any of them will do.
    private fun part(quads: FloatArray, at: Int): Int = when ((quads[at + 5] + 0.5f).toInt()) {
        1 -> if (quads[at + 12] > 99.5f) 1 else if (quads[at + 12] > 7.5f) 3 else 0
        2, 3, 4 -> -1
        5 -> if (quads[at + 14] > 0.5f) 2 else 0
        in 10..16 -> 3
        17 -> 2
        else -> 0
    }

    private fun build(part: Int): Program {
        val began = System.nanoTime()
        return program("quad.vert", "quad.frag", part).also {
            quad[part] = it
            Log.i(StageThread.TAG, "part $part in ${(System.nanoTime() - began) / 1_000_000} ms")
        }
    }

    /// `quality`: how many of the pixels are really worked out, along one side.
    fun draw(frame: StageFrame, width: Int, height: Int, quality: Float) {
        val scene = size(max(16, (width * quality).toInt()), max(16, (height * quality).toInt()))
        glActiveTexture(GL_TEXTURE0)

        into(scene)
        glDisable(GL_BLEND)
        glBindVertexArray(vertices[0])
        use(tunnel, frame)
        glDrawArrays(GL_TRIANGLES, 0, 3)

        if (frame.count > 0) {
            glEnable(GL_BLEND)
            glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
            glBindTexture(GL_TEXTURE_2D, signs[0])      // its sampler reads place 0, like every other
            glBindVertexArray(vertices[1])
            glBindBuffer(GL_ARRAY_BUFFER, quads[0])
            upload.clear()
            upload.put(frame.quads, 0, frame.count * 16).flip()
            glBufferData(GL_ARRAY_BUFFER, frame.count * 64, upload, GL_STREAM_DRAW)
            // In order, in stretches that one program can draw.
            var from = 0
            while (from < frame.count) {
                var part = -1; var until = from
                while (until < frame.count) {
                    val needs = part(frame.quads, until * 16)
                    if (needs >= 0 && part >= 0 && needs != part) break
                    if (needs >= 0) { part = needs }
                    until += 1
                }
                part = max(part, 0)
                use(quad[part] ?: build(part), frame)
                for (i in 0 until 4) { glVertexAttribPointer(i, 4, GL_FLOAT, false, 64, from * 64 + i * 16) }
                glDrawArraysInstanced(GL_TRIANGLE_STRIP, 0, 4, until - from)
                from = until
            }
        }

        glDisable(GL_BLEND)
        glBindVertexArray(vertices[0])
        glUseProgram(down.id)
        var source = scene
        for ((i, level) in glow.withIndex()) {
            into(level)
            glBindTexture(GL_TEXTURE_2D, source.texture)
            glUniform4f(down.step, 0.75f / source.width, 0.75f / source.height, if (i == 0) 1f else 0f, 0f)
            glDrawArrays(GL_TRIANGLES, 0, 3)
            source = level
        }
        glEnable(GL_BLEND)
        glBlendFunc(GL_ONE, GL_ONE)
        glUseProgram(up.id)
        for (i in glow.lastIndex downTo 1) {
            into(glow[i - 1])
            glBindTexture(GL_TEXTURE_2D, glow[i].texture)
            glUniform4f(up.step, 1f / glow[i].width, 1f / glow[i].height, 0.85f, 0f)
            glDrawArrays(GL_TRIANGLES, 0, 3)
        }

        glDisable(GL_BLEND)
        glBindFramebuffer(GL_FRAMEBUFFER, 0)
        glViewport(0, 0, width, height)
        use(finish, frame)
        glUniform1i(finish.bloom, 1)
        glActiveTexture(GL_TEXTURE1)
        glBindTexture(GL_TEXTURE_2D, glow[0].texture)
        glActiveTexture(GL_TEXTURE0)
        glBindTexture(GL_TEXTURE_2D, scene.texture)
        glDrawArrays(GL_TRIANGLES, 0, 3)
    }
}
