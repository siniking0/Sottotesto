import Foundation
import CryptoKit

/// Riconosce la stessa registrazione anche se cambiano titolo, copertina o testo dentro il file.
enum AudioData {
    struct Span: Sendable { let start: UInt64; let length: UInt64 }

    private static func bytes(_ h: FileHandle, _ at: UInt64, _ n: Int) -> [UInt8] {
        guard (try? h.seek(toOffset: at)) != nil, let d = try? h.read(upToCount: n) else { return [] }
        return [UInt8](d)
    }
    private static func text(_ b: [UInt8], _ r: Range<Int>) -> String { String(decoding: b[r], as: UTF8.self) }

    static func span(_ url: URL) -> Span? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        guard let size = try? h.seekToEnd(), size > 32 else { return nil }
        let head = bytes(h, 0, 12)
        guard head.count == 12 else { return nil }

        if text(head, 4..<8) == "ftyp" {
            var p: UInt64 = 0
            var best = Span(start: 0, length: 0)
            while p + 16 <= size {
                let b = bytes(h, p, 16)
                guard b.count == 16 else { break }
                var n = b[0..<4].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
                var skip: UInt64 = 8
                if n == 1 { n = b[8..<16].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }; skip = 16 }
                if n == 0 { n = size - p }
                guard n >= skip, n <= size - p else { break }
                if text(b, 4..<8) == "mdat", n - skip > best.length { best = Span(start: p + skip, length: n - skip) }
                p += n
            }
            return best.length > 0 ? best : Span(start: 0, length: size)
        }
        if text(head, 0..<4) == "RIFF" {
            var p: UInt64 = 12
            while p + 8 <= size {
                let b = bytes(h, p, 8)
                guard b.count == 8 else { break }
                let n = UInt64(b[4]) | UInt64(b[5]) << 8 | UInt64(b[6]) << 16 | UInt64(b[7]) << 24
                if text(b, 0..<4) == "data" { return Span(start: p + 8, length: min(n, size - p - 8)) }
                p += 8 + n + (n & 1)
            }
            return Span(start: 0, length: size)
        }
        var start: UInt64 = 0
        var end = size
        if text(head, 0..<3) == "ID3" {
            let n = UInt64(head[6] & 0x7F) << 21 | UInt64(head[7] & 0x7F) << 14 | UInt64(head[8] & 0x7F) << 7 | UInt64(head[9] & 0x7F)
            let s = 10 + n + (head[5] & 0x10 != 0 ? 10 : 0)
            if s < size { start = s }
        }
        let tail = bytes(h, size - 128 > start ? size - 128 : start, 3)
        if tail.count == 3, text(tail, 0..<3) == "TAG", size - 128 > start { end = size - 128 }
        return Span(start: start, length: end - start)
    }

    static func hash(_ url: URL, _ s: Span) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url), (try? h.seek(toOffset: s.start)) != nil else { return nil }
        defer { try? h.close() }
        var sha = SHA256()
        var left = s.length
        while left > 0 {
            var got = 0
            autoreleasepool {
                if let d = try? h.read(upToCount: Int(min(left, 1_048_576))), !d.isEmpty { sha.update(data: d); got = d.count }
            }
            if got == 0 { return nil }
            left -= UInt64(got)
        }
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
