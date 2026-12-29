using System;
using System.Buffers.Binary;

namespace InFalsusPad.Models
{
    public readonly struct ProtocolFrame
    {
        public const byte MagicByte = 0xAA;
        public const int FrameSize = 8;

        public const byte FlagSliderActive = 0x01;
        public const byte FlagHeartbeat = 0x02;
        public const byte FlagHeartbeatPong = 0x04;

        public byte KeyMask { get; }
        public byte RetriggerMask { get; }
        public byte Flags { get; }
        public float DeltaX { get; }

        public bool IsSliderActive => (Flags & FlagSliderActive) != 0;
        public bool IsHeartbeat => (Flags & FlagHeartbeat) != 0;
        public bool IsHeartbeatPong => (Flags & FlagHeartbeatPong) != 0;

        public ProtocolFrame(byte keyMask, byte retriggerMask, byte flags, float deltaX)
        {
            KeyMask = keyMask;
            RetriggerMask = retriggerMask;
            Flags = flags;
            DeltaX = deltaX;
        }

        public static bool TryParse(ReadOnlySpan<byte> span, out ProtocolFrame frame)
        {
            if (span.Length < FrameSize || span[0] != MagicByte)
            {
                frame = default;
                return false;
            }

            byte keyMask = span[1];
            byte retriggerMask = span[2];
            byte flags = span[3];
            float deltaX = BinaryPrimitives.ReadSingleLittleEndian(span.Slice(4, 4));

            if (float.IsNaN(deltaX) || float.IsInfinity(deltaX))
            {
                deltaX = 0f;
            }

            frame = new ProtocolFrame(keyMask, retriggerMask, flags, deltaX);
            return true;
        }

        public static void WriteHeartbeat(Span<byte> destination)
        {
            destination[0] = MagicByte;
            destination[1] = 0x00;
            destination[2] = 0x00;
            destination[3] = FlagHeartbeat;
            destination[4] = 0x00;
            destination[5] = 0x00;
            destination[6] = 0x00;
            destination[7] = 0x00;
        }
    }
}
