import AppKit
import SwiftUI

@MainActor
final class StatusBarController: NSObject {
    static let autosaveName = "RenvertMenu"

    private var item: NSStatusItem?
    private var panel: MenuPanel?
    private var panelObservers: [NSObjectProtocol] = []
    private var outsideClickMonitor: Any?
    private var localClickMonitor: Any?
    private weak var model: AppModel?
    var onVisibilityChange: ((Bool) -> Void)?
    var isShowingMenu: Bool { panel != nil }

    func install(model: AppModel) {
        self.model = model
        if let item {
            item.isVisible = true
            return
        }
        Self.preferRightSide()
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.autosaveName = Self.autosaveName
        status.behavior = []
        status.isVisible = true
        if let button = status.button {
            button.image = BrandMark.menuImage()
            button.imagePosition = .imageOnly
            button.toolTip = "Renvert"
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.setAccessibilityLabel("Renvert")
        }
        item = status
    }

    func showPopover() {
        guard panel?.isVisible != true else { return }
        presentPanel()
    }

    @objc private func togglePopover(_ sender: Any?) {
        if panel?.isVisible == true {
            dismissPanel()
            return
        }
        presentPanel()
    }

    private func presentPanel() {
        guard let model, let (anchor, screen) = statusPlacement else { return }
        let maxHeight = anchor.minY - screen.visibleFrame.minY - 14
        let content = GlassHost.make(
            LocalizedRoot(model: model) { MenuBarView(maxHeight: maxHeight) },
            cornerRadius: Self.panelCornerRadius,
            fitsContent: true
        )
        let panel = MenuPanel(
            contentRect: NSRect(origin: .zero, size: Self.pixelSize(content.fittingSize, scale: screen.backingScaleFactor)),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.titlebarAppearsTransparent = true
        panel.titlebarSeparatorStyle = .none
        // `.popUpMenu` makes the window server draw a menu frame, which shows up as a black border.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        panel.contentView = content
        GlassHost.clearFrame(of: panel, cornerRadius: Self.panelCornerRadius)
        panel.onCancel = { [weak self] in self?.dismissPanel() }
        self.panel = panel
        positionPanel()

        let center = NotificationCenter.default
        panelObservers = [
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self, weak panel] _ in
                // Resigning key also happens on the mouse-down that presses a button.
                // Closing immediately cancels that press, so decide on the next turn.
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let panel, self?.panel === panel else { return }
                        self?.dismissIfPointerIsOutside()
                    }
                }
            },
            center.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if let panel = self?.panel {
                        GlassHost.clearFrame(of: panel, cornerRadius: Self.panelCornerRadius)
                    }
                    self?.positionPanel()
                }
            }
        ]
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self, weak panel] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let panel, self?.panel === panel else { return }
                    self?.dismissPanel()
                }
            }
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self, weak panel] event in
            guard let self, let panel, event.window !== panel else { return event }
            // Let the status button handle its own click, including immediate reopens.
            if event.type == .leftMouseDown,
               self.statusPlacement?.anchor.contains(NSEvent.mouseLocation) == true { return event }
            // Defer so this callback is not still on the stack when the monitor is removed,
            // and so the destination receives the press before the panel closes.
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if self.panel === panel { self.dismissPanel() }
                }
            }
            return event
        }

        onVisibilityChange?(true)
        panel.makeKeyAndOrderFront(nil)
        // AppKit rebuilds the frame view as the panel becomes key, and that frame is black until cleared again.
        GlassHost.clearFrame(of: panel, cornerRadius: Self.panelCornerRadius)
        panel.invalidateShadow()
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard panel.isVisible else { return }
                GlassHost.clearFrame(of: panel, cornerRadius: Self.panelCornerRadius)
                panel.invalidateShadow()
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Outside clicks and deactivation close the panel. A click on a button is inside the frame
    /// and has to reach that button; closing here used to cancel the press.
    private func dismissIfPointerIsOutside() {
        guard let panel else { return }
        let pointer = NSEvent.mouseLocation
        if NSEvent.pressedMouseButtons & 1 != 0, statusPlacement?.anchor.contains(pointer) == true {
            return
        }
        let inside = panel.frame.contains(pointer)
        if inside && (panel.isKeyWindow || NSEvent.pressedMouseButtons != 0) {
            return
        }
        dismissPanel()
    }

    private func dismissPanel() {
        guard let panel else { return }
        self.panel = nil
        panelObservers.forEach(NotificationCenter.default.removeObserver)
        panelObservers = []
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        if let localClickMonitor {
            NSEvent.removeMonitor(localClickMonitor)
            self.localClickMonitor = nil
        }
        panel.orderOut(nil)
        onVisibilityChange?(false)
    }

    /// Keeps the panel's top edge pinned under the status item while its content grows or shrinks.
    private func positionPanel() {
        guard let panel, let (anchor, screen) = statusPlacement else { return }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        let margin: CGFloat = 8
        let x = min(max(anchor.midX - size.width / 2, visible.minX + margin), visible.maxX - size.width - margin)
        let y = anchor.minY - 6 - size.height
        panel.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
        panel.invalidateShadow()
    }

    private static let panelCornerRadius: CGFloat = 16

    var statusPlacement: (anchor: NSRect, screen: NSScreen)? {
        guard let item, item.isVisible, let button = item.button, let window = button.window,
              let screen = window.screen else { return nil }
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        guard screen.frame.intersects(anchor) else { return nil }
        return (anchor, screen)
    }

    /// A fractional window size leaves a 1px black edge on a clear panel.
    private static func pixelSize(_ size: NSSize, scale: CGFloat) -> NSSize {
        return NSSize(
            width: (size.width * scale).rounded(.up) / scale,
            height: (size.height * scale).rounded(.up) / scale
        )
    }

    /// New status items land at the far left of the extras, which is behind the notch on MacBooks.
    /// macOS reads this per-item default, measured from the right screen edge, before placing the item.
    private static func preferRightSide() {
        let defaults = UserDefaults.standard
        let positionKey = "NSStatusItem Preferred Position \(autosaveName)"
        if defaults.object(forKey: positionKey) == nil {
            defaults.set(240.0, forKey: positionKey)
        }
        defaults.set(true, forKey: "NSStatusItem Visible \(autosaveName)")
        defaults.set(true, forKey: "NSStatusItem VisibleCC \(autosaveName)")
    }

}

private final class MenuPanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var isOpaque: Bool {
        get { false }
        set { super.isOpaque = false }
    }

    override var backgroundColor: NSColor? {
        get { super.backgroundColor }
        set { super.backgroundColor = .clear }
    }

    /// A borderless panel otherwise keeps a one-point frame, and that frame is black.
    override func contentRect(forFrameRect frameRect: NSRect) -> NSRect { frameRect }
    override func frameRect(forContentRect contentRect: NSRect) -> NSRect { contentRect }

    override func setContentSize(_ size: NSSize) {
        let scale = backingScaleFactor
        let snapped = NSSize(
            width: (size.width * scale).rounded(.up) / scale,
            height: (size.height * scale).rounded(.up) / scale
        )
        let current = frame.size
        if abs(current.width - snapped.width) < 0.01, abs(current.height - snapped.height) < 0.01 {
            return
        }
        super.setContentSize(snapped)
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override func sendEvent(_ event: NSEvent) {
        // A borderless panel ignores the click that should press a button unless it is already key.
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            makeKey()
        }
        super.sendEvent(event)
    }
}

enum WindowRouter {
    static func showSettings() {
        AppActivation.reveal()
        NotificationCenter.default.post(name: .renvertOpenSettings, object: nil)
    }
}
