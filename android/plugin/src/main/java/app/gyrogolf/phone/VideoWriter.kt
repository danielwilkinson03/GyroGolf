package app.gyrogolf.phone

import android.media.MediaCodec
import android.media.MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible
import android.media.MediaCodecInfo.CodecProfileLevel.AACObjectLC
import android.media.MediaFormat
import android.media.MediaMuxer
import android.util.Log
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference

/**
 * Makes one MP4 from pictures handed over one by one and a finished sound track, on its own thread.
 * `sound` is stereo, 32-bit float, little-endian. `publish` puts the finished file in the gallery; it
 * shows it only if the function it is given says yes, so a cancelled video never turns up there.
 * `done` gets "" or what went wrong, unless cancelled.
 */
class VideoWriter(
    private val file: File,
    private val width: Int,
    private val height: Int,
    private val fps: Int,
    private val sound: ByteArray,
    private val soundRate: Int,
    private val publish: (File, () -> Boolean) -> Unit,
    private val done: (String) -> Unit,
) {
    private class Sample(val bytes: ByteArray, val info: MediaCodec.BufferInfo)

    private val frames = LinkedBlockingQueue<ByteArray>()
    private val waiting = AtomicInteger()
    private enum class State { WORKING, SAVED, CANCELLED }

    private val state = AtomicReference(State.WORKING)
    private val thread = Thread({ run() }, "video")

    val backlog get() = waiting.get()

    fun start() = thread.start()

    fun add(rgba: ByteArray) {
        waiting.incrementAndGet()
        frames.put(rgba)
    }

    fun finish() = frames.put(END)

    /** The thread winds down by itself: the game must not wait for it, as a swing may be the reason. */
    fun cancel() {
        if (state.compareAndSet(State.WORKING, State.CANCELLED)) thread.interrupt()
    }

    private fun run() {
        val error = try {
            val folder = checkNotNull(file.parentFile)
            // Left behind by a video that was cancelled or cut off.
            folder.listFiles { f -> f.extension == "part" }?.forEach { it.delete() }
            // Written beside it, then renamed, so a half-made file is never shared. A cancelled video may
            // still be winding down when the next one starts, so each has a file of its own.
            val part = File.createTempFile("video", ".part", folder)
            try {
                write(part)
                publish(part) { state.compareAndSet(State.WORKING, State.SAVED) }
                check(state.get() == State.CANCELLED || part.renameTo(file)) { "could not rename" }
            } finally {
                part.delete()
            }
            ""
        } catch (e: Exception) {
            if (state.get() != State.CANCELLED) Log.e("GyroGolf", "video failed", e)
            e.toString()
        }
        if (state.get() != State.CANCELLED) done(error)
    }

    private fun write(part: File) {
        val muxer = MediaMuxer(part.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        try {
            val (audioFormat, audio) = encodeSound()
            encodePictures(muxer, audioFormat, audio)
        } finally {
            muxer.release()
        }
    }

    /** The whole track at once: 15 seconds are only 300 kB. */
    private fun encodeSound(): Pair<MediaFormat, List<Sample>> {
        val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, soundRate, 2)
        format.setInteger(MediaFormat.KEY_AAC_PROFILE, AACObjectLC)
        format.setInteger(MediaFormat.KEY_BIT_RATE, 160_000)
        val samples = ByteBuffer.wrap(sound).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer()
        val out = mutableListOf<Sample>()
        var made = format
        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        try {
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            codec.start()
            var fed = false
            var played = 0L
            while (true) {
                if (state.get() == State.CANCELLED) throw InterruptedException()
                if (!fed) {
                    val i = codec.dequeueInputBuffer(WAIT_US)
                    if (i >= 0) {
                        val buffer = codec.getInputBuffer(i)!!.order(ByteOrder.LITTLE_ENDIAN)
                        val pairs = minOf(buffer.remaining() / 4, samples.remaining() / 2)
                        repeat(pairs * 2) { buffer.putShort(Pixels.toShort(samples.get())) }
                        fed = samples.remaining() < 2
                        codec.queueInputBuffer(i, 0, pairs * 4, played * 1_000_000 / soundRate, if (fed) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
                        played += pairs
                    }
                }
                val ended = drain(codec, if (fed) WAIT_US else 0, { made = it }) { buffer, info -> out += Sample(ByteArray(info.size).also { buffer.get(it) }, info) }
                if (ended) return made to out
            }
        } finally {
            codec.release()
        }
    }

    private fun encodePictures(muxer: MediaMuxer, audioFormat: MediaFormat, audio: List<Sample>) {
        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height)
        format.setInteger(MediaFormat.KEY_COLOR_FORMAT, COLOR_FormatYUV420Flexible)
        // Grass is fine detail everywhere, so it needs more than a talking head would.
        format.setInteger(MediaFormat.KEY_BIT_RATE, width * height * fps / 5)
        format.setInteger(MediaFormat.KEY_FRAME_RATE, fps)
        format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        format.setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709)
        format.setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
        format.setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
        val y = ByteArray(width * height)
        val u = ByteArray(width * height / 4)
        val v = ByteArray(width * height / 4)
        var videoTrack = -1
        var audioTrack = -1
        var nextSound = 0
        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        try {
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            codec.start()
            var fed = false
            var count = 0L
            val begin = { made: MediaFormat ->
                videoTrack = muxer.addTrack(made)
                audioTrack = muxer.addTrack(audioFormat)
                muxer.start()
            }
            val save = { buffer: ByteBuffer, info: MediaCodec.BufferInfo ->
                // Sound goes in beside the pictures it belongs to, so the file plays while it loads.
                while (nextSound < audio.size && audio[nextSound].info.presentationTimeUs <= info.presentationTimeUs) {
                    muxer.writeSampleData(audioTrack, ByteBuffer.wrap(audio[nextSound].bytes), audio[nextSound].info)
                    nextSound++
                }
                muxer.writeSampleData(videoTrack, buffer, info)
            }
            while (true) {
                if (!fed) {
                    val rgba = frames.take()
                    fed = rgba === END
                    if (!fed) {
                        check(rgba.size == width * height * 4) { "a frame of ${rgba.size} bytes" }
                        Pixels.toYuv(rgba, width, height, y, u, v)
                    }
                    var i = codec.dequeueInputBuffer(WAIT_US)
                    while (i < 0) {
                        if (Thread.interrupted()) throw InterruptedException()
                        drain(codec, WAIT_US, begin, save)
                        i = codec.dequeueInputBuffer(WAIT_US)
                    }
                    val time = count++ * 1_000_000 / fps
                    if (fed) {
                        codec.queueInputBuffer(i, 0, 0, time, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                    } else {
                        val size = codec.getInputBuffer(i)!!.capacity()
                        fill(codec.getInputImage(i)!!.planes, y, u, v)
                        codec.queueInputBuffer(i, 0, size, time, 0)
                        waiting.decrementAndGet()
                    }
                }
                if (Thread.interrupted()) throw InterruptedException()
                if (drain(codec, if (fed) WAIT_US else 0, begin, save)) break
            }
            check(videoTrack >= 0) { "no pictures" }
            for (s in audio.drop(nextSound)) muxer.writeSampleData(audioTrack, ByteBuffer.wrap(s.bytes), s.info)
            muxer.stop()
        } finally {
            codec.release()
        }
    }

    /** Every phone lays its planes out differently, with gaps between rows or u and v taking turns. */
    private fun fill(planes: Array<android.media.Image.Plane>, y: ByteArray, u: ByteArray, v: ByteArray) {
        val light = planes[0]
        for (row in 0 until height) {
            light.buffer.position(row * light.rowStride)
            light.buffer.put(y, row * width, width)
        }
        for ((plane, values) in listOf(planes[1] to u, planes[2] to v)) {
            var at = 0
            for (row in 0 until height / 2) {
                var to = row * plane.rowStride
                repeat(width / 2) {
                    plane.buffer.put(to, values[at++])
                    to += plane.pixelStride
                }
            }
        }
    }

    /** Takes everything the encoder has ready. True once it has delivered its last. */
    private fun drain(codec: MediaCodec, waitUs: Long, format: (MediaFormat) -> Unit, sample: (ByteBuffer, MediaCodec.BufferInfo) -> Unit): Boolean {
        while (true) {
            val info = MediaCodec.BufferInfo()
            val i = codec.dequeueOutputBuffer(info, waitUs)
            if (i == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                format(codec.outputFormat)
            } else if (i >= 0) {
                // The set-up data is in the format already.
                if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                    val buffer = codec.getOutputBuffer(i)!!
                    buffer.position(info.offset).limit(info.offset + info.size)
                    sample(buffer, info)
                }
                codec.releaseOutputBuffer(i, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return true
            } else {
                return false
            }
        }
    }

    private companion object {
        const val WAIT_US = 10_000L
        val END = ByteArray(0)
    }
}
