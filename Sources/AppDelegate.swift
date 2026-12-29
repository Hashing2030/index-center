import AppKit
import Carbon

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private static let hotKeySignature: OSType = 0x4944_5843

    private var statusItem: NSStatusItem?
    private weak var mainWindow: NSWindow?
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var isTerminating = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        installStatusItem()
        installGlobalHotKey()
        claimMainWindow()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.claimMainWindow()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.claimMainWindow()
            self?.mainWindow?.setFrameAutosaveName("IndexCenterMainWindow")
        }
    }

    // MARK: - Window lifecycle

    private func claimMainWindow() {
        if let existing = mainWindow, existing.isVisible || existing.styleMask.contains(.titled) {
            return
        }
        guard let window = NSApp.windows.first(where: {
            $0.styleMask.contains(.titled) && !($0 is NSPanel)
        }) else { return }
        mainWindow = window
        if window.delegate !== self {
            window.delegate = self
        }
    }

    @objc func showMainWindow() {
        claimMainWindow()
        guard let window = mainWindow else { return }
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleFromHotKey() {
        if let window = mainWindow, window.isVisible, NSApp.isActive {
            NSApp.hide(nil)
        } else {
            showMainWindow()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isTerminating { return true }
        NSApp.hide(nil)
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        isTerminating = true
        return .terminateNow
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    // MARK: - Menu bar

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "square.stack.3d.up", accessibilityDescription: "索引中心")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "索引中心（⌃⌥Space）"
        }

        let menu = NSMenu()
        let showItem = NSMenuItem(title: "显示索引中心  ⌃⌥Space", action: #selector(showMainWindow), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "退出索引中心", action: #selector(quit), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)
        item.menu = menu
        statusItem = item
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Global hot key: Control + Option + Space

    private func installGlobalHotKey() {
        let eventHandler: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return noErr }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            if status == noErr, hotKeyID.signature == AppDelegate.hotKeySignature {
                let delegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async {
                    delegate.toggleFromHotKey()
                }
            }
            return noErr
        }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            eventHandler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )

        let hotKeyID = EventHotKeyID(signature: Self.hotKeySignature, id: 1)
        let modifiers = UInt32(controlKey | optionKey)
        RegisterEventHotKey(
            UInt32(kVK_Space),
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }
}
