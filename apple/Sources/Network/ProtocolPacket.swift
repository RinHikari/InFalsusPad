import Foundation

enum ProtocolPacket {
    static let magicByte: UInt8 = 0xAA
    static let frameSize: Int = 8

    static let flagSliderActive: UInt8 = 0x01
    static let flagHeartbeatPing: UInt8 = 0x02
    static let flagHeartbeatPong: UInt8 = 0x04

    static func encode(
        keyMask: UInt8,
        retriggerMask: UInt8,
        flags: UInt8,
        deltaX: Float
    ) -> Data {
        var data = Data(count: frameSize)
        data[0] = magicByte
        data[1] = keyMask
        data[2] = retriggerMask & 0x3F
        data[3] = flags

        let safeDelta: Float = deltaX.isFinite ? deltaX : 0.0
        var leBits = safeDelta.bitPattern.littleEndian
        withUnsafeBytes(of: &leBits) { raw in
            data.replaceSubrange(4..<8, with: raw)
        }
        return data
    }
}
