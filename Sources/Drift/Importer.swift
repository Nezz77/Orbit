import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

struct Importer {
    let storage: Storage
    static let images = ["gif", "webp", "png", "apng", "heics"]
    static let videos = ["mov", "mp4", "m4v", "mpg", "mpeg", "3gp", "mkv", "webm", "avi",
                         "wmv", "flv", "m2ts", "mts", "ogv", "ts", "dv", "mxf"]
    static let types: [UTType] = [.movie] + (images + videos).compactMap { UTType(filenameExtension: $0) }
    static let converter = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    func add(_ source: URL) async throws -> Wallpaper {
        let ext = source.pathExtension.lowercased()
        guard source.isFileURL, Self.images.contains(ext) || Self.videos.contains(ext),
              try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw DriftError("Choose a video or animated image. For Live Photos, select the MOV file.")
        }
        try storage.prepare()
        let id = UUID().uuidString, name = source.deletingPathExtension().lastPathComponent
        let base = storage.media.appendingPathComponent(id)
        let thumbnail = base.appendingPathExtension("jpg")
        var destination = base.appendingPathExtension(ext)
        do {
            if Self.images.contains(ext) {
                destination = base.appendingPathExtension("mp4")
                try await AnimationEncoder.convert(source, to: destination)
            } else {
                if !["mkv", "webm", "avi", "wmv", "flv", "ogv"].contains(ext) {
                    do {
                        let item = try await inspect(source, id: id, name: name, thumbnail: thumbnail)
                        try FileManager.default.copyItem(at: source, to: destination)
                        return item
                    } catch is MediaFailure {
                        // Try a local transcode when AVFoundation has no suitable decoder.
                    }
                }
                destination = base.appendingPathExtension("mp4")
                try transcode(source, to: destination)
            }
            return try await inspect(destination, id: id, name: name, thumbnail: thumbnail)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            try? FileManager.default.removeItem(at: thumbnail)
            throw error
        }
    }

    private struct MediaFailure: LocalizedError {
        var errorDescription: String? { "No playable video was found. Try an H.264 or HEVC movie." }
    }

    private func inspect(_ url: URL, id: String, name: String, thumbnail: URL) async throws -> Wallpaper {
        let asset = AVURLAsset(url: url)
        let size: CGSize, seconds: Double, image: CGImage
        do {
            guard try await asset.load(.isPlayable), let track = try await asset.loadTracks(withMediaType: .video).first else {
                throw MediaFailure()
            }
            seconds = try await asset.load(.duration).seconds
            size = try await track.load(.naturalSize).applying(track.load(.preferredTransform))
            guard seconds.isFinite, seconds > 0, seconds < 1e9, abs(size.width) >= 1, abs(size.height) >= 1 else {
                throw MediaFailure()
            }
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 720, height: 480)
            let time = CMTime(seconds: min(seconds * 0.15, 2), preferredTimescale: 600)
            if #available(macOS 13, *) {
                image = try await generator.image(at: time).image
            } else {
                image = try generator.copyCGImage(at: time, actualTime: nil)
            }
        } catch { throw MediaFailure() }
        guard let output = CGImageDestinationCreateWithURL(thumbnail as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw DriftError("Couldn’t create a preview.") }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw DriftError("Couldn’t save the preview.") }
        return Wallpaper(id: id, name: name, ext: url.pathExtension.lowercased(), width: Int(abs(size.width).rounded()),
                         height: Int(abs(size.height).rounded()), seconds: seconds)
    }

    private func transcode(_ source: URL, to destination: URL) throws {
        guard let binary = Self.converter else {
            throw DriftError("macOS couldn’t play this file. Try an H.264 MP4 or install FFmpeg with Homebrew.")
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: binary)
        task.arguments = ["-nostdin", "-v", "error", "-n", "-protocol_whitelist", "file",
                          "-format_whitelist", "mov,matroska,webm,avi,asf,flv,mpeg,mpegts,ogg,dv,mxf",
                          "-i", source.path, "-map", "0:V:0", "-an", "-sn", "-dn", "-map_metadata", "-1",
                          "-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2", "-c:v", "libx264", "-preset", "veryfast",
                          "-crf", "18", "-threads", "4", "-pix_fmt", "yuv420p", destination.path]
        task.standardError = FileHandle.nullDevice
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw MediaFailure() }
    }
}

// Preserve variable frame timing while converting animated images to silent loops.
private enum AnimationEncoder {
    static func convert(_ source: URL, to url: URL) async throws {
        let failure = DriftError("Couldn’t convert this animation to a movie.")
        guard let frames = CGImageSourceCreateWithURL(source as CFURL, nil),
              CGImageSourceGetCount(frames) > 1, let first = CGImageSourceCreateImageAtIndex(frames, 0, nil)
        else { throw DriftError("This looks like a still image. Choose an animated image or video.") }
        let scale = min(1.0, 4096.0 / Double(max(first.width, first.height)))
        let width = max(2, Int(Double(first.width) * scale) / 2 * 2)
        let height = max(2, Int(Double(first.height) * scale) / 2 * 2)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true, kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.canAdd(input) else { throw failure }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? failure }
        writer.startSession(atSourceTime: .zero)
        defer { if writer.status == .writing { writer.cancelWriting() } }
        var time = CMTime.zero
        for index in 0..<CGImageSourceGetCount(frames) {
            let deadline = Date().addingTimeInterval(30)
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing, Date() < deadline else { throw writer.error ?? failure }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            try autoreleasepool {
                var result: CVPixelBuffer?
                guard let pool = adaptor.pixelBufferPool,
                      CVPixelBufferPoolCreatePixelBuffer(nil, pool, &result) == kCVReturnSuccess, let buffer = result,
                      let image = CGImageSourceCreateImageAtIndex(frames, index, nil) else { throw failure }
                try draw(image, into: buffer, width: width, height: height)
                guard adaptor.append(buffer, withPresentationTime: time) else { throw writer.error ?? failure }
                let props = CGImageSourceCopyPropertiesAtIndex(frames, index, nil) as? [String: Any]
                let dict = ["{GIF}", "{WebP}", "{PNG}", "{HEICS}"].compactMap { props?[$0] as? [String: Any] }.first
                let delay = (dict?["UnclampedDelayTime"] ?? dict?["DelayTime"]) as? Double ?? 0.1
                time = time + CMTime(seconds: delay > 0 ? delay : 0.1, preferredTimescale: 6000)
            }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: time)
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? failure }
    }

    private static func draw(_ image: CGImage, into buffer: CVPixelBuffer, width: Int, height: Int) throws {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { throw DriftError("Couldn’t decode the animated image.") }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(rect)
        context.draw(image, in: rect)
    }
}
