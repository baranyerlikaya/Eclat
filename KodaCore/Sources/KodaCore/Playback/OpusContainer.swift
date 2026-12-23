import Foundation

/// Repackage a single stereo Opus track without decoding or encoding its audio.
/// Only accept the 20 ms, unencrypted, non-laced WebM layout used for music.
/// Unsupported variants leave the existing player item in place.
enum OpusContainer {
    enum Failure: LocalizedError {
        case unsupported
        case missing, filtered, expired, size, http(Int), incomplete(Int, Int), range, packet, header, playback, duration
        var errorDescription: String? {
            switch self {
            case .missing: "YouTube returned no Opus stream."
            case .filtered: "Opus listed but no direct 48 kHz stereo stream for this soundtrack."
            case .expired: "Opus URL expired."
            case .size: "Opus file size unknown or over 32 MiB."
            case .http(let code): "Opus download failed (HTTP \(code))."
            case .incomplete(let got, let total): "Incomplete Opus download (\(got) of \(total) bytes)."
            case .range: "Opus server returned an unexpected byte range."
            case .packet: "Unsupported WebM packet layout."
            case .header: "Unsupported Opus track header."
            case .unsupported: "Could not read the downloaded WebM container."
            case .playback: "This device could not open the Opus audio."
            case .duration: "Decoded Opus duration differs from the recording."
            }
        }
    }

    static func validate(status: Int, contentRange: String?, offset: Int, count: Int, total: Int) throws {
        guard status == 200 || status == 206 else { throw Failure.http(status) }
        guard count > 0, count <= total - offset else { throw Failure.incomplete(offset + count, total) }
        if status == 200 {
            guard offset == 0, count == total else { throw Failure.incomplete(count, total) }
        } else {
            guard contentRange?.lowercased() == "bytes \(offset)-\(offset + count - 1)/\(total)" else {
                throw Failure.range
            }
        }
    }

    static func caf(_ bytes: Data) throws -> Data {
        guard bytes.count <= 32 * 1024 * 1024 else { throw Failure.unsupported }
        let input = [UInt8](bytes)
        var track: Int?, priming = 0, padding = 0, count = 0
        var payload = Data(), sizes = Data()

        func integer(_ pos: inout Int, end: Int, id: Bool = false) throws -> Int {
            guard pos < end, input[pos] != 0 else { throw Failure.unsupported }
            let length = input[pos].leadingZeroBitCount + 1
            guard length <= (id ? 4 : 8), pos + length <= end else { throw Failure.unsupported }
            var value = Int(input[pos])
            if !id { value &= 255 >> length }
            pos += 1
            for _ in 1..<length {
                value = (value << 8) | Int(input[pos])
                pos += 1
            }
            return value
        }

        func elements(_ range: Range<Int>, _ visit: (Int, Range<Int>) throws -> Void) throws {
            var pos = range.lowerBound
            while pos < range.upperBound {
                let id = try integer(&pos, end: range.upperBound, id: true)
                let sizeStart = pos
                var size = try integer(&pos, end: range.upperBound)
                // An unknown-size Segment can extend to EOF in a complete WebM.
                if id == 0x18538067, size == (1 << (7 * (pos - sizeStart))) - 1 {
                    size = range.upperBound - pos
                }
                guard size <= range.upperBound - pos else { throw Failure.unsupported }
                try visit(id, pos..<(pos + size))
                pos += size
            }
        }

        func packet(_ range: Range<Int>) throws {
            if count % 128 == 0 { try Task.checkCancellation() }
            var pos = range.lowerBound
            let number = try integer(&pos, end: range.upperBound)
            guard number == track, pos + 3 < range.upperBound, input[pos+2] & 0x0e == 0,
                  padding == 0, count < 45000 else { throw Failure.packet }
            pos += 3
            let toc = input[pos], size = range.upperBound - pos
            // One 20 ms frame, per RFC 6716 section 3.1.
            let config = Int(toc >> 3)
            guard toc & 3 == 0, [1,5,9,13,15,19,23,27,31].contains(config),
                  size <= 1276 else { throw Failure.packet }
            if size >= 128 { sizes.append(UInt8(128 | (size >> 7))) }
            sizes.append(UInt8(size & 127))
            payload.append(contentsOf: input[pos..<range.upperBound])
            count += 1
        }

        try elements(input.indices) { id, segment in
            guard id == 0x18538067 else { return }
            try elements(segment) { kind, body in
                switch kind {
                case 0x1654ae6b:
                    try elements(body) { tag, entry in
                        guard tag == 0xae else { return }
                        guard track == nil else { throw Failure.unsupported }
                        var codec = false, header = false
                        try elements(entry) { field, value in
                            switch field {
                            case 0xd7 where value.count == 1: track = Int(input[value.lowerBound])
                            case 0x86: codec = input[value].elementsEqual("A_OPUS".utf8)
                            case 0x6d80: throw Failure.unsupported
                            case 0x63a2:
                                let h = input[value], i = value.lowerBound
                                guard h.count == 19, h.prefix(8).elementsEqual("OpusHead".utf8),
                                      h[i+8] == 1, h[i+9] == 2, h.suffix(3).allSatisfy({ $0 == 0 })
                                else { throw Failure.header }
                                priming = Int(h[i+10]) + 256 * Int(h[i+11])
                                header = true
                            default: break
                            }
                        }
                        guard codec, header, track != nil else { throw Failure.header }
                    }
                case 0x1f43b675:
                    try elements(body) { tag, block in
                        if tag == 0xa3 { try packet(block) }
                        if tag == 0xa0 {
                            var trim = 0
                            try elements(block) { field, value in
                                if field == 0xa1 { try packet(value) }
                                if field == 0x75a2 {
                                    guard (1...8).contains(value.count), input[value.lowerBound] < 128 else { throw Failure.unsupported }
                                    let ns = input[value].reduce(0) { ($0 << 8) | Int($1) }
                                    guard ns <= 20_000_000 else { throw Failure.unsupported }
                                    trim = (ns * 48 + 500_000) / 1_000_000
                                }
                            }
                            padding = trim
                        }
                    }
                default: break
                }
            }
        }
        let valid = count * 960 - priming - padding
        guard valid > 0 else { throw Failure.unsupported }
        var out = Data()
        func tag(_ name: String) { out.append(contentsOf: name.utf8) }
        func put<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.bigEndian) { out.append(contentsOf: $0) }
        }
        tag("caff"); put(UInt32(65536))
        tag("desc"); put(Int64(32)); put(48000.0.bitPattern); tag("opus")
        for n: UInt32 in [0, 0, 960, 2, 0] { put(n) }
        tag("data"); put(Int64(payload.count + 4)); put(UInt32(0)); out.append(payload)
        tag("pakt"); put(Int64(24 + sizes.count)); put(Int64(count)); put(Int64(valid))
        put(Int32(priming)); put(Int32(padding)); out.append(sizes)
        return out
    }
}
