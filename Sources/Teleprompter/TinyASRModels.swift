import CryptoKit
import Foundation
import zlib

enum TinyASRError: LocalizedError {
    case language, download, integrity, bundledModel, load, audio, recognition

    var errorDescription: String? {
        switch self {
        case .language: "Choose a supported TinyASR language or switch to Apple Speech."
        case .download: "TinyASR couldn't download its model. Check your connection and try again, or use Apple Speech."
        case .integrity: "TinyASR couldn't verify the downloaded model. Try again or use Apple Speech."
        case .bundledModel: "Orbit’s built-in speech files are missing or damaged. Reinstall Orbit or use Apple Speech."
        case .load: "TinyASR couldn't open this language model. Choose another language or use Apple Speech."
        case .audio: "TinyASR couldn't process microphone audio. Check your input device and try again."
        case .recognition: "TinyASR couldn't continue listening. Try again or use Apple Speech."
        }
    }
}

struct TinyASRPack: Sendable {
    // TelegramMessenger/TinyASR LFS sizes and SHA-256 digests, including the shared Silero detector.
    static let revision = "a0af25f631486ab93cc7dcc692123e968d31830d"
    static let directory = OrbitStorage.appSupport.appending(path: "TinyASR/\(revision)", directoryHint: .isDirectory)
    static let detector = Asset(name: "silero_vad.onnx.gz", bytes: 1936861,
                                sha256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13")
    private static let models = [
        Asset(name: "en-es-it-pt.tzf.gz", bytes: 32201841, sha256: "7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20"),
        Asset(name: "fr-de.tzf.gz", bytes: 32274593, sha256: "bad824503ae2250abab9004e36e863746e540209e01200a2294314e185a6b226"),
        Asset(name: "ja.tzf.gz", bytes: 38764152, sha256: "a45ae9ceefd835f445129186d305162ee40a2c7603b2c8bd762e4a51cbb303d7"),
        Asset(name: "gu-bn-pa-si-or-as.tzf.gz", bytes: 38290793, sha256: "5199fb8981ed019731d7baa1b078043607814b9c10ee76f0ef741a4583d9c83d"),
        Asset(name: "ta-te-kn-ml.tzf.gz", bytes: 38749394, sha256: "650a602c38c3472f0edc7aed79419fa059dc1b8887dc2e49e2333503add04853"),
        Asset(name: "hi-mr-ur.tzf.gz", bytes: 31845582, sha256: "e3e961db0dfb0fc7508b70015280a1e7aae97d5a458840ca08b7d475e59a94ed")
    ]

    let language: String
    let model: Asset
    let resources: URL?

    init?(locale: Locale, resources: URL? = Bundle.main.resourceURL?.appending(path: "TinyASR")) {
        guard let code = locale.language.languageCode?.identifier,
              let model = Self.models.first(where: { $0.languages.contains(code) }) else { return nil }
        self.language = code
        self.model = model
        self.resources = resources
    }

    func downloadSize(in directory: URL = Self.directory) -> Int {
        if model.isBundled || model.hasExpectedSize(directory.appending(path: model.name)) { return 0 }
        return model.bytes
    }

    struct Asset: Sendable {
        let name: String
        let bytes: Int
        let sha256: String
        var isBundled: Bool { name == "en-es-it-pt.tzf.gz" || name == "silero_vad.onnx.gz" }
        var languages: [String] {
            String(name.prefix { $0 != "." }).components(separatedBy: "-")
        }

        func verified(_ data: Data) -> Bool {
            data.count == bytes && SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == sha256
        }

        func hasExpectedSize(_ url: URL) -> Bool {
            (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) == bytes
        }

        // Only fetch public weights. No microphone input or script text goes over the network.
        func load(in directory: URL, resources: URL? = nil, progress: @escaping @Sendable (Int) -> Void = { _ in }) async throws -> Data {
            try Task.checkCancellation()
            if isBundled {
                guard let file = resources?.appending(path: name), hasExpectedSize(file),
                      let data = try? Data(contentsOf: file, options: .mappedIfSafe), verified(data)
                else { throw TinyASRError.bundledModel }
                return try Self.inflateModel(data)
            }
            let file = directory.appending(path: name)
            if hasExpectedSize(file), let cached = try? Data(contentsOf: file), verified(cached) {
                return try Self.inflateModel(cached)
            }

            let url = URL(string: "https://huggingface.co/TelegramMessenger/TinyASR/resolve/\(revision)/models/\(name)")!
            let result: (URL, URLResponse)
            do {
                let observer = ModelDownloadObserver(bytes: bytes, report: progress)
                result = try await URLSession.shared.download(from: url, delegate: observer)
            } catch {
                try Task.checkCancellation()
                throw TinyASRError.download
            }
            defer { try? FileManager.default.removeItem(at: result.0) }
            try Task.checkCancellation()
            guard let response = result.1 as? HTTPURLResponse, response.statusCode == 200 else {
                throw TinyASRError.download
            }
            guard hasExpectedSize(result.0) else { throw TinyASRError.integrity }
            let data = try Data(contentsOf: result.0)
            guard verified(data) else { throw TinyASRError.integrity }
            try Task.checkCancellation()
            try OrbitStorage.write(data, to: file)
            return try Self.inflateModel(data)
        }

        // Gzip records the uncompressed size in its last four bytes. Bound it even for verified files.
        static func inflateModel(_ data: Data) throws -> Data {
            guard data.count >= 18 else { throw TinyASRError.integrity }
            let count = data.suffix(4).reversed().reduce(0) { ($0 << 8) | Int($1) }
            guard (1...96_000_000).contains(count) else { throw TinyASRError.integrity }
            var stream = z_stream()
            guard inflateInit2_(&stream, MAX_WBITS + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
            else { throw TinyASRError.integrity }
            defer { inflateEnd(&stream) }
            var output = Data(count: count)
            let result = data.withUnsafeBytes { source in
                output.withUnsafeMutableBytes { destination in
                    stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: Bytef.self).baseAddress)
                    stream.avail_in = uInt(source.count)
                    stream.next_out = destination.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(destination.count)
                    return inflate(&stream, Z_FINISH)
                }
            }
            guard result == Z_STREAM_END, stream.total_out == count else { throw TinyASRError.integrity }
            return output
        }
    }
}

// One delegate per download. URLSession calls didCreateTask synchronously before the task starts.
private final class ModelDownloadObserver: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let bytes: Int64
    private let report: @Sendable (Int) -> Void
    private var observation: NSKeyValueObservation?

    init(bytes: Int, report: @escaping @Sendable (Int) -> Void) {
        self.bytes = Int64(bytes)
        self.report = report
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.observe(\.countOfBytesReceived, options: [.old, .new]) { [bytes, report] _, change in
            // Use the pinned file size even when the CDN omits Content-Length.
            guard let written = change.newValue, written > 0,
                  written * 100 / bytes > (change.oldValue ?? 0) * 100 / bytes else { return }
            report(Int(min(written, bytes)))
        }
    }
}
