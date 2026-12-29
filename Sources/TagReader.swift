import AVFoundation
import UIKit

struct TagInfo {
    var title = ""
    var artist = ""
    var album = ""
    var duration = 0.0
}

enum TagReader {
    static func info(_ url: URL) async -> TagInfo {
        let asset = AVURLAsset(url: url)
        var out = TagInfo()
        if let d = try? await asset.load(.duration), d.seconds.isFinite { out.duration = d.seconds }
        let items = (try? await asset.load(.commonMetadata)) ?? []
        out.title = await string(items, .commonIdentifierTitle)
        out.artist = await string(items, .commonIdentifierArtist)
        out.album = await string(items, .commonIdentifierAlbumName)
        return out
    }

    private static func string(_ items: [AVMetadataItem], _ id: AVMetadataIdentifier) async -> String {
        guard let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: id).first else { return "" }
        let value = try? await item.load(.stringValue)
        return ((value ?? nil) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func artwork(_ url: URL) async -> UIImage? {
        let asset = AVURLAsset(url: url)
        let items = (try? await asset.load(.commonMetadata)) ?? []
        guard let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierArtwork).first else { return nil }
        let value = try? await item.load(.dataValue)
        guard let data = value ?? nil else { return nil }
        return UIImage(data: data)
    }

    static func lyrics(_ url: URL) async -> String? {
        if url.pathExtension.lowercased() == "mp3", let s = id3Lyrics(url), !s.isEmpty { return s }
        let asset = AVURLAsset(url: url)
        let items = (try? await asset.load(.metadata)) ?? []
        for id in [AVMetadataIdentifier.iTunesMetadataLyrics, .id3MetadataUnsynchronizedLyric] {
            let s = await string(items, id)
            if !s.isEmpty { return s }
        }
        return nil
    }

    /// Legge il campo USLT degli MP3 (ID3 v2.3 e v2.4).
    private static func id3Lyrics(_ url: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        guard let headData = try? h.read(upToCount: 10) else { return nil }
        let head = [UInt8](headData)
        guard head.count == 10, head[0] == 0x49, head[1] == 0x44, head[2] == 0x33 else { return nil }
        let version = head[3]
        guard version == 3 || version == 4, head[5] & 0xC0 == 0 else { return nil }
        let size = safe(head, 6)
        guard size > 0, size < 64_000_000, let bodyData = try? h.read(upToCount: size) else { return nil }
        let b = [UInt8](bodyData)
        var p = 0
        while p + 10 <= b.count, b[p] != 0 {
            let n = version == 4 ? safe(b, p + 4) : (Int(b[p + 4]) << 24 | Int(b[p + 5]) << 16 | Int(b[p + 6]) << 8 | Int(b[p + 7]))
            guard n >= 0, p + 10 + n <= b.count else { return nil }
            if b[p] == 0x55, b[p + 1] == 0x53, b[p + 2] == 0x4C, b[p + 3] == 0x54 {
                return uslt(Array(b[(p + 10)..<(p + 10 + n)]))
            }
            p += 10 + n
        }
        return nil
    }

    private static func safe(_ b: [UInt8], _ o: Int) -> Int {
        Int(b[o] & 0x7F) << 21 | Int(b[o + 1] & 0x7F) << 14 | Int(b[o + 2] & 0x7F) << 7 | Int(b[o + 3] & 0x7F)
    }

    private static func uslt(_ f: [UInt8]) -> String? {
        guard f.count > 5 else { return nil }
        let enc = f[0]
        var p = 4
        if enc == 1 || enc == 2 {
            while p + 1 < f.count, !(f[p] == 0 && f[p + 1] == 0) { p += 2 }
            p += 2
        } else {
            while p < f.count, f[p] != 0 { p += 1 }
            p += 1
        }
        guard p < f.count else { return nil }
        let d = Data(f[p...])
        switch enc {
        case 0: return String(data: d, encoding: .isoLatin1)
        case 1: return String(data: d, encoding: .utf16)
        case 2: return String(data: d, encoding: .utf16BigEndian)
        default: return String(data: d, encoding: .utf8)
        }
    }
}
