import CoreGraphics
import Foundation

/// A snapshot of everything the gesture engine needs for one frame.
public struct EngineConfiguration: Equatable, Sendable {
    public var leftEdge: EdgeAction = .brightness
    public var rightEdge: EdgeAction = .volume
    public var edgeWidth: Double = 0.18
    public var bottomQuarterOnly: Bool = false
    public var sensitivity: Double = 1.0
    public var currentBrightness: Double = 0.5
    public var currentVolume: Double = 0.5
    public var mediaStripEnabled: Bool = true
    public var mediaStripReverse: Bool = false
    public var quickMuteEnabled: Bool = true
    public var tapToPlayEnabled: Bool = false
    public var requireModifier: ModifierRequirement = .none
    public var fineControlWithModifiers: Bool = true
    public var preciseSliding: Bool = false
    public var flipVerticalEdges: Bool = false

    public init() {}
}

/// Things the engine can ask the app to do.
public enum MediaCommand: Sendable, Equatable {
    case playPause
    case next
    case previous
    case mute
}

public protocol SlideEngineDelegate: AnyObject {
    func slideEngine(_ engine: SlideEngine, didBeginSlide target: EdgeAction)
    func slideEngine(_ engine: SlideEngine, didUpdateSlide target: EdgeAction, level: Double)
    func slideEngine(_ engine: SlideEngine, didEndSlide target: EdgeAction, level: Double)
    /// Fired once every time the level crosses a haptic step.
    func slideEngine(_ engine: SlideEngine, didTick target: EdgeAction, level: Double)
    func slideEngine(_ engine: SlideEngine, didRecognize command: MediaCommand)
}

/// Turns raw contact frames into edge-slide gestures.
///
/// The engine is deliberately free of AppKit: it is fed `TouchFrame`s and
/// emits semantic events, which makes the messy part unit-testable.
public final class SlideEngine {
    public weak var delegate: SlideEngineDelegate?

    /// Live configuration (levels are read when a slide begins).
    public var configuration: () -> EngineConfiguration = { EngineConfiguration() }
    /// Live modifier state, used for the "require modifier" and fine-control options.
    public var modifiers: () -> ModifierState = { .current }

    private enum Kind {
        case slider(target: EdgeAction, edge: Edge, startLevel: Double)
        case media
        case overlap(Edge)
        case corner
        case waitingForKey
        case ignored
    }

    private struct Gesture {
        let contactID: Int32
        var kind: Kind
        let startX: Double
        let startY: Double
        let startTime: TimeInterval
        var lastX: Double
        var lastY: Double
        var lastSeen: TimeInterval
        var moved: Bool
        var emittedLevel: Double
        var lastStep: Int
        var consumed: Bool
        var lostFrames: Int
    }

    private var gesture: Gesture?
    private var waitingForLift = false
    private var lastCornerTap: TimeInterval = -10
    private var lastMediaTap: TimeInterval = -10

    public init() {}

    /// True while a finger is being tracked (used to keep the cursor frozen).
    public var isTrackingSlide: Bool {
        guard let gesture else { return false }
        if case .slider = gesture.kind { return gesture.moved }
        return false
    }

    // MARK: - Frame processing

    public func process(_ frame: TouchFrame, keys: ModifierState? = nil) {
        let active = frame.activeContacts
        if active.count > 1 {
            // Do not turn the last finger of a system scroll or pinch into a new slide.
            reset()
            waitingForLift = true
            return
        }
        if waitingForLift {
            if active.isEmpty { waitingForLift = false }
            return
        }
        let config = configuration()
        guard let contact = active.first else {
            guard var current = gesture else { return }
            current.lostFrames += 1
            // A slide can survive brief gaps in the contact stream.
            if !current.moved || current.lostFrames > 5 || frame.timestamp - current.lastSeen > 0.12 {
                finish(current, at: frame.timestamp, config: config)
                gesture = nil
            } else {
                gesture = current
            }
            return
        }

        let state = keys ?? modifiers()
        let held = config.requireModifier.isSatisfied(by: state)
        guard var current = gesture, current.contactID == contact.id else {
            // A second stroke can arrive before the first one's release timeout.
            if let previous = gesture { cancel(previous) }
            begin(contact, now: frame.timestamp, config: config, held: held)
            return
        }
        if case .waitingForKey = current.kind {
            // If the finger landed first, start at the position where the key went down.
            if held { begin(contact, now: frame.timestamp, config: config, held: true) }
            return
        }
        if case .ignored = current.kind { return }
        guard held else {
            reset()
            waitingForLift = true
            return
        }

        current.lostFrames = 0
        current.lastX = contact.x
        current.lastY = contact.y
        current.lastSeen = frame.timestamp
        let fine = config.preciseSliding || (config.fineControlWithModifiers && state.contains([.shift, .option]))
        update(&current, point: CGPoint(x: contact.x, y: contact.y), config: config, steps: fine ? 64 : 16)
        gesture = current
    }

    /// Drops any in-flight gesture (e.g. the app was disabled).
    public func reset() {
        if let current = gesture { cancel(current) }
        gesture = nil
        waitingForLift = false
        lastCornerTap = -10
        lastMediaTap = -10
    }

    // MARK: - Gesture lifecycle

    private func begin(_ contact: TouchContact, now: TimeInterval, config: EngineConfiguration, held: Bool) {
        let point = CGPoint(x: contact.x, y: contact.y)
        let geometry = EdgeGeometry(edgeWidth: config.edgeWidth, bottomQuarterOnly: config.bottomQuarterOnly)
        let side = geometry.side(at: point)
        let bottom = point.y <= geometry.edgeWidth && config.mediaStripEnabled
        let corner = config.quickMuteEnabled && geometry.isQuickMuteCorner(point)
        let kind: Kind
        if side == nil && !bottom && !corner {
            kind = .ignored
        } else if !held {
            kind = .waitingForKey
        } else if corner {
            kind = .corner
        } else if let side {
            kind = bottom ? .overlap(side) : slider(on: side, config: config)
        } else {
            kind = .media
        }
        gesture = Gesture(
            contactID: contact.id, kind: kind, startX: contact.x, startY: contact.y, startTime: now,
            lastX: contact.x, lastY: contact.y, lastSeen: now, moved: false,
            emittedLevel: 0, lastStep: 0, consumed: false, lostFrames: 0
        )
    }

    private func slider(on edge: Edge, config: EngineConfiguration) -> Kind {
        let target = edge == .left ? config.leftEdge : config.rightEdge
        let level = target == .volume ? config.currentVolume : config.currentBrightness
        return .slider(target: target, edge: edge, startLevel: level)
    }

    private func update(_ gesture: inout Gesture, point: CGPoint, config: EngineConfiguration, steps: Double) {
        let dx = point.x - gesture.startX
        let dy = point.y - gesture.startY

        switch gesture.kind {
        case let .overlap(edge):
            // Small sideways motion on touchdown must not steal a vertical slide.
            if abs(dy) > 0.012 && abs(dy) >= abs(dx) {
                gesture.kind = slider(on: edge, config: config)
            } else if abs(dx) > 0.12 {
                gesture.kind = .media
            } else {
                return
            }
        case .corner:
            guard abs(dy) > 0.012, !config.bottomQuarterOnly else { return }
            gesture.kind = slider(on: .right, config: config)
        default:
            break
        }
        if !gesture.moved, case let .slider(_, _, start) = gesture.kind {
            gesture.emittedLevel = (start * steps).rounded() / steps
            gesture.lastStep = Int((start * steps).rounded())
        }

        switch gesture.kind {
        case let .slider(target, edge, startLevel):
            guard gesture.moved || abs(dy) > 0.006 else { return }
            if !gesture.moved {
                gesture.moved = true
                delegate?.slideEngine(self, didBeginSlide: target)
            }

            let geometry = EdgeGeometry(edgeWidth: config.edgeWidth, bottomQuarterOnly: config.bottomQuarterOnly)
            let span = geometry.travelSpan(for: edge)
            let signedDy = config.flipVerticalEdges ? -dy : dy
            let raw = startLevel + (signedDy / span) * config.sensitivity
            let clamped = min(max(raw, 0), 1)

            let snapped = (clamped * steps).rounded() / steps

            if snapped != gesture.emittedLevel {
                gesture.emittedLevel = snapped
                delegate?.slideEngine(self, didUpdateSlide: target, level: snapped)
            }

            let step = Int((snapped * steps).rounded())
            if step != gesture.lastStep {
                gesture.lastStep = step
                delegate?.slideEngine(self, didTick: target, level: snapped)
            }

        case .media:
            guard config.mediaStripEnabled else { return }
            if abs(dx) > 0.02 { gesture.moved = true }
            guard abs(dx) > 0.12, !gesture.consumed else { return }
            gesture.consumed = true
            // Swiping left means "forward" on the media strip.
            var forward = dx < 0
            if config.mediaStripReverse { forward.toggle() }
            delegate?.slideEngine(self, didRecognize: forward ? .next : .previous)

        case .corner, .overlap, .waitingForKey, .ignored:
            break
        }
    }

    private func finish(_ gesture: Gesture, at now: TimeInterval, config: EngineConfiguration) {
        let duration = now - gesture.startTime
        let travel = hypot(gesture.lastX - gesture.startX, gesture.lastY - gesture.startY)
        let isTap = !gesture.moved && duration < 0.4 && travel < 0.03

        switch gesture.kind {
        case let .slider(target, _, _):
            if gesture.moved {
                delegate?.slideEngine(self, didEndSlide: target, level: gesture.emittedLevel)
            }

        case .media, .overlap:
            if isTap, config.tapToPlayEnabled {
                if now - lastMediaTap < 0.45 {
                    lastMediaTap = -10
                    delegate?.slideEngine(self, didRecognize: .playPause)
                } else {
                    lastMediaTap = now
                }
            }

        case .corner:
            if isTap {
                if now - lastCornerTap < 0.45 {
                    lastCornerTap = -10
                    delegate?.slideEngine(self, didRecognize: .mute)
                } else {
                    lastCornerTap = now
                }
            }

        case .waitingForKey, .ignored:
            break
        }
    }

    private func cancel(_ gesture: Gesture) {
        if case let .slider(target, _, _) = gesture.kind, gesture.moved {
            delegate?.slideEngine(self, didEndSlide: target, level: gesture.emittedLevel)
        }
    }
}
