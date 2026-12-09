import Foundation
import Compression
import TriAddCore

/// Encode / decode a `MatchState` for transport inside an MSMessage URL — the
/// only payload channel for moving match state between iMessage participants.
/// LZFSE-compressed + base64, with a `z.` marker; falls back to raw-JSON base64
/// so older bubbles still decode. Match rounds are recomputed from the seed, so
/// the payload stays tiny and well under the ~16 KB practical URL cap.
enum MatchPayloadCodec {
    private static let compressedPrefix = "z."

    static func encode(_ state: MatchState) -> String {
        guard let json = try? JSONEncoder().encode(state) else { return "" }
        if let compressed = compress(json), compressed.count < json.count {
            return compressedPrefix + compressed.base64EncodedString()
        }
        return json.base64EncodedString()
    }

    /// A real payload is a few KB; the bubble URL is attacker-controlled, so refuse
    /// anything absurd before base64-decoding / decompressing it.
    static let maxPayloadLength = 64 * 1024

    static func decode(_ string: String) -> MatchState? {
        guard string.utf8.count <= maxPayloadLength else { return nil }
        if string.hasPrefix(compressedPrefix) {
            let base64 = String(string.dropFirst(compressedPrefix.count))
            guard let compressed = Data(base64Encoded: base64),
                  let json = decompress(compressed),
                  let state = try? JSONDecoder().decode(MatchState.self, from: json)
            else { return nil }
            return state
        }
        guard let data = Data(base64Encoded: string),
              let state = try? JSONDecoder().decode(MatchState.self, from: data)
        else { return nil }
        return state
    }

    private static func compress(_ input: Data) -> Data? {
        guard !input.isEmpty else { return Data() }
        let capacity = input.count + 1024
        let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { dst.deallocate() }
        let written = input.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
            guard let base = src.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            return compression_encode_buffer(dst, capacity, base, input.count, nil, COMPRESSION_LZFSE)
        }
        guard written > 0 else { return nil }
        return Data(bytes: dst, count: written)
    }

    private static func decompress(_ input: Data) -> Data? {
        guard !input.isEmpty else { return Data() }
        let capacity = max(input.count * 8, 64 * 1024)
        let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { dst.deallocate() }
        let written = input.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
            guard let base = src.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            return compression_decode_buffer(dst, capacity, base, input.count, nil, COMPRESSION_LZFSE)
        }
        guard written > 0 else { return nil }
        return Data(bytes: dst, count: written)
    }
}
