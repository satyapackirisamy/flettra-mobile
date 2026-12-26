package com.flettra.app

import android.app.Activity
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.media.MediaMuxer
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES20
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.view.Surface
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer

/**
 * Native side of the `flettra/route_film_encoder` channel: turns the frames
 * Dart draws into an H.264 MP4 with [MediaCodec] and [MediaMuxer], on the
 * phone, with no audio track.
 *
 * Dart calls `start` once, `appendFrame` once per frame (RGBA bytes, top row
 * first), then `finish`, or `cancel` at any point. Each `appendFrame` is
 * answered only after the frame has gone to the encoder, which is what holds
 * Dart back from drawing faster than the encoder takes.
 *
 * Frames reach the encoder through its input [Surface]: each one is uploaded
 * as a texture and drawn with OpenGL ES, stamped with its exact time. The
 * other way in, filling the encoder's YUV buffers by hand, depends on a
 * layout (planar or semi-planar, stride, padding) that differs from one chip
 * maker to the next and is the usual cause of green or sheared video. The
 * surface is the path the camera and screen recorder use on every phone, and
 * the colour conversion is done by the GPU instead of a loop over two million
 * pixels.
 *
 * All encoder work runs on one background thread; answers go back on the
 * main thread. Any failure releases the codec and the muxer and deletes the
 * part-written file.
 */
class RouteFilmEncoderChannel private constructor(private val activity: Activity) :
    MethodChannel.MethodCallHandler {

    companion object {
        private const val CHANNEL = "flettra/route_film_encoder"

        fun register(messenger: BinaryMessenger, activity: Activity) {
            MethodChannel(messenger, CHANNEL)
                .setMethodCallHandler(RouteFilmEncoderChannel(activity))
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private var thread: HandlerThread? = null
    private var worker: Handler? = null

    // Touched only on the worker thread.
    private var session: FilmSession? = null

    private fun worker(): Handler {
        worker?.let { return it }
        val made = HandlerThread("route-film-encoder").also { it.start() }
        thread = made
        return Handler(made.looper).also { worker = it }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                val width = call.argument<Number>("width")?.toInt() ?: 0
                val height = call.argument<Number>("height")?.toInt() ?: 0
                val fps = call.argument<Number>("fps")?.toInt() ?: 0
                val bitrate = call.argument<Number>("bitrate")?.toInt() ?: 0
                val path = call.argument<String>("path").orEmpty()
                if (width <= 0 || height <= 0 || width % 2 != 0 || height % 2 != 0 ||
                    fps <= 0 || bitrate <= 0 || path.isEmpty()
                ) {
                    result.error("bad_args", "start needs width, height, fps, bitrate and path", null)
                    return
                }
                keepScreenOn(true)
                run(result) {
                    // A film left open by a hot restart or an earlier failure.
                    session?.release(deleteFile = true)
                    session = null
                    val made = FilmSession(width, height, fps, bitrate, path)
                    try {
                        made.start()
                    } catch (e: Throwable) {
                        made.release(deleteFile = true)
                        throw e
                    }
                    session = made
                    null
                }
            }

            "appendFrame" -> {
                val frame = call.arguments as? ByteArray
                if (frame == null) {
                    result.error("bad_args", "appendFrame needs the frame's bytes", null)
                    return
                }
                run(result) {
                    val open = session ?: throw FilmException("not_started", "appendFrame before start")
                    open.append(frame)
                    null
                }
            }

            "finish" -> run(result) {
                val open = session ?: throw FilmException("not_started", "finish before start")
                val path = open.finish()
                session = null
                keepScreenOn(false)
                path
            }

            "cancel" -> run(result, releaseOnError = false) {
                abandon()
                null
            }

            else -> result.notImplemented()
        }
    }

    /**
     * Runs [work] on the worker thread and answers [result] on the main one.
     * A failure closes the film and deletes its file before it is reported.
     */
    private fun run(
        result: MethodChannel.Result,
        releaseOnError: Boolean = true,
        work: () -> Any?,
    ) {
        worker().post {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Throwable) {
                if (releaseOnError) abandon()
                val code = (e as? FilmException)?.code ?: "encoder"
                val message = "${e.javaClass.simpleName}: ${e.message}"
                main.post { result.error(code, message, null) }
            }
        }
    }

    private fun abandon() {
        try {
            session?.release(deleteFile = true)
        } catch (_: Throwable) {
            // Nothing more can be released.
        }
        session = null
        keepScreenOn(false)
    }

    /**
     * The phone must not sleep while a film is being made. This is a window
     * flag, not a wake lock, so it needs no permission and ends with the
     * window.
     */
    private fun keepScreenOn(on: Boolean) {
        main.post {
            val window = activity.window ?: return@post
            if (on) {
                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }
    }
}

private class FilmException(val code: String, message: String) : Exception(message)

/** One film: a codec, a muxer and the GL surface between Dart and the codec. */
private class FilmSession(
    private val width: Int,
    private val height: Int,
    private val fps: Int,
    private val bitrate: Int,
    private val path: String,
) {
    private companion object {
        const val MIME = MediaFormat.MIMETYPE_VIDEO_AVC
        const val EGL_RECORDABLE_ANDROID = 0x3142

        /** How long the encoder may stay silent before it is given up on. */
        const val STALL_MS = 8_000L

        const val VERTEX_SHADER = """
            attribute vec4 aPosition;
            attribute vec2 aTexCoord;
            varying vec2 vTexCoord;
            void main() {
                gl_Position = aPosition;
                vTexCoord = aTexCoord;
            }
        """

        const val FRAGMENT_SHADER = """
            precision mediump float;
            varying vec2 vTexCoord;
            uniform sampler2D uTexture;
            void main() {
                gl_FragColor = vec4(texture2D(uTexture, vTexCoord).rgb, 1.0);
            }
        """

        // x, y, u, v for a strip covering the surface. The first row of the
        // bytes is the top of the picture, and is uploaded as the texture's
        // v = 0, so the top of the surface (y = 1) samples v = 0.
        val QUAD = floatArrayOf(
            -1f, -1f, 0f, 1f,
            1f, -1f, 1f, 1f,
            -1f, 1f, 0f, 0f,
            1f, 1f, 1f, 0f,
        )
    }

    private var codec: MediaCodec? = null
    private var codecStarted = false
    private var muxer: MediaMuxer? = null
    private var muxerStarted = false
    private var track = -1
    private var inputSurface: Surface? = null

    private var display: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var context: EGLContext = EGL14.EGL_NO_CONTEXT
    private var surface: EGLSurface = EGL14.EGL_NO_SURFACE
    private var program = 0
    private var texture = 0
    private var textureAllocated = false
    private var quad: FloatBuffer? = null
    private var pixels: ByteBuffer? = null

    private val info = MediaCodec.BufferInfo()
    private var frameIndex = 0L
    private var samplesWritten = 0L
    private var released = false

    fun start() {
        File(path).apply {
            parentFile?.mkdirs()
            if (exists()) delete()
        }

        val encoder = chooseEncoder()
            ?: throw FilmException("unsupported", "No H.264 encoder for ${width}x$height")
        val made = MediaCodec.createByCodecName(encoder.name)
        codec = made
        configure(made, encoder)
        inputSurface = made.createInputSurface()
        made.start()
        codecStarted = true

        muxer = MediaMuxer(path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        setUpGl()
    }

    /** A hardware H.264 encoder that takes a surface at this size, else any. */
    private fun chooseEncoder(): MediaCodecInfo? {
        var fallback: MediaCodecInfo? = null
        for (candidate in MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos) {
            if (!candidate.isEncoder) continue
            if (candidate.supportedTypes.none { it.equals(MIME, ignoreCase = true) }) continue
            val caps = try {
                candidate.getCapabilitiesForType(MIME)
            } catch (_: IllegalArgumentException) {
                continue
            }
            val video = caps.videoCapabilities ?: continue
            if (width % video.widthAlignment != 0 || height % video.heightAlignment != 0) continue
            if (!video.isSizeSupported(width, height)) continue
            if (caps.colorFormats.none {
                    it == MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface
                }
            ) continue
            if (isHardware(candidate)) return candidate
            if (fallback == null) fallback = candidate
        }
        return fallback
    }

    private fun isHardware(candidate: MediaCodecInfo): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) return candidate.isHardwareAccelerated
        val name = candidate.name.lowercase()
        return !name.startsWith("omx.google.") && !name.startsWith("c2.android.")
    }

    private fun baseFormat(): MediaFormat =
        MediaFormat.createVideoFormat(MIME, width, height).apply {
            setInteger(
                MediaFormat.KEY_COLOR_FORMAT,
                MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface,
            )
            setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            // A key frame every second: easy for other apps to cut and
            // re-encode.
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
            setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709)
            setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
            setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
        }

    /**
     * High profile where the encoder says it has it; otherwise, or if the
     * encoder refuses it after all, whatever profile it picks itself.
     */
    private fun configure(made: MediaCodec, encoder: MediaCodecInfo) {
        val high = encoder.getCapabilitiesForType(MIME).profileLevels
            .filter { it.profile == MediaCodecInfo.CodecProfileLevel.AVCProfileHigh }
            .maxByOrNull { it.level }
        if (high != null) {
            val format = baseFormat().apply {
                setInteger(MediaFormat.KEY_PROFILE, high.profile)
                setInteger(MediaFormat.KEY_LEVEL, high.level)
            }
            try {
                made.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                return
            } catch (_: Exception) {
                made.reset()
            }
        }
        made.configure(baseFormat(), null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
    }

    // ── OpenGL ──────────────────────────────────────────────────────────────

    private fun setUpGl() {
        display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        if (display == EGL14.EGL_NO_DISPLAY) throw FilmException("encoder", "No EGL display")
        val version = IntArray(2)
        if (!EGL14.eglInitialize(display, version, 0, version, 1)) {
            throw FilmException("encoder", "EGL would not start")
        }

        val wanted = intArrayOf(
            EGL14.EGL_RED_SIZE, 8,
            EGL14.EGL_GREEN_SIZE, 8,
            EGL14.EGL_BLUE_SIZE, 8,
            EGL14.EGL_ALPHA_SIZE, 8,
            EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
            EGL_RECORDABLE_ANDROID, 1,
            EGL14.EGL_NONE,
        )
        val configs = arrayOfNulls<EGLConfig>(1)
        val count = IntArray(1)
        if (!EGL14.eglChooseConfig(display, wanted, 0, configs, 0, 1, count, 0) ||
            count[0] < 1 || configs[0] == null
        ) {
            throw FilmException("encoder", "No recordable EGL config")
        }

        context = EGL14.eglCreateContext(
            display, configs[0], EGL14.EGL_NO_CONTEXT,
            intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE), 0,
        )
        if (context == EGL14.EGL_NO_CONTEXT) throw FilmException("encoder", "No EGL context")

        surface = EGL14.eglCreateWindowSurface(
            display, configs[0], inputSurface, intArrayOf(EGL14.EGL_NONE), 0,
        )
        if (surface == EGL14.EGL_NO_SURFACE) throw FilmException("encoder", "No EGL surface")
        if (!EGL14.eglMakeCurrent(display, surface, surface, context)) {
            throw FilmException("encoder", "EGL context would not bind")
        }

        program = link(compile(GLES20.GL_VERTEX_SHADER, VERTEX_SHADER),
            compile(GLES20.GL_FRAGMENT_SHADER, FRAGMENT_SHADER))

        val names = IntArray(1)
        GLES20.glGenTextures(1, names, 0)
        texture = names[0]
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texture)
        // The frame is not a power of two in size: no mipmaps, clamped edges.
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_NEAREST)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_NEAREST)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 1)

        quad = ByteBuffer.allocateDirect(QUAD.size * 4)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()
            .apply {
                put(QUAD)
                position(0)
            }
        pixels = ByteBuffer.allocateDirect(width * height * 4).order(ByteOrder.nativeOrder())
    }

    private fun compile(type: Int, source: String): Int {
        val shader = GLES20.glCreateShader(type)
        GLES20.glShaderSource(shader, source)
        GLES20.glCompileShader(shader)
        val ok = IntArray(1)
        GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, ok, 0)
        if (ok[0] == 0) {
            val log = GLES20.glGetShaderInfoLog(shader)
            GLES20.glDeleteShader(shader)
            throw FilmException("encoder", "Shader would not compile: $log")
        }
        return shader
    }

    private fun link(vertex: Int, fragment: Int): Int {
        val made = GLES20.glCreateProgram()
        GLES20.glAttachShader(made, vertex)
        GLES20.glAttachShader(made, fragment)
        GLES20.glLinkProgram(made)
        val ok = IntArray(1)
        GLES20.glGetProgramiv(made, GLES20.GL_LINK_STATUS, ok, 0)
        GLES20.glDeleteShader(vertex)
        GLES20.glDeleteShader(fragment)
        if (ok[0] == 0) {
            val log = GLES20.glGetProgramInfoLog(made)
            GLES20.glDeleteProgram(made)
            throw FilmException("encoder", "Shader program would not link: $log")
        }
        return made
    }

    // ── Frames ──────────────────────────────────────────────────────────────

    fun append(rgba: ByteArray) {
        if (rgba.size != width * height * 4) {
            throw FilmException(
                "bad_args", "A frame is ${width * height * 4} bytes; got ${rgba.size}",
            )
        }
        val buffer = pixels ?: throw FilmException("not_started", "appendFrame before start")
        val vertices = quad ?: throw FilmException("not_started", "appendFrame before start")

        // Take what the encoder has ready first, so its queue has room for
        // the frame about to be drawn.
        drain(endOfStream = false)

        buffer.clear()
        buffer.put(rgba)
        buffer.position(0)

        GLES20.glViewport(0, 0, width, height)
        GLES20.glUseProgram(program)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texture)
        if (textureAllocated) {
            GLES20.glTexSubImage2D(
                GLES20.GL_TEXTURE_2D, 0, 0, 0, width, height,
                GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, buffer,
            )
        } else {
            GLES20.glTexImage2D(
                GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, width, height, 0,
                GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, buffer,
            )
            textureAllocated = true
        }
        GLES20.glUniform1i(GLES20.glGetUniformLocation(program, "uTexture"), 0)

        val position = GLES20.glGetAttribLocation(program, "aPosition")
        val texCoord = GLES20.glGetAttribLocation(program, "aTexCoord")
        vertices.position(0)
        GLES20.glEnableVertexAttribArray(position)
        GLES20.glVertexAttribPointer(position, 2, GLES20.GL_FLOAT, false, 16, vertices)
        vertices.position(2)
        GLES20.glEnableVertexAttribArray(texCoord)
        GLES20.glVertexAttribPointer(texCoord, 2, GLES20.GL_FLOAT, false, 16, vertices)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GLES20.glDisableVertexAttribArray(position)
        GLES20.glDisableVertexAttribArray(texCoord)

        val glError = GLES20.glGetError()
        if (glError != GLES20.GL_NO_ERROR) {
            throw FilmException("encoder", "OpenGL error 0x${Integer.toHexString(glError)}")
        }

        // The frame's time in the film, exactly, in nanoseconds: frame n is
        // shown at n / fps seconds however long it took to draw.
        EGLExt.eglPresentationTimeANDROID(display, surface, frameIndex * 1_000_000_000L / fps)
        if (!EGL14.eglSwapBuffers(display, surface)) {
            throw FilmException(
                "encoder", "The encoder refused the frame (EGL 0x${Integer.toHexString(EGL14.eglGetError())})",
            )
        }
        frameIndex++
        drain(endOfStream = false)
    }

    /**
     * Moves encoded video from the codec to the file. With [endOfStream] it
     * keeps going until the codec says it has given everything.
     */
    private fun drain(endOfStream: Boolean) {
        val encoder = codec ?: return
        val file = muxer ?: return
        var silentSince = System.currentTimeMillis()
        while (true) {
            val index = encoder.dequeueOutputBuffer(info, if (endOfStream) 10_000L else 0L)
            when {
                index == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                    if (!endOfStream) return
                    if (System.currentTimeMillis() - silentSince > STALL_MS) {
                        throw FilmException("encoder", "The encoder stopped before the end")
                    }
                }

                index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    // The muxer can only start once the codec has said what
                    // it is producing; this comes before the first sample.
                    if (muxerStarted) throw FilmException("encoder", "The format changed twice")
                    track = file.addTrack(encoder.outputFormat)
                    file.start()
                    muxerStarted = true
                }

                index >= 0 -> {
                    silentSince = System.currentTimeMillis()
                    val data = encoder.getOutputBuffer(index)
                        ?: throw FilmException("encoder", "The encoder gave an empty buffer")
                    // Codec setup bytes are already in the format the muxer
                    // was given; they are not a sample.
                    if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) info.size = 0
                    if (info.size > 0) {
                        if (!muxerStarted) {
                            throw FilmException("encoder", "Video arrived before its format")
                        }
                        data.position(info.offset)
                        data.limit(info.offset + info.size)
                        file.writeSampleData(track, data, info)
                        samplesWritten++
                    }
                    val last = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                    encoder.releaseOutputBuffer(index, false)
                    if (last) return
                }
                // Anything else (the old "buffers changed" notice) is ignored.
            }
        }
    }

    fun finish(): String {
        if (frameIndex == 0L) throw FilmException("encoder", "No frames were given")
        val encoder = codec ?: throw FilmException("not_started", "finish before start")
        drain(endOfStream = false)
        encoder.signalEndOfInputStream()
        drain(endOfStream = true)
        if (!muxerStarted || samplesWritten == 0L) {
            throw FilmException("encoder", "The encoder produced no video")
        }
        release(deleteFile = false)
        return path
    }

    /** Frees everything, in an order that is safe whatever state it is in. */
    fun release(deleteFile: Boolean) {
        if (released) {
            if (deleteFile) File(path).delete()
            return
        }
        released = true
        fun attempt(step: () -> Unit) {
            try {
                step()
            } catch (_: Throwable) {
                // Keep going: everything else still has to be freed.
            }
        }

        attempt {
            if (display != EGL14.EGL_NO_DISPLAY) {
                if (program != 0) GLES20.glDeleteProgram(program)
                if (texture != 0) GLES20.glDeleteTextures(1, intArrayOf(texture), 0)
                EGL14.eglMakeCurrent(
                    display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT,
                )
                if (surface != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, surface)
                if (context != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(display, context)
                EGL14.eglReleaseThread()
                EGL14.eglTerminate(display)
            }
        }
        display = EGL14.EGL_NO_DISPLAY
        context = EGL14.EGL_NO_CONTEXT
        surface = EGL14.EGL_NO_SURFACE
        program = 0
        texture = 0
        pixels = null
        quad = null

        attempt { if (codecStarted) codec?.stop() }
        attempt { codec?.release() }
        codec = null
        codecStarted = false
        attempt { inputSurface?.release() }
        inputSurface = null

        // Stopping the muxer is what writes the file's index. If that fails
        // the file cannot be played, so it goes.
        var closeFailure: Throwable? = null
        try {
            if (muxerStarted) muxer?.stop()
        } catch (e: Throwable) {
            closeFailure = e
        }
        attempt { muxer?.release() }
        muxer = null
        muxerStarted = false

        if (deleteFile || closeFailure != null) File(path).delete()
        if (!deleteFile && closeFailure != null) {
            throw FilmException("encoder", "Could not close the film: ${closeFailure.message}")
        }
    }
}
