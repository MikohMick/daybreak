import Foundation

/// Reads JSON-lines files without loading them whole: session files can be hundreds of MB.
enum JSONLines {
    typealias Record = [String: Any]

    /// The complete records in the last `bytes` of the file, in file order. Malformed lines are skipped.
    static func tail(of url: URL, bytes: Int) -> [Record] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), size > 0 else { return [] }
        let offset = size > UInt64(bytes) ? size - UInt64(bytes) : 0
        guard (try? handle.seek(toOffset: offset)) != nil, let data = try? handle.readToEnd() else { return [] }
        var lines = data.split(separator: 0x0A, omittingEmptySubsequences: true)
        if offset > 0, !lines.isEmpty { lines.removeFirst() } // starts mid-line
        return lines.compactMap(parse)
    }

    /// Walks records from the start of the file until `visit` returns false or `maxBytes` were read.
    static func head(of url: URL, maxBytes: Int, chunk: Int = 256 * 1024, visit: (Record) -> Bool) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        var buffer = Data()
        var read = 0
        while read < maxBytes {
            guard let data = try? handle.read(upToCount: chunk), !data.isEmpty else { break }
            read += data.count
            buffer.append(data)
            while let newline = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<newline]
                buffer.removeSubrange(buffer.startIndex...newline)
                if let record = parse(line), !visit(record) { return }
            }
        }
        if read < maxBytes, let record = parse(buffer) { _ = visit(record) } // last line without a newline
    }

    /// Activity times from the end of the file backwards, without parsing JSON: finds every
    /// `"timestamp":"…"` value. Stops once it has covered `window` before the newest time found, or after
    /// `maxBytes`. Cheap enough to cover days of a huge session where full parsing would be slow.
    static func recentTimestamps(of url: URL, window: TimeInterval, chunk: Int = 4 * 1024 * 1024,
                                 maxBytes: Int = 96 * 1024 * 1024) -> [Date] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), size > 0 else { return [] }
        let key = Data(#""timestamp":""#.utf8)
        var dates: [Date] = []
        var newest: Date?
        var end = size
        var scanned = 0
        while end > 0 && scanned < maxBytes {
            let start = end > UInt64(chunk) ? end - UInt64(chunk) : 0
            let overlap = min(UInt64(48), size - end) // a value split across the chunk boundary
            guard (try? handle.seek(toOffset: start)) != nil,
                  let data = try? handle.read(upToCount: Int(end - start + overlap)) else { break }
            scanned += data.count
            var oldestHere: Date?
            var searchFrom = data.startIndex
            while let hit = data.range(of: key, in: searchFrom..<data.endIndex) {
                let valueStart = hit.upperBound
                let limit = min(valueStart + 40, data.endIndex)
                if let quote = data[valueStart..<limit].firstIndex(of: 0x22),
                   let text = String(data: data[valueStart..<quote], encoding: .utf8),
                   let date = Timestamps.parse(text) {
                    dates.append(date)
                    if newest == nil || date > newest! { newest = date }
                    if oldestHere == nil || date < oldestHere! { oldestHere = date }
                }
                searchFrom = hit.upperBound
            }
            if let newest, let oldestHere, newest.timeIntervalSince(oldestHere) >= window { break }
            end = start
        }
        return dates
    }

    static func parse<D: DataProtocol>(_ line: D) -> Record? {
        let data = Data(line)
        guard !data.isEmpty else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? Record
    }
}

enum Timestamps {
    private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parse(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        return withFraction.date(from: text) ?? plain.date(from: text)
    }
}
