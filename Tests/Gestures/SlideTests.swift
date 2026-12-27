import Foundation

@main final class SlideTests: SlideEngineDelegate {
    var levels: [EdgeAction: Double] = [:]
    var commands: [MediaCommand] = []
    func slideEngine(_ engine: SlideEngine, didBeginSlide target: EdgeAction) {}
    func slideEngine(_ engine: SlideEngine, didEndSlide target: EdgeAction, level: Double) {}
    func slideEngine(_ engine: SlideEngine, didTick target: EdgeAction, level: Double) {}
    func slideEngine(_ engine: SlideEngine, didUpdateSlide target: EdgeAction, level: Double) { levels[target] = level }
    func slideEngine(_ engine: SlideEngine, didRecognize command: MediaCommand) { commands.append(command) }

    static func main() {
        let engine = SlideEngine()
        let recorder = SlideTests()
        engine.delegate = recorder
        var config = EngineConfiguration()
        config.bottomQuarterOnly = true
        config.mediaStripEnabled = false
        engine.configuration = { config }
        engine.modifiers = { [] }
        var time = 0.0
        func stroke(_ x: Double, _ y: Double, _ dx: Double, _ dy: Double) {
            recorder.levels = [:]
            recorder.commands = []
            for step in 0...5 {
                time += 0.01
                let t = Double(step) / 5
                let point = TouchContact(id: 1, x: x + t * dx, y: y + t * dy, isTouching: true)
                engine.process(TouchFrame(timestamp: time, contacts: [point]))
            }
            time += 0.15
            engine.process(TouchFrame(timestamp: time, contacts: []))
        }
        for media in [false, true] {
            config.mediaStripEnabled = media
            stroke(0.10, 0.05, 0, 0.14)
            precondition(recorder.levels[.brightness]! > 0.5 && recorder.commands.isEmpty)
            stroke(0.90, 0.05, 0, 0.14)
            precondition(recorder.levels[.volume]! > 0.5)
            stroke(0.90, 0.05, -0.3, 0)
            precondition(recorder.levels.isEmpty && recorder.commands == (media ? [.next] : []))
        }
        config.mediaStripReverse = true
        stroke(0.10, 0.05, 0.3, 0)
        precondition(recorder.commands == [.next])
        config.leftEdge = .volume
        config.rightEdge = .brightness
        config.flipVerticalEdges = true
        stroke(0.10, 0.05, 0, 0.12)
        precondition(recorder.levels[.volume]! < 0.5)
        stroke(0.92, 0.95, 0, -0.2)
        precondition(recorder.levels.isEmpty)
        stroke(0.10, 0.45, 0, 0.2)
        precondition(recorder.levels.isEmpty)
        config.bottomQuarterOnly = false
        config.requireModifier = .option
        stroke(0.10, 0.45, 0, 0.2)
        precondition(recorder.levels.isEmpty)
        engine.modifiers = { .option }
        stroke(0.10, 0.45, 0, 0.2)
        precondition(recorder.levels[.volume]! < 0.5)
        config.tapToPlayEnabled = true
        stroke(0.5, 0.04, 0, 0)
        stroke(0.5, 0.04, 0, 0)
        precondition(recorder.commands == [.playPause])
        stroke(0.95, 0.95, 0, 0)
        stroke(0.95, 0.95, 0, 0)
        precondition(recorder.commands == [.mute])
        print("Trackpad slide, activation, media and tap checks passed")
    }
}
