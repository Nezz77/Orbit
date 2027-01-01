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
    let english: Bool
    private(set) var vocabulary: [String] = []
    private var previous: [String] = []
    // One checkpoint per spoken word plus the initial position. Rewind only the
    // recognizer's revised suffix, never the displayed reading position.
    private var checkpoints: [Cursor] = [Cursor(next: 0)]
    private var floor = 0
    private var longestTranscript = 0

    init(words: [String], english: Bool = false) {
        self.english = english
        let annotations = SpeechTextAlignment.annotationFlags(for: words)
        end = words.count
        var hints: [String] = []
        var seen = Set<String>()
        script = words.enumerated().compactMap { index, raw in
            guard !annotations[index] else { return nil }
            let word = Self.normalized(raw, english: english)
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
            .map { Self.normalized(String($0), english: english) }.filter { !$0.isEmpty }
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

        // Accept small recognition errors at the current cue only, after a matched word.
        // Never infer the last word from an unfinished partial or skip on a repetition.
        let anchored = start > 0 && i > 0 && words[i - 1] == script[start - 1].word
        let expected = script[start].word
        if english, anchored, start + 1 < script.count, word != script[start - 1].word,
           word != script[start + 1].word, word.count >= 4, expected.count >= 5,
           word.first == expected.first,
           Self.oneEditApart(word, expected) || expected == word + "es" || expected == word + "ed" {
            return start + 1
        }

        // A recognizer often drops an article ("below the ridge river"). A
        // distinctive next word can restore the cue without waiting for a second one.
        if english, start + 1 < script.count, word == script[start + 1].word, word.count >= 4,
           start == 0 || word != script[start - 1].word {
            let dropped = Self.articles.contains(expected) && (anchored || (start == 0 && i == 0))
            let substituted = cursor.unmatched == 1 && i >= 2 && start > 0 &&
                words[i - 2] == script[start - 1].word && words[i - 1] != word &&
                words[i - 1] != script[start - 1].word
            if dropped || substituted { return start + 2 }
        }

        // Require a stronger phrase to skip an entire line.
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

    private static let articles: Set<String> = ["a", "an", "the"]
    private static let numbers = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
                                  "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen",
                                  "eighteen", "nineteen", "twenty"]
    private static let ordinals = ["1st": "first", "2nd": "second", "3rd": "third", "4th": "fourth",
                                   "5th": "fifth", "6th": "sixth", "7th": "seventh", "8th": "eighth",
                                   "9th": "ninth", "10th": "tenth"]

    private static func oneEditApart(_ a: String, _ b: String) -> Bool {
        guard abs(a.count - b.count) <= 1, max(a.count, b.count) <= 40 else { return false }
        let prefix = zip(a, b).prefix { $0 == $1 }.count
        let suffix = zip(a.reversed(), b.reversed()).prefix { $0 == $1 }.count
        return prefix + suffix >= max(a.count, b.count) - 1
    }

    private static func normalized(_ word: String, english: Bool) -> String {
        let token = word.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
        guard english, token.first?.isNumber == true else { return token }
        if let number = Int(token), numbers.indices.contains(number), String(number) == token {
            return numbers[number]
        }
        return ordinals[token] ?? token
    }
}
