import Foundation

/// Maps cumulative, revisable speech transcripts onto the original script's word indices.
struct VoiceScriptMatcher {
    private struct Token {
        let word: String
        let index: Int
    }

    private struct Cursor {
        var next: Int
        var unmatched = 0
    }

    private let script: [Token]
    private let end: Int
    private(set) var vocabulary: [String] = []
    private var previous: [String] = []
    // One checkpoint per spoken word plus the initial position. Rewind only the
    // recognizer's revised suffix, never the displayed reading position.
    private var checkpoints: [Cursor] = [Cursor(next: 0)]
    private var floor = 0
    private var longestTranscript = 0

    init(words: [String]) {
        let annotations = SpeechTextAlignment.annotationFlags(for: words)
        end = words.count
        var hints: [String] = []
        var seen = Set<String>()
        script = words.enumerated().compactMap { index, raw in
            guard !annotations[index] else { return nil }
            let word = Self.normalized(raw)
            guard !word.isEmpty else { return nil }
            // Give the on-device recognizer a small vocabulary of names and specialist terms.
            if hints.count < 100, (3...40).contains(word.count),
               raw.contains(where: \.isUppercase) || word.count >= 9,
               seen.insert(word).inserted {
                hints.append(raw.trimmingCharacters(in: .punctuationCharacters))
            }
            return Token(word: word, index: index)
        }
        vocabulary = hints
    }

    var nextWord: Int { floor < script.count ? script[floor].index : end }
    var needsHelp: Bool { (checkpoints.last?.unmatched ?? 0) >= 5 }

    /// TinyASR extracts rare words from raw text. Preserve spelling and omit stage directions.
    func upcomingWords(in original: [String]) -> [String] {
        script.dropFirst(floor).prefix(160).compactMap { token in
            let word = original[token.index]
            return word.utf8.count <= 160 ? word : nil
        }
    }

    mutating func reset(at word: Int, newTranscript: Bool = true) {
        if newTranscript {
            previous.removeAll(keepingCapacity: true)
            longestTranscript = 0
        }
        var low = 0
        var high = script.count
        while low < high {
            let middle = (low + high) / 2
            if script[middle].index < word { low = middle + 1 }
            else { high = middle }
        }
        floor = low
        // After a manual seek the recognizer still sends the earlier words.
        checkpoints = Array(repeating: Cursor(next: low), count: previous.count + 1)
    }

    mutating func consume(_ transcript: String) {
        let words = transcript.split(whereSeparator: \.isWhitespace)
            .map { Self.normalized(String($0)) }.filter { !$0.isEmpty }
        let shared = zip(words, previous).prefix { $0 == $1 }.count
        if shared == previous.count && shared == words.count { return }
        checkpoints.removeLast(previous.count - shared)
        var cursor = checkpoints[shared]
        for i in shared..<words.count {
            // After a correction, new speech can continue from the last visible word.
            if i >= longestTranscript { cursor.next = max(cursor.next, floor) }
            if let next = match(words, through: i, cursor: cursor) {
                cursor = Cursor(next: next)
            } else {
                cursor.unmatched += 1
            }
            checkpoints.append(cursor)
        }
        longestTranscript = max(longestTranscript, words.count)
        previous = words
        floor = max(floor, cursor.next)
    }

    private func match(_ words: [String], through i: Int, cursor: Cursor) -> Int? {
        let start = cursor.next
        guard start < script.count else { return nil }
        let word = words[i]
        if word == script[start].word { return start + 1 }

        // Dictation can join or split compounds, such as "sunrise" and "sun rise".
        if cursor.unmatched > 0, i > 0, words[i - 1] + word == script[start].word {
            return start + 1
        }
        if start + 1 < script.count, word == script[start].word + script[start + 1].word {
            return start + 2
        }

        // A single stray word must never jump the cue. Two words can recover
        // a small omission. Require a stronger phrase to skip an entire line.
        let available = min(6, cursor.unmatched + 1, i + 1)
        guard available >= 2 else { return nil }
        for length in stride(from: available, through: 2, by: -1) {
            let phrase = words[(i + 1 - length)...i]
            guard phrase.contains(where: { $0.count >= 3 }) else { continue }
            if start >= length && script[(start - length)..<start].map(\.word).elementsEqual(phrase) {
                // A speaker repeating the last phrase should not jump to its next occurrence.
                return nil
            }
            let distance = length >= 3 ? 32 : 5
            let limit = min(start + distance, script.count - length)
            guard limit > start else { continue }
            for offset in (start + 1)...limit where script[offset].word == phrase.first {
                if zip(script[offset...], phrase).allSatisfy({ $0.word == $1 }) {
                    return offset + length
                }
            }
        }
        return nil
    }

    private static func normalized(_ word: String) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }
}
