package app.gyrogolf.phone

import android.app.Activity
import android.app.Presentation
import android.opengl.GLES30
import android.opengl.GLSurfaceView
import android.os.Bundle
import android.view.Display
import android.view.WindowManager
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10

/**
 * The game's own picture on a TV, in place of Android's copy of the phone's screen.
 * A frame is `width` x `height` bytes of light, then half as many of colour (u and v in turn, for
 * every second pixel of every second row): a third of what full colour takes, and what the TV is
 * sent anyway. game/tv/tv_pack.gdshader makes it.
 */
class TvPicture(activity: Activity, display: Display, private val width: Int, private val height: Int) : Presentation(activity, display) {
    private val next = AtomicReference<ByteArray>()
    private val waiting = AtomicInteger()
    private lateinit var view: GLSurfaceView

    /** Frames handed over but not yet on the TV. */
    val backlog get() = waiting.get()

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        // Otherwise the TV takes the keyboard focus, and the game on the phone thinks it was left.
        window?.addFlags(WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        view = GLSurfaceView(context)
        view.setEGLContextClientVersion(3)
        view.setRenderer(Painter())
        view.renderMode = GLSurfaceView.RENDERMODE_WHEN_DIRTY
        setContentView(view)
    }

    /** From any thread, once shown. A frame the TV was too slow for is dropped. */
    fun add(frame: ByteArray) {
        if (frame.size != width * height * 3 / 2) return
        if (next.getAndSet(frame) == null) waiting.incrementAndGet()
        view.requestRender()
    }

    private inner class Painter : GLSurfaceView.Renderer {
        private var across = 0
        private var down = 0
        private var ready = false

        override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
            ready = false
            val program = GLES30.glCreateProgram()
            for ((kind, code) in listOf(GLES30.GL_VERTEX_SHADER to CORNERS, GLES30.GL_FRAGMENT_SHADER to COLOURS)) {
                val shader = GLES30.glCreateShader(kind)
                GLES30.glShaderSource(shader, code)
                GLES30.glCompileShader(shader)
                GLES30.glAttachShader(program, shader)
            }
            GLES30.glLinkProgram(program)
            GLES30.glUseProgram(program)
            GLES30.glPixelStorei(GLES30.GL_UNPACK_ALIGNMENT, 1)
            val textures = IntArray(2)
            GLES30.glGenTextures(2, textures, 0)
            for (i in 0..1) {
                GLES30.glActiveTexture(GLES30.GL_TEXTURE0 + i)
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, textures[i])
                GLES30.glTexStorage2D(GLES30.GL_TEXTURE_2D, 1, if (i == 0) GLES30.GL_R8 else GLES30.GL_RG8, width shr i, height shr i)
                for (edge in listOf(GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_TEXTURE_WRAP_T)) {
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, edge, GLES30.GL_CLAMP_TO_EDGE)
                }
                for (size in listOf(GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_TEXTURE_MAG_FILTER)) {
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, size, GLES30.GL_LINEAR)
                }
                GLES30.glUniform1i(GLES30.glGetUniformLocation(program, if (i == 0) "light" else "colour"), i)
            }
        }

        override fun onSurfaceChanged(gl: GL10?, w: Int, h: Int) {
            across = w
            down = h
        }

        override fun onDrawFrame(gl: GL10?) {
            next.getAndSet(null)?.let { frame ->
                upload(0, GLES30.GL_RED, frame, 0)
                upload(1, GLES30.GL_RG, frame, width * height)
                waiting.decrementAndGet()
                ready = true
            }
            GLES30.glClearColor(0f, 0f, 0f, 1f)
            GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT)
            if (!ready) return
            // As large as fits: not every TV or projector is exactly 16 by 9.
            val w = minOf(across, down * width / height)
            val h = minOf(down, across * height / width)
            GLES30.glViewport((across - w) / 2, (down - h) / 2, w, h)
            GLES30.glDrawArrays(GLES30.GL_TRIANGLE_STRIP, 0, 4)
        }

        private fun upload(i: Int, format: Int, frame: ByteArray, from: Int) {
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0 + i)
            GLES30.glTexSubImage2D(GLES30.GL_TEXTURE_2D, 0, 0, 0, width shr i, height shr i, format, GLES30.GL_UNSIGNED_BYTE, ByteBuffer.wrap(frame).position(from))
        }
    }

    private companion object {
        /** The first row of a frame is the top one. */
        const val CORNERS = """#version 300 es
            out vec2 at;
            void main() {
                at = vec2(gl_VertexID & 1, gl_VertexID >> 1);
                gl_Position = vec4(at.x * 2.0 - 1.0, 1.0 - at.y * 2.0, 0.0, 1.0);
            }"""

        /** Back from the numbers tv_pack.gdshader made (BT.709, full range). */
        const val COLOURS = """#version 300 es
            precision highp float;
            uniform sampler2D light;
            uniform sampler2D colour;
            in vec2 at;
            out vec4 pixel;
            void main() {
                float y = texture(light, at).r;
                vec2 c = texture(colour, at).rg - 128.0 / 255.0;
                pixel = vec4(y + 1.5748 * c.y, y - 0.1873 * c.x - 0.4681 * c.y, y + 1.8556 * c.x, 1.0);
            }"""
    }
}
