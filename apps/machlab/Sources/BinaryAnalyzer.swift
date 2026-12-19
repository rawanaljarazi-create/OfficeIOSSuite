import Foundation
import CryptoKit

struct BinaryAnalysis {
    let fileName: String
    let sizeBytes: Int
    let detectedFormat: String
    let overallEntropy: Double
    let entropyBins: [Double]
    let sha256: String
    let md5: String
    let strings: [String]
    let machO: MachOLoadSummary?
}

enum BinaryAnalyzer {
    static func analyze(data: Data, fileName: String) -> BinaryAnalysis {
        let format = detectFormat(data)
        let overall = shannonEntropy(data)
        let bins = entropyProfile(data, binCount: 64)
        let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let md5 = Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let strs = extractStrings(data, minLength: 5, maxResults: 300)
        let machO = DyldEngine.inspectData(data)

        return BinaryAnalysis(
            fileName: fileName,
            sizeBytes: data.count,
            detectedFormat: format,
            overallEntropy: overall,
            entropyBins: bins,
            sha256: sha,
            md5: md5,
            strings: strs,
            machO: machO
        )
    }

    static func detectFormat(_ data: Data) -> String {
        guard data.count >= 4 else { return "Raw Bytes (\(data.count) B)" }
        let b = [UInt8](data.prefix(16))
        if b[0] == 0xCF && b[1] == 0xFA && b[2] == 0xED && b[3] == 0xFE { return "Mach-O 64-bit (Little Endian)" }
        if b[0] == 0xCA && b[1] == 0xFE && b[2] == 0xBA && b[3] == 0xBE { return "Mach-O Universal / Fat Binary" }
        if b[0] == 0x7F && b[1] == 0x45 && b[2] == 0x4C && b[3] == 0x46 { return "ELF Executable / Library" }
        if b[0] == 0x4D && b[1] == 0x5A { return "Windows PE / MZ Binary" }
        if b[0] == 0x50 && b[1] == 0x4B && b[2] == 0x03 && b[3] == 0x04 { return "ZIP / IPA Archive" }
        if b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47 { return "PNG Image" }
        if b[0] == 0x25 && b[1] == 0x50 && b[2] == 0x44 && b[3] == 0x46 { return "PDF Document" }
        if b[0] == 0x1F && b[1] == 0x8B { return "GZIP Compressed Stream" }
        if data.count >= 8, String(decoding: b.prefix(8), as: UTF8.self) == "bplist00" { return "Apple Binary Property List" }
        if data.count >= 16, String(decoding: b.prefix(15), as: UTF8.self) == "SQLite format 3" { return "SQLite 3 Database" }
        if String(data: data.prefix(256), encoding: .utf8) != nil { return "UTF-8 Text / Source" }
        return "Unknown Binary"
    }

    static func shannonEntropy(_ slice: Data) -> Double {
        guard !slice.isEmpty else { return 0 }
        var counts = [Int](repeating: 0, count: 256)
        slice.withUnsafeBytes { raw in
            for byte in raw {
                counts[Int(byte)] += 1
            }
        }
        let total = Double(slice.count)
        var entropy = 0.0
        for c in counts where c > 0 {
            let p = Double(c) / total
            entropy -= p * log2(p)
        }
        return entropy
    }

    static func entropyProfile(_ data: Data, binCount: Int) -> [Double] {
        guard !data.isEmpty else { return [] }
        let n = min(binCount, max(1, data.count))
        let step = max(1, data.count / n)
        var bins: [Double] = []
        bins.reserveCapacity(n)
        var idx = 0
        while idx < data.count && bins.count < n {
            let end = min(data.count, idx + step)
            bins.append(shannonEntropy(data.subdata(in: idx..<end)))
            idx = end
        }
        return bins
    }

    static func extractStrings(_ data: Data, minLength: Int, maxResults: Int) -> [String] {
        var found: [String] = []
        var current: [UInt8] = []
        let scanLimit = min(data.count, 512 * 1024)
        data.prefix(scanLimit).withUnsafeBytes { raw in
            for byte in raw {
                if byte >= 0x20 && byte <= 0x7E {
                    current.append(byte)
                } else {
                    if current.count >= minLength {
                        found.append(String(decoding: current, as: UTF8.self))
                        if found.count >= maxResults { break }
                    }
                    current.removeAll(keepingCapacity: true)
                }
            }
        }
        if current.count >= minLength && found.count < maxResults {
            found.append(String(decoding: current, as: UTF8.self))
        }
        return found
    }

    static func hexRows(data: Data, offset: Int, rowCount: Int) -> [String] {
        guard offset < data.count else { return [] }
        let bytesPerRow = 16
        var rows: [String] = []
        rows.reserveCapacity(rowCount)
        for r in 0..<rowCount {
            let start = offset + r * bytesPerRow
            if start >= data.count { break }
            let end = min(data.count, start + bytesPerRow)
            let chunk = [UInt8](data.subdata(in: start..<end))
            let hexPart = (0..<bytesPerRow).map { i -> String in
                if i < chunk.count {
                    return String(format: "%02X", chunk[i])
                }
                return "  "
            }.joined(separator: " ")
            let asciiPart = chunk.map { b -> String in
                (b >= 0x20 && b <= 0x7E) ? String(UnicodeScalar(b)) : "."
            }.joined()
            rows.append(String(format: "%06X  %@  |%@|", start, hexPart, asciiPart))
        }
        return rows
    }

    static func selfBinaryData() -> (Data, String) {
        if let execURL = Bundle.main.executableURL,
           let data = try? Data(contentsOf: execURL) {
            return (data, execURL.lastPathComponent + " (self)")
        }
        return (Data("MachLab fallback buffer".utf8), "fallback.bin")
    }
}
