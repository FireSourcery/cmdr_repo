import 'dart:typed_data';

import 'package:cmdr/connection/mot_connection/mot_packet.dart';
import 'package:flutter_test/flutter_test.dart';

// Round-trip vectors for every payload row of [MotPacketRequestId]. Every expected byte is derived
// from the Mot protocol's C side, not from this codec's output: struct layouts in MotPacket.h
// (MOT_PACKET_PACKED is `packed, aligned(4)`, so a fixed response's sizeof rounds up to a multiple
// of 4), response lengths from the handlers in MotorController_MotProtocol.c/.h, framing and the
// 16-bit sum from MotPacket_BuildHeader. Multi-byte fields little-endian as the ARM target stores
// them. The FIXED_VAR_WRITE request and the VERSION response are pinned in packet_parser_test.dart.

const MotPacketCodec _codec = MotPacketCodec();

/// Every byte 0xFF first, so a byte the builder leaves unwritten shows in the frame.
PacketBuffer _dirtyBuffer() => PacketBuffer(_codec)..copy(Uint8List.fromList(List.filled(_codec.lengthMax, 0xFF)));

/// [id]'s request as the host sends it, built over a dirty buffer.
Uint8List _request<T>(PacketRequestId<T, Object?> id, T values) => Uint8List.fromList((_dirtyBuffer()..buildRequest(id, values)).bytes);

/// [payload] framed by `MotPacket_BuildHeader` under [id] — a response as the device sends it.
Uint8List _framed(PacketId id, List<int> payload) {
  final PacketBuffer frame = _dirtyBuffer();
  Uint8List.sublistView(frame.storage).setAll(_codec.dataFormat.headerLength, payload);
  return Uint8List.fromList((frame..buildHeader(id, PayloadMeta(payload.length))).bytes);
}

/// Parse [frame] the way the socket receives it: copied into a [PacketBuffer], so a fixed-size
/// payload struct is cast over the whole payload span and bounded by the header's Length.
R _parseResponse<R>(PacketRequestId<Object?, R> id, List<int> frame) => (PacketBuffer(_codec)..copy(Uint8List.fromList(frame))).parseResponse(id);

T _parseRequest<T>(PacketPayloadId<T> id, List<int> frame) => (PacketBuffer(_codec)..copy(Uint8List.fromList(frame))).parsePayload(id);

void main() {
  group('request frames build to the MotPacket.h layout', () {
    test('STOP_ALL and VERSION requests are a bare 8-byte header', () {
      // MotPacket_StopReq_T / MotPacket_VersionReq_T are empty: Length 8, checksum 0xA5 + Id + 0x08.
      expect(_request(MotPacketRequestId.MOT_PACKET_STOP_ALL, null), [0xA5, 0x00, 0x08, 0x00, 0xAD, 0x00, 0x00, 0x00]);
      expect(_request(MotPacketRequestId.MOT_PACKET_VERSION, null), [0xA5, 0x01, 0x08, 0x00, 0xAE, 0x00, 0x00, 0x00]);
    });

    test('a CALL request round-trips: uint32 Id then uint32 Arg', () {
      // MotPacket_CallReq_T {uint32_t Id, Arg}: Length 8 + 8,
      // checksum 0xA5 + 0xC0 + 0x10 + (0x78+0x56+0x34+0x12) + (0xF0+0xDE+0xBC+0x9A) = 0x05AD.
      const CallRequestValues values = (id: 0x12345678, arg: 0x9ABCDEF0);
      const List<int> frame = [0xA5, 0xC0, 0x10, 0x00, 0xAD, 0x05, 0x00, 0x00, /**/ 0x78, 0x56, 0x34, 0x12, 0xF0, 0xDE, 0xBC, 0x9A];
      expect(_request(MotPacketRequestId.MOT_PACKET_CALL, values), frame);
      expect(_parseRequest(MotPacketRequestId.MOT_PACKET_CALL, frame), values);
    });

    test('a CALL request with a null arg sends Arg 0', () {
      expect(_parseRequest(MotPacketRequestId.MOT_PACKET_CALL, _request(MotPacketRequestId.MOT_PACKET_CALL, (id: 7, arg: null))), (id: 7, arg: 0));
    });

    test('a FIXED_VAR_READ request round-trips: uint16 MotVarId then uint16 Flags', () {
      // MotPacket_VarReadFixedReq_T {uint16_t MotVarId, Flags}: Length 8 + 4,
      // checksum 0xA5 + 0xB1 + 0x0C + (0x34+0x12) + (0xCD+0xAB) = 0x0320.
      const FixedVarReadRequestValues values = (id: 0x1234, flags: 0xABCD);
      const List<int> frame = [0xA5, 0xB1, 0x0C, 0x00, 0x20, 0x03, 0x00, 0x00, /**/ 0x34, 0x12, 0xCD, 0xAB];
      expect(_request(MotPacketRequestId.MOT_PACKET_FIXED_VAR_READ, values), frame);
      expect(_parseRequest(MotPacketRequestId.MOT_PACKET_FIXED_VAR_READ, frame), values);
    });

    test('a VAR16_READ request is packed uint16 ids, as many as given', () {
      // MotPacket_Var16ReadReq_T {uint16_t MotVarIds[16]}: 3 ids, Length 8 + 6,
      // checksum 0xA5 + 0xB3 + 0x0E + (0x34+0x12) + (0xCD+0xAB) + 0x42 = 0x0366.
      expect(_request(MotPacketRequestId.MOT_PACKET_VAR16_READ, const [0x1234, 0xABCD, 0x0042]), [
        0xA5, 0xB3, 0x0E, 0x00, 0x66, 0x03, 0x00, 0x00, /**/ 0x34, 0x12, 0xCD, 0xAB, 0x42, 0x00, //
      ]);
    });

    test('a VAR16_WRITE request is (MotVarId, Value16) uint16 pairs', () {
      // MotPacket_Var16WriteReq_T {{uint16_t MotVarId; uint16_t Value16;} Pairs[8]}: 2 pairs, Length 8 + 8,
      // checksum 0xA5 + 0xB4 + 0x10 + (0x34+0x12+0x78+0x56) + (0xBC+0x9A+0xF0+0xDE) = 0x05A1.
      expect(_request(MotPacketRequestId.MOT_PACKET_VAR16_WRITE, const [(0x1234, 0x5678), (0x9ABC, 0xDEF0)]), [
        0xA5, 0xB4, 0x10, 0x00, 0xA1, 0x05, 0x00, 0x00, /**/ 0x34, 0x12, 0x78, 0x56, 0xBC, 0x9A, 0xF0, 0xDE, //
      ]);
    });

    test('a VAR32_READ request entry is MotPacket_VarReadFixedReq_T: (MotVarId, Flags)', () {
      // MotPacket_Var32ReadReq_T {MotPacket_VarReadFixedReq_T Read[8]}: 2 entries, Length 8 + 8,
      // checksum 0xA5 + 0xB5 + 0x10 + (0x34+0x12+0x01) + (0xCD+0xAB+0x80) = 0x03A9.
      expect(_request(MotPacketRequestId.MOT_PACKET_VAR32_READ, const [(0x1234, 0x0001), (0xABCD, 0x8000)]), [
        0xA5, 0xB5, 0x10, 0x00, 0xA9, 0x03, 0x00, 0x00, /**/ 0x34, 0x12, 0x01, 0x00, 0xCD, 0xAB, 0x00, 0x80, //
      ]);
    });

    test('a VAR32_WRITE request entry is MotPacket_VarWriteFixedReq_T: the FIXED_VAR_WRITE body', () {
      // MotPacket_Var32WriteReq_T {MotPacket_VarWriteFixedReq_T Write[4]}: 1 entry, Length 8 + 8 —
      // byte for byte packet_parser_test's FIXED_VAR_WRITE frame under id 0xB6: checksum 0x049E + 4 = 0x04A2.
      expect(_request(MotPacketRequestId.MOT_PACKET_VAR32_WRITE, const [(0x1234, 0x0001, 0x89ABCDEF)]), [
        0xA5, 0xB6, 0x10, 0x00, 0xA2, 0x04, 0x00, 0x00, /**/ 0x34, 0x12, 0x01, 0x00, 0xEF, 0xCD, 0xAB, 0x89, //
      ]);
    });

    test('a MEM_READ request leaves the Resv byte as the buffer had it', () {
      // MotPacket_MemReadReq_T {uint32_t Address; uint8_t Size, Resv; uint16_t Config}: Length 8 + 8.
      // The builder writes Address, Size and Config; Resv (byte 13) keeps the dirty buffer's 0xFF, and the
      // checksum sums it, so the frame stays self-consistent — ReadMem_Blocking never reads Resv.
      // checksum 0xA5 + 0xD1 + 0x10 + (0x34+0x12+0x20) + 0x20 + 0xFF + (0x02+0x01) = 0x030E.
      expect(_request(MotPacketRequestId.MOT_PACKET_MEM_READ, (address: 0x20001234, size: 32, config: 0x0102)), [
        0xA5, 0xD1, 0x10, 0x00, 0x0E, 0x03, 0x00, 0x00, /**/ 0x34, 0x12, 0x00, 0x20, 0x20, 0xFF, 0x02, 0x01, //
      ]);
    });

    test('a MEM_WRITE request is Address, Size, Resv, Config, then Size data bytes', () {
      // MotPacket_MemWriteReq_T: Length 8 + 8 + Size. Resv stays 0xFF, as in MEM_READ.
      // checksum 0xA5 + 0xD2 + 0x12 + 0x10 + 0x02 + 0xFF + 0x03 + (0xAA+0xBB) = 0x0402.
      expect(_request(MotPacketRequestId.MOT_PACKET_MEM_WRITE, (address: 0x00000010, size: 2, config: 3, data: Uint8List.fromList(const [0xAA, 0xBB]))), [
        0xA5, 0xD2, 0x12, 0x00, 0x02, 0x04, 0x00, 0x00, /**/ 0x10, 0x00, 0x00, 0x00, 0x02, 0xFF, 0x03, 0x00, 0xAA, 0xBB, //
      ]);
    });

    test('the three DATA_MODE init requests share MotPacket_DataModeReq_T', () {
      // {uint32_t AddressStart, SizeBytes, Config}: Length 8 + 12,
      // checksum 0xA5 + Id + 0x14 + (0x04+0x08) + 0x10 + 0x01 — only the Id byte differs.
      const DataModeRequestValues values = (address: 0x08040000, size: 0x1000, flags: 1);
      const List<int> body = [0x00, 0x00, 0x04, 0x08, 0x00, 0x10, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00];
      for (final (id, frame) in <(MotPacketRequestId<DataModeRequestValues, int>, List<int>)>[
        (MotPacketRequestId.MOT_PACKET_DATA_MODE_READ, [0xA5, 0xDA, 0x14, 0x00, 0xB0, 0x01, 0x00, 0x00, ...body]),
        (MotPacketRequestId.MOT_PACKET_DATA_MODE_WRITE, [0xA5, 0xDB, 0x14, 0x00, 0xB1, 0x01, 0x00, 0x00, ...body]),
        (MotPacketRequestId.MOT_PACKET_DATA_MODE_ERASE, [0xA5, 0xDC, 0x14, 0x00, 0xB2, 0x01, 0x00, 0x00, ...body]),
      ]) {
        expect(_request(id, values), frame);
      }
    });

    test('DATA_MODE_DATA round-trips raw bytes, framed and parsed back', () {
      // MotPacket_DataMode_T {uint8_t ByteData[32]}: Length 8 + count,
      // checksum 0xA5 + 0xDD + 0x0D + (0x01+0x02+0x03+0x04+0x05) = 0x019E.
      final Uint8List data = Uint8List.fromList(const [1, 2, 3, 4, 5]);
      final Uint8List frame = _request(MotPacketRequestId.MOT_PACKET_DATA_MODE_DATA, data);
      expect(frame, [0xA5, 0xDD, 0x0D, 0x00, 0x9E, 0x01, 0x00, 0x00, /**/ 0x01, 0x02, 0x03, 0x04, 0x05]);
      expect(_parseResponse(MotPacketRequestId.MOT_PACKET_DATA_MODE_DATA, frame), data);
    });
  });

  group('response frames from the device parse field for field', () {
    test('a STOP response is a uint16 Status padded to 4', () {
      // StopAll: Length = 8 + sizeof(MotPacket_StopResp_T) = 8 + 4 (2 rounds up under aligned(4)),
      // checksum 0xA5 + 0x00 + 0x0C + (0x34+0x12) = 0x00F7.
      const List<int> frame = [0xA5, 0x00, 0x0C, 0x00, 0xF7, 0x00, 0x00, 0x00, /**/ 0x34, 0x12, 0x00, 0x00];
      expect(_framed(MotPacketRequestId.MOT_PACKET_STOP_ALL, const [0x34, 0x12, 0x00, 0x00]), frame);
      expect(_parseResponse(MotPacketRequestId.MOT_PACKET_STOP_ALL, frame), 0x1234);
    });

    test('a CALL response echoes the uint32 Id and carries a uint16 Status, padded to 8', () {
      // Call_Blocking: Length = 8 + sizeof(MotPacket_CallResp_T) = 8 + 8 (6 rounds up under aligned(4)),
      // checksum 0xA5 + 0xC0 + 0x10 + (0x01+0xEE+0xFF+0xC0) + (0x03+0x02) = 0x0428.
      const List<int> frame = [0xA5, 0xC0, 0x10, 0x00, 0x28, 0x04, 0x00, 0x00, /**/ 0x01, 0xEE, 0xFF, 0xC0, 0x03, 0x02, 0x00, 0x00];
      expect(_framed(MotPacketRequestId.MOT_PACKET_CALL, const [0x01, 0xEE, 0xFF, 0xC0, 0x03, 0x02, 0x00, 0x00]), frame);
      expect(_parseResponse(MotPacketRequestId.MOT_PACKET_CALL, frame), (id: 0xC0FFEE01, status: 0x0203));
    });

    test('a FIXED_VAR_READ response is one uint32 Value', () {
      // MotorController_ReadVar: Length = 8 + 4, checksum 0xA5 + 0xB1 + 0x0C + (0xEF+0xCD+0xAB+0x89) = 0x0452.
      const List<int> frame = [0xA5, 0xB1, 0x0C, 0x00, 0x52, 0x04, 0x00, 0x00, /**/ 0xEF, 0xCD, 0xAB, 0x89];
      expect(_framed(MotPacketRequestId.MOT_PACKET_FIXED_VAR_READ, const [0xEF, 0xCD, 0xAB, 0x89]), frame);
      expect(_parseResponse(MotPacketRequestId.MOT_PACKET_FIXED_VAR_READ, frame), 0x89ABCDEF);
    });

    test('a FIXED_VAR_WRITE response is a uint8 Status padded to 4', () {
      // MotorController_WriteVar: Length = 8 + sizeof(MotPacket_VarWriteFixedResp_T) = 8 + 4 (1 rounds up),
      // checksum 0xA5 + 0xB2 + 0x0C + 0x07 = 0x016A.
      const List<int> frame = [0xA5, 0xB2, 0x0C, 0x00, 0x6A, 0x01, 0x00, 0x00, /**/ 0x07, 0x00, 0x00, 0x00];
      expect(_framed(MotPacketRequestId.MOT_PACKET_FIXED_VAR_WRITE, const [0x07, 0x00, 0x00, 0x00]), frame);
      expect(_parseResponse(MotPacketRequestId.MOT_PACKET_FIXED_VAR_WRITE, frame), 7);
    });

    test('a VAR16_READ response is count uint16 values, bounded by the Length byte', () {
      // MotorController_ReadVar16s returns count * 2: 3 values, Length 8 + 6,
      // checksum 0xA5 + 0xB3 + 0x0E + (0x34+0x12+0x78+0x56+0xBC+0x9A) = 0x03D0.
      const List<int> frame = [0xA5, 0xB3, 0x0E, 0x00, 0xD0, 0x03, 0x00, 0x00, /**/ 0x34, 0x12, 0x78, 0x56, 0xBC, 0x9A];
      expect(_framed(MotPacketRequestId.MOT_PACKET_VAR16_READ, const [0x34, 0x12, 0x78, 0x56, 0xBC, 0x9A]), frame);
      expect(_parseResponse(MotPacketRequestId.MOT_PACKET_VAR16_READ, frame), [0x1234, 0x5678, 0x9ABC]);
    });

    test('a VAR16_WRITE response is count uint8 statuses — odd Lengths included', () {
      // MotorController_WriteVar16s returns count * 1: 3 statuses, Length 8 + 3,
      // checksum 0xA5 + 0xB4 + 0x0B + (0x00+0x01+0x02) = 0x0167.
      const List<int> frame = [0xA5, 0xB4, 0x0B, 0x00, 0x67, 0x01, 0x00, 0x00, /**/ 0x00, 0x01, 0x02];
      expect(_framed(MotPacketRequestId.MOT_PACKET_VAR16_WRITE, const [0x00, 0x01, 0x02]), frame);
      expect(_parseResponse(MotPacketRequestId.MOT_PACKET_VAR16_WRITE, frame), [0, 1, 2]);
    });

    test('a VAR32_READ response is count uint32 values', () {
      // MotorController_ReadVar32s returns count * 4: 2 values, Length 8 + 8,
      // checksum 0xA5 + 0xB5 + 0x10 + (0x04+0x03+0x02+0x01) + (0xDD+0xCC+0xBB+0xAA) = 0x0482.
      const List<int> frame = [0xA5, 0xB5, 0x10, 0x00, 0x82, 0x04, 0x00, 0x00, /**/ 0x04, 0x03, 0x02, 0x01, 0xDD, 0xCC, 0xBB, 0xAA];
      expect(_framed(MotPacketRequestId.MOT_PACKET_VAR32_READ, const [0x04, 0x03, 0x02, 0x01, 0xDD, 0xCC, 0xBB, 0xAA]), frame);
      expect(_parseResponse(MotPacketRequestId.MOT_PACKET_VAR32_READ, frame), [0x01020304, 0xAABBCCDD]);
    });

    test('a VAR32_WRITE response is count uint8 statuses', () {
      // MotorController_WriteVar32s returns count * 1: 2 statuses, Length 8 + 2,
      // checksum 0xA5 + 0xB6 + 0x0A + (0x00+0x05) = 0x016A.
      const List<int> frame = [0xA5, 0xB6, 0x0A, 0x00, 0x6A, 0x01, 0x00, 0x00, /**/ 0x00, 0x05];
      expect(_framed(MotPacketRequestId.MOT_PACKET_VAR32_WRITE, const [0x00, 0x05]), frame);
      expect(_parseResponse(MotPacketRequestId.MOT_PACKET_VAR32_WRITE, frame), [0, 5]);
    });

    test('a MEM_READ response is the Size bytes read; the wire carries no status', () {
      // ReadMem_Blocking: Length = 8 + size, and its status is unused on the wire — the parse reports 0.
      // checksum 0xA5 + 0xD1 + 0x0C + (0xDE+0xAD+0xBE+0xEF) = 0x04BA.
      const List<int> frame = [0xA5, 0xD1, 0x0C, 0x00, 0xBA, 0x04, 0x00, 0x00, /**/ 0xDE, 0xAD, 0xBE, 0xEF];
      expect(_framed(MotPacketRequestId.MOT_PACKET_MEM_READ, const [0xDE, 0xAD, 0xBE, 0xEF]), frame);
      final (:status, :data) = _parseResponse(MotPacketRequestId.MOT_PACKET_MEM_READ, frame);
      expect(status, 0);
      expect(data, [0xDE, 0xAD, 0xBE, 0xEF]);
    });

    test('a MEM_WRITE response is a uint16 Status padded to 4', () {
      // WriteMem_Blocking: Length = 8 + sizeof(MotPacket_MemWriteResp_T) = 8 + 4,
      // checksum 0xA5 + 0xD2 + 0x0C + 0x01 = 0x0184.
      const List<int> frame = [0xA5, 0xD2, 0x0C, 0x00, 0x84, 0x01, 0x00, 0x00, /**/ 0x01, 0x00, 0x00, 0x00];
      expect(_framed(MotPacketRequestId.MOT_PACKET_MEM_WRITE, const [0x01, 0x00, 0x00, 0x00]), frame);
      expect(_parseResponse(MotPacketRequestId.MOT_PACKET_MEM_WRITE, frame), 1);
    });

    test('a DATA_MODE init response is a bare uint16 Status — PACKET_PACKED, no aligned(4) rounding', () {
      // Protocol_DataMode_Reply: Length = 8 + sizeof(Protocol_DataMode_Resp_T) = 8 + 2,
      // checksum 0xA5 + 0xDB + 0x0A + 0x03 = 0x018D.
      const List<int> frame = [0xA5, 0xDB, 0x0A, 0x00, 0x8D, 0x01, 0x00, 0x00, /**/ 0x03, 0x00];
      expect(_framed(MotPacketRequestId.MOT_PACKET_DATA_MODE_WRITE, const [0x03, 0x00]), frame);
      expect(_parseResponse(MotPacketRequestId.MOT_PACKET_DATA_MODE_WRITE, frame), 3);
    });
  });
}
