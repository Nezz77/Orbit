import Foundation

@main
struct VoiceMatcherTests {
    static func main() {
        func matcher(_ text: String) -> VoiceScriptMatcher {
            VoiceScriptMatcher(words: text.split(separator: " ").map(String.init))
        }

        var script = matcher("[look up] Hello, café! [pause] Welcome to the show.")
        precondition(script.nextWord == 2)
        script.consume("hello cafe")
        precondition(script.nextWord == 5)
        script.consume("Hello, café welcome to the show!")
        precondition(script.nextWord == 9)

        let names = matcher("[Camera cue] Orbit uses SwiftUI. Orbit.")
        precondition(names.vocabulary == ["Orbit", "SwiftUI"])
        var stutter = matcher("go go go home")
        stutter.consume("go go")
        stutter.consume("go")
        stutter.consume("go go")
        precondition(stutter.nextWord == 2)
        stutter.consume("go go go home")
        precondition(stutter.nextWord == 4)

        var repeated = matcher("We go now and we go now again")
        repeated.consume("we go now")
        repeated.consume("we go now we go now")
        precondition(repeated.nextWord == 3)
        repeated.consume("we go now we go now and we go now")
        precondition(repeated.nextWord == 7)

        var omission = matcher("begin the old section that we can skip entirely before the bright new chapter starts")
        omission.consume("begin")
        omission.consume("begin the")
        omission.consume("begin the bright")
        precondition(omission.nextWord == 2)
        omission.consume("begin the bright new")
        precondition(omission.nextWord == 2)
        omission.consume("begin the bright new chapter")
        precondition(omission.nextWord == 14)
        omission.consume("begin the bright new chapter starts")
        precondition(omission.nextWord == 15)

        var revised = matcher("one two three four five six")
        revised.consume("one too tree")
        precondition(revised.nextWord == 1)
        revised.consume("one two three")
        precondition(revised.nextWord == 3)
        revised.consume("one too")
        precondition(revised.nextWord == 3)
        revised.consume("one two three four")
        precondition(revised.nextWord == 4)
        revised.consume("one two three four")
        precondition(revised.nextWord == 4)
        revised.reset(at: 1, newTranscript: false)
        revised.consume("one two three four")
        precondition(revised.nextWord == 1)
        revised.consume("one two three four two")
        precondition(revised.nextWord == 2)
        revised.reset(at: 2)
        revised.consume("three four five")
        precondition(revised.nextWord == 5)

        var nearby = matcher("we need the missing blue umbrella today")
        nearby.consume("we need blue")
        precondition(nearby.nextWord == 2)
        nearby.consume("we need blue umbrella")
        precondition(nearby.nextWord == 6)

        var compound = matcher("Sunrise over the sea shore")
        compound.consume("sun rise over the seashore")
        precondition(compound.nextWord == 5)
        var noise = matcher("Now we have the results here")
        noise.consume("did you check the door")
        precondition(noise.nextWord == 0 && noise.needsHelp)
        noise.consume("did you check the door now we")
        precondition(noise.nextWord == 2 && !noise.needsHelp)
        print("Voice matcher checks passed")
    }
}
