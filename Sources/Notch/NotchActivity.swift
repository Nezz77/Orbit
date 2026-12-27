import AppKit
import IOKit.ps
import Observation

struct ClipboardClip: Identifiable {
    let id = UUID()
    let text: String
}

struct ShelfItem: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    var name: String { url.lastPathComponent }
}

@MainActor @Observable
final class NotchActivity {
    private(set) var batteryLevel: Int?
    private(set) var onPower = false
    private(set) var availableStorage: Int64?
    private(set) var cpuUsage: Double?
    private(set) var memoryUsage: Double?
    private(set) var remainingSeconds = 0
    private(set) var clips: [ClipboardClip] = []
    private(set) var shelfItems: [ShelfItem] = []
    var pickedColorHex: String?
    var quickNote: String = UserDefaults.standard.string(forKey: "notch.quickNote") ?? "" {
        didSet { UserDefaults.standard.set(quickNote, forKey: "notch.quickNote") }
    }
    var capturesClipboard = false {
        didSet {
            pasteboardChange = NSPasteboard.general.changeCount
            if !capturesClipboard { clips.removeAll() }
        }
    }
    var clipboardLimit = UserDefaults.standard.object(forKey: "notch.clipboardLimit") as? Int ?? 15 {
        didSet {
            UserDefaults.standard.set(clipboardLimit, forKey: "notch.clipboardLimit")
            if clips.count > clipboardLimit { clips.removeLast(clips.count - clipboardLimit) }
        }
    }
    var timerSoundEnabled = UserDefaults.standard.object(forKey: "notch.timerSound") as? Bool ?? true {
        didSet { UserDefaults.standard.set(timerSoundEnabled, forKey: "notch.timerSound") }
    }

    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var timerEnd: Date?
    @ObservationIgnored private var pasteboardChange = 0
    @ObservationIgnored private var lastSystemRead = Date.distantPast
    @ObservationIgnored private var cpuTicks: host_cpu_load_info?

    var batteryText: String { batteryLevel.map { "\($0)%" } ?? "No battery" }
    var batterySymbol: String {
        if onPower, batteryLevel != nil { return "battery.100percent.bolt" }
        switch batteryLevel ?? 100 {
        case 0..<12: return "battery.0percent"
        case 12..<38: return "battery.25percent"
        case 38..<63: return "battery.50percent"
        case 63..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
    var storageText: String { availableStorage.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "Unavailable" }
    var cpuText: String { cpuUsage.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "—" }
    var memoryText: String { memoryUsage.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "—" }
    var timerText: String {
        String(format: "%02d:%02d", remainingSeconds / 60, remainingSeconds % 60)
    }
    var timerRunning: Bool { remainingSeconds > 0 }

    func start() {
        guard ticker == nil else { return }
        sampleSystem()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.15
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    func stop() {
        ticker?.invalidate()
        ticker = nil
    }

    func startTimer(minutes: Int) {
        guard minutes > 0 else { return }
        remainingSeconds = minutes * 60
        timerEnd = Date().addingTimeInterval(Double(remainingSeconds))
    }

    func stopTimer() {
        timerEnd = nil
        remainingSeconds = 0
    }

    func copy(_ clip: ClipboardClip) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(clip.text, forType: .string)
        pasteboardChange = board.changeCount
    }

    func clearClipboardHistory() {
        clips.removeAll()
    }

    func addShelfURL(_ url: URL) {
        guard !shelfItems.contains(where: { $0.url == url }) else { return }
        shelfItems.insert(ShelfItem(url: url), at: 0)
    }

    func removeShelfItem(_ item: ShelfItem) {
        shelfItems.removeAll { $0.id == item.id }
    }

    func clearShelf() {
        shelfItems.removeAll()
    }

    func pickScreenColor() {
        NSColorSampler().show { [weak self] selected in
            guard let self, let srgb = selected?.usingColorSpace(.sRGB) else { return }
            let r = Int((srgb.redComponent * 255).rounded())
            let g = Int((srgb.greenComponent * 255).rounded())
            let b = Int((srgb.blueComponent * 255).rounded())
            let hex = String(format: "#%02X%02X%02X", r, g, b)
            Task { @MainActor in
                self.pickedColorHex = hex
                let board = NSPasteboard.general
                board.clearContents()
                board.setString(hex, forType: .string)
            }
        }
    }

    private func tick() {
        let now = Date()
        if let timerEnd {
            remainingSeconds = max(0, Int(ceil(timerEnd.timeIntervalSince(now))))
            if remainingSeconds == 0 {
                self.timerEnd = nil
                if timerSoundEnabled { NSSound.beep() }
            }
        }
        if now.timeIntervalSince(lastSystemRead) >= 5 { sampleSystem() }
        if capturesClipboard { sampleClipboard() }
    }

    private func sampleSystem() {
        lastSystemRead = Date()
        let values = try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(
            forKeys: [.volumeAvailableCapacityKey]
        )
        availableStorage = values?.volumeAvailableCapacity.map(Int64.init)
        sampleBattery()
        sampleCPU()
        sampleMemory()
    }

    private func sampleMemory() {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let pageSize = Double(vm_kernel_page_size)
        let used = Double(stats.active_count + stats.wire_count + stats.compressor_page_count) * pageSize
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        if total > 0 { memoryUsage = min(1, max(0, used / total)) }
    }

    private func sampleBattery() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in list {
            guard let values = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  let current = values[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = values[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            batteryLevel = min(100, max(0, Int((Double(current) / Double(maximum) * 100).rounded())))
            onPower = (values[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            return
        }
        batteryLevel = nil
        onPower = false
    }

    private func sampleCPU() {
        var next = host_cpu_load_info()
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var size = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &next) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &size)
            }
        }
        guard result == KERN_SUCCESS else { return }
        defer { cpuTicks = next }
        guard let previous = cpuTicks else { return }
        let a = next.cpu_ticks, b = previous.cpu_ticks
        let user = Double(a.0 &- b.0)
        let system = Double(a.1 &- b.1)
        let idle = Double(a.2 &- b.2)
        let nice = Double(a.3 &- b.3)
        let total = user + system + idle + nice
        if total > 0 { cpuUsage = (user + system + nice) / total }
    }

    private func sampleClipboard() {
        let board = NSPasteboard.general
        guard pasteboardChange != board.changeCount else { return }
        pasteboardChange = board.changeCount

        let ignoredTypes: Set<String> = [
            "org.nspasteboard.ConcealedType",
            "org.nspasteboard.TransientType",
            "org.nspasteboard.AutoGeneratedType"
        ]
        guard (board.types ?? []).allSatisfy({ !ignoredTypes.contains($0.rawValue) }),
              let text = board.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf8.count <= 100_000 else { return }

        clips.removeAll { $0.text == text }
        clips.insert(ClipboardClip(text: text), at: 0)
        if clips.count > clipboardLimit { clips.removeLast(clips.count - clipboardLimit) }
    }
}
