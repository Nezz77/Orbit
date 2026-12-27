// Adapted from Prism's HTTP probe, validators and bounded range handling.
// Copyright (c) 2026 Jan Sechovec and Prism contributors. See Resources/Licenses/Prism.txt.
import Foundation

struct PrismHTTPRange {
    let bytes: Range<Int64>
    let total: Int64

    init?(_ response: HTTPURLResponse, requested: Range<Int64>) {
        guard response.statusCode == 206,
              let value = response.value(forHTTPHeaderField: "Content-Range")?.lowercased(),
              value.hasPrefix("bytes "),
              (response.value(forHTTPHeaderField: "Content-Encoding") ?? "identity").lowercased() == "identity"
        else { return nil }
        let fields = value.dropFirst(6).split(separator: "/", omittingEmptySubsequences: false)
        let bounds = fields.first?.split(separator: "-", omittingEmptySubsequences: false) ?? []
        guard fields.count == 2, bounds.count == 2, let size = Int64(fields[1]),
              let first = Int64(bounds[0]), let last = Int64(bounds[1]),
              first == requested.lowerBound, first <= last, last < requested.upperBound,
              last < size, size < Int64.max - 4096 else { return nil }
        let length = response.expectedContentLength
        guard length < 0 || length == last - first + 1 else { return nil }
        bytes = first..<(last + 1)
        total = size
    }

    static func validator(_ response: HTTPURLResponse) -> String? {
        if let tag = response.value(forHTTPHeaderField: "ETag"), tag.hasPrefix("\""), tag.hasSuffix("\"") {
            return tag
        }
        return response.value(forHTTPHeaderField: "Last-Modified")
    }
}
