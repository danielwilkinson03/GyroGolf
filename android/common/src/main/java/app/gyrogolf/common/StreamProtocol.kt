package app.gyrogolf.common

import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException

/**
 * Phone -> TV picture stream ("GGS1"). The phone renders the game, hardware-encodes it as H.264 and
 * sends it over one TCP connection; the TV only decodes and shows it.
 *
 * Connection: the phone connects to the TV on [PORT]. Both sides send MAGIC + a JSON hello
 * (u32 length + UTF-8). Then packets in both directions:
 *   u8 type | u32 payload length | i64 time (µs, sender's clock) | payload
 */
object StreamProtocol {
    const val PORT = 8766
    const val MAGIC = 0x47475331 // "GGS1"
    const val MAX_PACKET = 8 * 1024 * 1024

    // phone -> TV
    const val CONFIG: Int = 1    // codec config (SPS/PPS), payload = Annex-B bytes
    const val KEYFRAME: Int = 2  // sync frame; time = presentation time
    const val FRAME: Int = 3     // other frame
    const val PING: Int = 4      // time = phone clock; TV answers PONG with the same time
    const val CLOCK: Int = 9     // payload = JSON {offsetUs}: TV clock minus phone clock
    const val BYE: Int = 7
    const val COURSE_LIST_REQ: Int = 10 // what courses has the TV saved?
    const val COURSE_REQ: Int = 12      // payload = course id

    // TV -> phone
    const val PONG: Int = 5      // time = phone clock from PING, payload = JSON {tvUs}
    const val STATS: Int = 6     // payload = JSON (decoded fps, decode ms, latency, drops)
    const val NEED_KEY: Int = 8  // decoder lost sync: please send a key frame
    const val COURSE_LIST: Int = 11 // payload = JSON array of course metadata saved on the TV
    const val COURSE: Int = 13      // payload = JSON {id, meta, json}: one saved course

    class Packet(val type: Int, val timeUs: Long, val data: ByteArray)

    fun writeHello(out: DataOutputStream, json: String) {
        val b = json.toByteArray()
        out.writeInt(MAGIC); out.writeInt(b.size); out.write(b); out.flush()
    }

    fun readHello(inp: DataInputStream): String {
        if (inp.readInt() != MAGIC) throw IOException("not a GyroGolf stream")
        val n = inp.readInt()
        if (n !in 0..65_536) throw IOException("bad hello")
        return ByteArray(n).also { inp.readFully(it) }.decodeToString()
    }

    fun write(out: DataOutputStream, type: Int, timeUs: Long, data: ByteArray, off: Int = 0, len: Int = data.size) {
        out.writeByte(type); out.writeInt(len); out.writeLong(timeUs); out.write(data, off, len)
    }

    fun read(inp: DataInputStream): Packet {
        val type = inp.readUnsignedByte()
        val n = inp.readInt()
        if (n !in 0..MAX_PACKET) throw IOException("bad packet length $n")
        val t = inp.readLong()
        return Packet(type, t, ByteArray(n).also { inp.readFully(it) })
    }

    fun nowUs() = System.nanoTime() / 1000
}
