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
        let quarter = EdgeArea(height: 0.25)
        config.geometry = EdgeGeometry(left: quarter, right: quarter)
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
        config.geometry = EdgeGeometry()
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
        checkSavedAreas()

        config = EngineConfiguration()
        config.mediaStripEnabled = false
        config.geometry.left = EdgeArea(width: 0.12, height: 0.60)
        config.geometry.right = EdgeArea(width: 0.28, height: 0.85)
        let geometry = config.geometry
        precondition(geometry.side(at: CGPoint(x: 0.12, y: 0.60)) == .left)
        precondition(geometry.side(at: CGPoint(x: 0.72, y: 0.85)) == .right)
        // A valid start stays active when the slide crosses the top of the area.
        stroke(0.11, 0.55, 0, 0.1125)
        precondition(recorder.levels == [.brightness: 0.75])
        stroke(0.75, 0.8, 0, 0.159375)
        precondition(recorder.levels == [.volume: 0.75])
        for (x, y) in [(0.13, 0.4), (0.05, 0.61), (0.71, 0.50), (0.95, 0.86), (0.5, 0.5)] {
            stroke(x, y, 0, -0.15)
            precondition(recorder.levels.isEmpty && recorder.commands.isEmpty)
        }
        // Quick mute can still be tapped outside the right gesture area.
        stroke(0.95, 0.95, 0, 0)
        stroke(0.95, 0.95, 0, 0)
        precondition(recorder.commands == [.mute])
        config.geometry.right = EdgeArea(width: 0.10, height: 1)
        stroke(0.87, 0.95, 0, -0.2)
        precondition(recorder.levels.isEmpty)
        stroke(0.95, 0.95, 0, -0.1875)
        precondition(recorder.levels == [.volume: 0.25])
        config.leftEdge = .volume
        config.rightEdge = .brightness
        stroke(0.11, 0.55, 0, -0.1125)
        precondition(recorder.levels == [.volume: 0.25])
        config.geometry.left = EdgeArea(width: 0.35, height: 0.10)
        config.mediaStripEnabled = true
        stroke(0.32, 0.04, 0, 0.0375)
        precondition(recorder.levels == [.volume: 1.0] && recorder.commands.isEmpty)
        stroke(0.32, 0.04, -0.2, 0)
        precondition(recorder.commands == [.next] && recorder.levels.isEmpty)
        stroke(0.32, 0.13, 0, 0.15)
        precondition(recorder.levels.isEmpty && recorder.commands.isEmpty)
        print("Independent side boundaries, travel, quick mute, swapped actions and media overlap passed")
    }

    static func checkSavedAreas() {
        let suite = "OrbitAreaTests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let initial = GestureAreas(defaults: defaults)
        precondition(initial.linked && initial.geometry == EdgeGeometry())
        defaults.set(true, forKey: "trackpad.bottomOnly")
        defaults.set(0.22, forKey: "trackpad.edgeWidth")
        var areas = GestureAreas(defaults: defaults)
        precondition(areas.geometry.left == EdgeArea(width: 0.22, height: 0.25))
        precondition(areas.geometry.right == areas.geometry.left)
        let linked = EdgeArea(width: 0.30, height: 0.70)
        areas.setArea(linked, for: .right)
        precondition(areas.geometry.left == linked && areas.geometry.right == linked)
        areas.setLinked(false)
        let separate = EdgeArea(width: 0.10, height: 0.35)
        areas.setArea(separate, for: .left)
        precondition(areas.geometry.left == separate && areas.geometry.right == linked)
        areas.save(to: defaults)
        precondition(GestureAreas(defaults: defaults) == areas)
        for height in [0.25, 0.5, 1.0] {
            areas.setBothHeights(height)
            precondition(areas.geometry.left == EdgeArea(width: 0.10, height: height))
            precondition(areas.geometry.right == EdgeArea(width: 0.30, height: height))
            precondition(!areas.linked && areas.geometry.mediaStripHeight == 0.22)
        }
        areas.setLinked(true)
        precondition(areas.geometry.left == areas.geometry.right)
        areas.mediaStripHeight = 0.13
        precondition(areas.geometry.left == EdgeArea(width: 0.10, height: 1))
        precondition(areas.geometry.mediaStripHeight == 0.13)
        areas.save(to: defaults)
        precondition(GestureAreas(defaults: defaults) == areas)
        precondition(EdgeArea(width: 0, height: 3) == EdgeArea(width: 0.1, height: 1))
        precondition(EdgeArea(width: 0.9, height: -1) == EdgeArea(width: 0.35, height: 0.1))
        precondition(EdgeArea(width: .nan, height: .infinity) == EdgeArea())
        print("Gesture area defaults, migration, persistence, linked editing and presets passed")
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
        let quarter = EdgeArea(width: 0.12, height: 0.25)
        config.geometry = EdgeGeometry(left: quarter, right: quarter, mediaStripHeight: 0.12)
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
