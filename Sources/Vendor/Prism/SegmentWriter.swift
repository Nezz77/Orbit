// Swift port of Prism's segmented/writer.rs and HTTP resume state.
// Copyright (c) 2026 Jan Sechovec and Prism contributors. See Resources/Licenses/Prism.txt.
import Foundation
import Darwin

/// Orbit owns the paths. Never take a file path from the server or a decoded checkpoint.
struct PrismFiles {
    let part: URL
    let state: URL
    let stage: URL

    init(storage: URL, id: UUID) {
        let base = storage.appending(path: id.uuidString)
        part = base.appendingPathExtension("prismpart")
        state = base.appendingPathExtension("prism.json")
        stage = base.appendingPathExtension("staging")
    }

    func discard() {
        try? FileManager.default.removeItem(at: state)
        try? FileManager.default.removeItem(at: part)
    }

    struct Checkpoint: Codable {
        let source: URL
        let name: String
        let total: Int64
        let validator: String?
        let segments: [PrismSegmentTable.Segment]
    }

    func restore(source: URL) -> (Checkpoint, PrismSegmentTable)? {
        guard let data = try? Data(contentsOf: state),
              let saved = try? JSONDecoder().decode(Checkpoint.self, from: data),
              saved.source == source, saved.total > 0, saved.total < Int64.max - 4096,
              saved.name == DownloadFiles.safeName(saved.name),
              let table = PrismSegmentTable(restoring: saved.segments, size: saved.total),
              table.written > 0, table.written < saved.total,
              let values = try? part.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize,
              size <= saved.total, saved.segments.allSatisfy({ $0.pos == $0.start || $0.pos <= size })
        else { return nil }
        return (saved, table)
    }

    func open(resume: Bool) throws -> FileHandle {
        try FileManager.default.createDirectory(at: part.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !resume { discard() }
        let flags = O_RDWR | O_CLOEXEC | O_NOFOLLOW | (resume ? 0 : O_CREAT | O_EXCL)
        let fd = Darwin.open(part.path, flags, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    /// pwrite avoids a shared seek cursor and copies directly from the URLSession buffer.
    static func write(_ data: Data, slice: Range<Int>, at offset: Int64, into file: FileHandle) throws {
        guard !slice.isEmpty else { return }
        try data.withUnsafeBytes { buffer in
            let start = buffer.baseAddress!.advanced(by: slice.lowerBound)
            var done = 0
            while done < slice.count {
                let n = Darwin.pwrite(file.fileDescriptor, start.advanced(by: done), slice.count - done, offset + Int64(done))
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                done += n
            }
        }
    }

    func save(_ checkpoint: Checkpoint, handle: FileHandle) throws {
        // A checkpoint must never advertise progress beyond the durable file.
        try handle.synchronize()
        try OrbitStorage.write(JSONEncoder().encode(checkpoint), to: state)
    }

    func finish(_ handle: FileHandle, size: Int64) throws {
        try handle.synchronize()
        guard try handle.seekToEnd() == UInt64(size) else { throw DownloadFailure.invalidResponse }
        try handle.close()
        try FileManager.default.moveItem(at: part, to: stage)
        try? FileManager.default.removeItem(at: state)
    }
}
