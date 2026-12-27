// Swift port of Prism 1.2.7, crates/prism-engine/src/segmented/table.rs.
// Copyright (c) 2026 Jan Sechovec and Prism contributors. See Resources/Licenses/Prism.txt.
import Foundation

/// Ranges are half-open. Only the writer advances pos, after its bytes reach the part file.
/// A single serial URLSession delegate queue owns this table for each download.
struct PrismSegmentTable {
    struct Segment: Codable, Equatable {
        let start: Int64
        var pos: Int64
        var end: Int64
        var remaining: Int64 { end - pos }
    }

    static let minSplit: Int64 = 1 << 20
    private static let alignment: Int64 = 4096
    private(set) var segments: [Segment]
    private(set) var written: Int64
    private var owners: [Int: Int64] = [:] // segment index → end of current HTTP request

    init(size: Int64) {
        segments = [Segment(start: 0, pos: 0, end: size)]
        written = 0
    }

    init?(restoring segments: [Segment], size: Int64) {
        // Split pieces are appended to keep active indices stable, so validate in file order.
        var cursor: Int64 = 0
        var bytes: Int64 = 0
        for s in segments.sorted(by: { $0.start < $1.start }) {
            guard s.start == cursor, s.start < s.end, s.start <= s.pos, s.pos <= s.end, s.end <= size else { return nil }
            cursor = s.end
            bytes += s.pos - s.start
        }
        guard cursor == size, size > 0 else { return nil }
        self.segments = segments
        written = bytes
    }

    /// Reclaim unfinished pieces first, then steal half of the largest remaining assignment.
    /// Reserve all initial workers before starting requests to avoid redundant reads.
    mutating func acquire() -> Int? {
        var free: Int?
        var busy: Int?
        for i in segments.indices where segments[i].remaining > 0 {
            let remaining = segments[i].remaining
            if owners[i] == nil {
                if remaining > (free.map { segments[$0].remaining } ?? 0) { free = i }
            } else if remaining >= 2 * Self.minSplit && remaining > (busy.map { segments[$0].remaining } ?? 0) {
                busy = i
            }
        }
        if let free {
            owners[free] = segments[free].pos
            return free
        }
        guard let busy else { return nil }
        let s = segments[busy]
        let mid = (s.pos + s.remaining / 2) / Self.alignment * Self.alignment
        let requestEnd = owners[busy] ?? s.pos
        let hint = requestEnd + (Self.alignment - requestEnd % Self.alignment) % Self.alignment
        let split = hint > mid && hint <= s.end - Self.minSplit ? hint : mid
        segments[busy].end = split
        let index = segments.count
        segments.append(Segment(start: split, pos: split, end: s.end))
        owners[index] = split
        return index
    }

    mutating func request(_ index: Int, limit: Int64) -> Range<Int64> {
        let s = segments[index]
        let end = s.pos + min(limit, s.remaining)
        owners[index] = end
        return s.pos..<end
    }

    mutating func advance(_ index: Int, bytes: Int64) {
        segments[index].pos += bytes
        written += bytes
    }

    mutating func release(_ index: Int) {
        owners[index] = nil
    }
}
