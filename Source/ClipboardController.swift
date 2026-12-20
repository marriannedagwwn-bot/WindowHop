import AppKit
import SwiftUI
import Carbon

private final class ClipboardPanel: NSPanel {
    var searching = false
    var command: ((ClipboardKeys.Key) -> Void)?
    override var canBecomeKey: Bool { searching }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        // The input method owns arrows, Return and Escape while composing text.
        if searching, event.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true {
            let flags = event.modifierFlags.intersection([.option, .command, .shift, .control])
            if let key = ClipboardKeys.Key.allCases.first(where: {
                $0 != .toggle && $0 != .search && Int(event.keyCode) == $0.binding.0 &&
                    flags == ($0 == .copy ? [.option] : [])
            }) {
                command?(key)
                return
            }
        }
        super.sendEvent(event)
    }
}

private final class ClipboardHost: NSHostingView<ClipboardView> {
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct PasteTarget {
    let pid: pid_t
    let window: AXUIElement?
    private static func focusedWindow(_ pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    init?() {
        guard AppPermissions.accessibility,
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid() else { return nil }
        self.pid = pid
        window = Self.focusedWindow(pid)
    }

    func paste() {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, AppPermissions.accessibility else { return }
        if let window {
            guard let current = Self.focusedWindow(pid), CFEqual(window, current) else { return }
        }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(pid)
        up.postToPid(pid)
    }
}

final class ClipboardController {
    private let history: ClipboardHistory
    private let model = ClipboardViewModel()
    private let preferences: AppPreferences
    private let keys = ClipboardKeys()
    private let animator = ChooserPresentationAnimator()
    private var panel: ClipboardPanel?
    private var monitors: [Any] = []
    private var target: PasteTarget?
    private var revision = 0
    var onToggle: (() -> Void)?
    var isVisible: Bool { panel?.isVisible == true }
    var shortcutAvailable: Bool { keys.available }

    init(preferences: AppPreferences, history: ClipboardHistory = ClipboardHistory()) {
        self.preferences = preferences
        self.history = history
        keys.action = { [weak self] in self?.handle($0) }
        history.onChange = { [weak self] in self?.refresh() }
        model.onSelect = { [weak self] in self?.choose($0, copyOnly: $1) }
        model.onRemove = { [weak self] in self?.history.remove($0) }
        model.onClear = { [weak self] in self?.history.clear() }
        model.onClose = { [weak self] in self?.hide() }
        model.onSearch = { [weak self] in self?.handle(.search) }
        model.onQuery = { [weak self] query in
            guard let self, self.isVisible else { return }
            self.model.query = query
            self.model.refresh(self.history.entries, reset: true)
        }
        model.onCategory = { [weak self] category in
            guard let self, self.isVisible else { return }
            self.model.category = category
            self.model.refresh(self.history.entries, reset: true)
        }
    }

    func configure() {
        hide()
        history.configure(enabled: preferences.clipboardEnabled, lifetime: preferences.clipboardLifetime)
        keys.update(enabled: preferences.clipboardEnabled, browsing: false)
    }

    private func refresh() {
        guard isVisible else { return }
        model.refresh(history.entries)
    }

    func show(on screen: NSScreen?) {
        guard !isVisible, history.isRecording, let frame = (screen ?? NSScreen.main)?.visibleFrame else { return }
        revision += 1
        history.poll()
        target = preferences.clipboardPaste ? PasteTarget() : nil
        model.directPaste = target != nil
        model.message = ""
        model.category = .all
        model.lifetimeLabel = Self.lifetimeText(preferences.clipboardLifetime)
        model.refresh(history.entries, reset: true)
        let width = min(740, frame.width - 32), height = min(490, frame.height - 40)
        let rect = NSRect(x: round(frame.midX - width / 2), y: round(frame.minY + (frame.height - height) * 0.58),
                          width: width, height: height)
        let window = ClipboardPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                                    backing: .buffered, defer: false)
        window.title = "跃窗 · 剪贴板历史"
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.acceptsMouseMovedEvents = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.command = { [weak self] in self?.handle($0) }
        switch preferences.appearanceTheme {
        case "dark": window.appearance = NSAppearance(named: .darkAqua)
        case "light": window.appearance = NSAppearance(named: .aqua)
        default: break
        }
        let surface = ChooserSurfaceView(frame: NSRect(origin: .zero, size: rect.size))
        surface.cornerRadius = 24
        let material = NSVisualEffectView(frame: surface.bounds)
        material.material = .popover
        material.blendingMode = .behindWindow
        material.state = .active
        let host = ClipboardHost(rootView: ClipboardView(model: model))
        host.sizingOptions = []
        host.frame = surface.bounds
        host.autoresizingMask = [.width, .height]
        material.addSubview(host)
        surface.addSubview(material)
        surface.materialView = material
        window.contentView = surface
        panel = window
        keys.update(enabled: true, browsing: true)
        model.navigationReady = keys.hasNavigation
        animator.prepare(window)
        window.orderFrontRegardless()
        animator.start()
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in self?.hide() }) {
            monitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self, weak window] event in
            if event.window !== window { self?.hide() }
            return event
        }) { monitors.append(monitor) }
    }

    func hide() {
        revision += 1
        guard let window = panel else { return }
        panel = nil
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
        keys.update(enabled: history.isRecording, browsing: false)
        animator.cancel()
        window.orderOut(nil)
        window.contentView = nil
        target = nil
        model.searching = false
        model.query = ""
        model.refresh([], reset: true)
    }

    func moveIfBrowsing(_ delta: Int) -> Bool {
        guard isVisible, !model.searching else { return false }
        model.move(delta)
        return true
    }

    private func handle(_ key: ClipboardKeys.Key) {
        if key == .toggle { onToggle?(); return }
        guard let panel else { return }
        switch key {
        case .toggle: break
        case .previous: model.move(-1)
        case .next: model.move(1)
        case .cancel: hide()
        case .confirm, .keypadEnter, .copy:
            if let entry = model.results.first(where: { $0.id == model.selected }) {
                choose(entry, copyOnly: key == .copy)
            }
        case .search:
            guard !model.searching else { return }
            keys.update(enabled: true, browsing: false)
            panel.searching = true
            panel.makeKey()
            model.searching = true
        }
    }

    private func choose(_ entry: ClipboardEntry, copyOnly: Bool) {
        let destination = copyOnly ? nil : target
        guard let stamp = history.restore(entry) else {
            model.message = "复制失败，请重试"
            return
        }
        hide()
        guard let destination else { return }
        let token = revision
        // Let the field editor return input focus before posting to the original PID.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
            guard let self, token == self.revision, self.history.isCurrent(stamp) else { return }
            destination.paste()
        }
    }

    private static func lifetimeText(_ seconds: TimeInterval) -> String {
        if seconds <= 1800 { return "仅内存 · 30 分钟" }
        if seconds <= 8 * 3600 { return "仅内存 · 8 小时" }
        return "仅内存 · 7 天"
    }
}
