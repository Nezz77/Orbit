import AVFoundation

/// Keep sample-rate conversion state between microphone buffers. Called by a single audio consumer.
struct SpeechAudioConverter {
    private var converter: AVAudioConverter?

    mutating func convert(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) throws -> AVAudioPCMBuffer? {
        guard buffer.frameLength > 0 else { return nil }
        if buffer.format == format { return buffer }
        if buffer.format != converter?.inputFormat || format != converter?.outputFormat {
            converter = AVAudioConverter(from: buffer.format, to: format)
        }
        guard let converter else { throw ConversionError() }
        let frames = ceil(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate)
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames) + 128)
        else { throw ConversionError() }
        var supplied = false
        let status = converter.convert(to: output, error: nil) { _, state in
            guard !supplied else { state.pointee = .noDataNow; return nil }
            supplied = true
            state.pointee = .haveData
            return buffer
        }
        guard status != .error else { throw ConversionError() }
        return output.frameLength == 0 ? nil : output
    }

    private struct ConversionError: LocalizedError {
        var errorDescription: String? { "Orbit couldn’t convert microphone audio. Check your input device and try again." }
    }
}
