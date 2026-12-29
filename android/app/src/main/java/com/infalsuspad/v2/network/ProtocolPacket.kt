package com.infalsuspad.v2.network

import java.nio.ByteBuffer
import java.nio.ByteOrder

object ProtocolPacket {
    const val MAGIC_BYTE: Byte = 0xAA.toByte()
    const val FRAME_SIZE: Int = 8

    const val FLAG_SLIDER_ACTIVE: Int = 0x01
    const val FLAG_HEARTBEAT_PING: Int = 0x02
    const val FLAG_HEARTBEAT_PONG: Int = 0x04

    fun encode(
        keyMask: Int,
        retriggerMask: Int,
        flags: Int,
        deltaX: Float
    ): ByteArray {
        val safeDelta = if (deltaX.isFinite()) deltaX else 0f
        val buf = ByteBuffer.allocate(FRAME_SIZE).order(ByteOrder.LITTLE_ENDIAN)
        buf.put(MAGIC_BYTE)
        buf.put((keyMask and 0xFF).toByte())
        buf.put((retriggerMask and 0x3F).toByte())
        buf.put((flags and 0xFF).toByte())
        buf.putFloat(safeDelta)
        return buf.array()
    }
}
