import Foundation

@main final class SlideTests: SlideEngineDelegate {
    var levels: [EdgeAction: Double] = [:]
    var commands: [MediaCommand] = []
    var begins: [EdgeAction] = []
    var ends: [EdgeAction] = []
    func slideEngine(_ engine: SlideEngine, didBeginSlide target: EdgeAction) { begins.append(target) }
    func slideEngine(_ engine: SlideEngine, didEndSlide target: EdgeAction, level: Double) { ends.append(target) }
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
        checkContactChanges()
    }

    static func checkContactChanges() {
        let engine = SlideEngine()
        let recorder = SlideTests()
        engine.delegate = recorder
        var config = EngineConfiguration()
        engine.configuration = { config }
        engine.modifiers = { [] }
        var time = 0.0
        func send(_ contacts: [TouchContact], keys: ModifierState = []) {
            time += 0.01
            engine.process(TouchFrame(timestamp: time, contacts: contacts), keys: keys)
        }
        func finger(_ x: Double, _ y: Double, id: Int32 = 1) -> TouchContact {
            TouchContact(id: id, x: x, y: y, isTouching: true)
        }
        let keyPairs: [(ModifierRequirement, ModifierState)] = [
            (.fn, .fn), (.option, .option), (.control, .control), (.shift, .shift), (.command, .command)
        ]
        for (choice, keys) in keyPairs {
            config.requireModifier = choice
            recorder.levels = [:]
            send([finger(0.95, 0.3)])
            send([finger(0.95, 0.4)])
            precondition(recorder.levels.isEmpty)
            send([finger(0.95, 0.5)], keys: keys)
            precondition(recorder.levels.isEmpty)
            send([finger(0.95, 0.6)], keys: keys)
            precondition(recorder.levels[.volume] == 0.625)
            send([finger(0.95, 0.8)])
            precondition(!engine.isTrackingSlide && recorder.levels[.volume] == 0.625)
            send([])
        }

        config.requireModifier = .none
        config.edgeWidth = 0.12
        config.bottomQuarterOnly = true
        config.sensitivity = 0.7
        config.preciseSliding = true
        config.flipVerticalEdges = true
        recorder.begins = []
        recorder.ends = []
        send([finger(0.05, 0.06)])
        send([finger(0.07, 0.062)]) // Tiny sideways movement before sliding up.
        send([finger(0.07, 0.11)])
        precondition(recorder.levels[.brightness] == 0.3125 && recorder.commands.isEmpty)
        send([])
        send([finger(0.06, 0.06)])
        precondition(recorder.levels[.brightness] == 0.5 && recorder.begins == [.brightness])
        send([])
        send([finger(0.94, 0.15, id: 2)]) // New finger during the dropout window.
        precondition(recorder.ends == [.brightness] && !engine.isTrackingSlide)
        send([finger(0.94, 0.20, id: 2)])
        precondition(recorder.begins == [.brightness, .volume] && recorder.levels[.volume] == 0.3125)
        send([finger(0.94, 0.20, id: 2), finger(0.06, 0.14)])
        send([finger(0.06, 0.14)])
        send([finger(0.06, 0.21)])
        precondition(!engine.isTrackingSlide && recorder.ends == recorder.begins)
        send([])
        send([finger(0.94, 0.20)])
        send([finger(0.94, 0.15)])
        precondition(engine.isTrackingSlide && recorder.levels[.volume] == 0.6875)
        engine.reset()
        precondition(!engine.isTrackingSlide)
        print("Late key, release, fine steps, corner, contact recovery and multi-touch checks passed")
    }
}
