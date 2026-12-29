// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

// The test windows of Scripts/compare, and its eyes: it answers one JSON line per request over the
// harness' socket, with what the window server and macOS say, and exits when the socket closes.

import AppKit

final class TestWindow: NSWindow {
    var smallest = NSSize.zero

    // Refuses like a real app: the window stays bigger than asked and nothing announces a minimum.
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        var frame = frameRect
        if frame.width < smallest.width {
            frame.size.width = smallest.width
        }
        if frame.height < smallest.height {
            frame.origin.y = frame.maxY - smallest.height
            frame.size.height = smallest.height
        }
        super.setFrame(frame, display: flag)
    }
}

@MainActor
func makeWindow(title: String, smallest: NSSize) -> TestWindow {
    let window = TestWindow(
        contentRect: NSRect(x: 200, y: 200, width: 600, height: 400),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered,
        defer: false
    )
    window.title = title
    window.isReleasedWhenClosed = false
    window.animationBehavior = .none
    window.smallest = smallest
    if smallest != .zero {
        window.setFrame(window.frame, display: false)
    }
    return window
}

func windowList(_ options: CGWindowListOption) -> [[String: Any]] {
    CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
}

func number(_ info: [String: Any]) -> Int {
    info[kCGWindowNumber as String] as? Int ?? 0
}

func frame(_ info: [String: Any]) -> [Double] {
    guard let value = info[kCGWindowBounds as String] as? NSDictionary,
          let rect = CGRect(dictionaryRepresentation: value)
    else { return [] }
    return [rect.minX, rect.minY, rect.width, rect.height].map(Double.init)
}

func idleSeconds() -> Double {
    guard let any = CGEventType(rawValue: ~0) else { return 0 }
    return CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: any)
}

@MainActor
func displays() -> [[String: Any]] {
    let top = NSScreen.screens.first?.frame.maxY ?? 0
    return NSScreen.screens.compactMap { screen in
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let id = screen.deviceDescription[key] as? CGDirectDisplayID else { return nil }
        let uuid = CGDisplayCreateUUIDFromDisplayID(id)
            .map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
        let bounds = CGDisplayBounds(id)
        let visible = screen.visibleFrame
        return [
            "uuid": uuid ?? "",
            "name": screen.localizedName,
            "main": id == CGMainDisplayID(),
            "frame": [bounds.minX, bounds.minY, bounds.width, bounds.height].map(Double.init),
            "scale": Double(screen.backingScaleFactor),
            "visible": [visible.minX, top - visible.maxY, visible.width, visible.height].map(Double.init)
        ]
    }
}

@MainActor
final class Orders: NSObject, NSApplicationDelegate {
    private var windows: [String: TestWindow] = [:]
    private var banner: NSPanel?
    private let socket: FileHandle

    init(socket: FileHandle) {
        self.socket = socket
    }

    func perform(_ line: Data) {
        let request = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] ?? [:]
        let title = request["title"] as? String ?? ""
        var answer: [String: Any] = [:]
        switch request["do"] as? String {
        case "open":
            let size = NSSize(width: request["width"] as? Double ?? 0, height: request["height"] as? Double ?? 0)
            let window = makeWindow(title: title, smallest: size)
            windows[title] = window
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        case "close":
            windows.removeValue(forKey: title)?.close()
        case "clear":
            windows.values.forEach { $0.close() }
            windows.removeAll()
        case "state":
            answer = state()
        case "displays":
            answer["displays"] = displays()
        case "all":
            answer["windows"] = otherWindows()
        case "banner":
            show(request["text"] as? String ?? "")
        default:
            answer["error"] = "unknown request"
        }
        guard var reply = try? JSONSerialization.data(withJSONObject: answer) else { return }
        reply.append(0x0A)
        try? socket.write(contentsOf: reply)
    }

    private func state() -> [String: Any] {
        let titles = Dictionary(uniqueKeysWithValues: windows.map { ($0.value.windowNumber, $0.key) })
        var frames: [String: [Double]] = [:]
        for info in windowList(.optionAll) {
            guard let title = titles[number(info)] else { continue }
            frames[title] = frame(info)
        }
        return [
            "windows": frames,
            "order": windowList(.optionOnScreenOnly).compactMap { titles[number($0)] },
            "key": NSApp.keyWindow.flatMap { titles[$0.windowNumber] } ?? "",
            "active": NSApp.isActive,
            "pid": Int(getpid()),
            "idle": idleSeconds()
        ]
    }

    private func otherWindows() -> [[String: Any]] {
        windowList([.optionOnScreenOnly, .excludeDesktopElements]).compactMap { info in
            let pid = info[kCGWindowOwnerPID as String] as? Int ?? 0
            guard info[kCGWindowLayer as String] as? Int == 0, pid != Int(getpid()) else { return nil }
            return [
                "number": number(info),
                "app": info[kCGWindowOwnerName as String] as? String ?? "",
                "frame": frame(info)
            ]
        }
    }

    // Above the status level, so neither app takes it for a window to manage.
    private func show(_ text: String) {
        banner?.close()
        banner = nil
        guard !text.isEmpty, let screen = NSScreen.screens.first else { return }
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: 15)
        label.textColor = .white
        label.sizeToFit()
        let size = NSSize(width: label.frame.width + 32, height: label.frame.height + 12)
        let origin = NSPoint(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height)
        let panel = NSPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
        panel.backgroundColor = .systemRed
        panel.isReleasedWhenClosed = false
        label.setFrameOrigin(NSPoint(x: 16, y: 6))
        panel.contentView?.addSubview(label)
        panel.orderFrontRegardless()
        banner = panel
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        return false
    }
}

func connect(to path: String) -> FileHandle? {
    let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    guard descriptor >= 0, bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
    let length = socklen_t(MemoryLayout<sockaddr_un>.size)
    let result = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(descriptor, $0, length) }
    }
    return result == 0 ? FileHandle(fileDescriptor: descriptor, closeOnDealloc: true) : nil
}

// Proves the parts that need no window on screen. None is ever ordered in.
@MainActor
func selfTest() {
    NSApplication.shared.setActivationPolicy(.prohibited)
    let smallest = NSSize(width: 500, height: 700)
    let asked = NSSize(width: 300, height: 200)
    var results: [String: [Double]] = [:]
    func check(_ name: String, _ resize: (TestWindow) -> Void) {
        let window = makeWindow(title: name, smallest: smallest)
        window.setFrame(NSRect(x: 100, y: 100, width: 800, height: 900), display: false)
        resize(window)
        results[name] = [window.frame.width, window.frame.height, window.frame.maxY].map(Double.init)
    }
    check("setFrame") { $0.setFrame(NSRect(x: 100, y: 800, width: asked.width, height: asked.height), display: true) }
    check("animated") {
        $0.setFrame(NSRect(x: 100, y: 800, width: asked.width, height: asked.height), display: true, animate: false)
    }
    check("contentSize") { $0.setContentSize(asked) }
    check("accessibilityFrame") {
        $0.setAccessibilityFrame(NSRect(x: 100, y: 800, width: asked.width, height: asked.height))
    }
    let report: [String: Any] = [
        "refused": results,
        "displays": displays(),
        "idle": idleSeconds(),
        "windows": windowList(.optionOnScreenOnly).count
    ]
    if let data = try? JSONSerialization.data(withJSONObject: report, options: .sortedKeys) {
        FileHandle.standardOutput.write(data)
    }
}

let arguments = CommandLine.arguments
if arguments.contains("--self-test") {
    selfTest()
    exit(0)
}

guard let flag = arguments.firstIndex(of: "--connect"), flag + 1 < arguments.count,
      let channel = connect(to: arguments[flag + 1])
else { exit(64) }

// --quiet leaves no trace on screen, for testing the protocol.
let application = NSApplication.shared
application.setActivationPolicy(arguments.contains("--quiet") ? .prohibited : .regular)
let orders = Orders(socket: channel)
application.delegate = orders
Thread.detachNewThread {
    var pending = Data()
    while case let chunk = channel.availableData, !chunk.isEmpty {
        pending.append(chunk)
        while let end = pending.firstIndex(of: 0x0A) {
            let line = Data(pending[..<end])
            pending = Data(pending[pending.index(after: end)...])
            DispatchQueue.main.sync { MainActor.assumeIsolated { orders.perform(line) } }
        }
    }
    exit(0)
}

application.run()
