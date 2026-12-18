// QRMacBrowser 1.1.1
// Menu-bar app: reads a QR code with the Mac camera, or from anywhere on the screen, and opens web links in the default browser.
// The scanned web address is also copied to the clipboard.
// Source toggle: menu-bar icon > Read From > Camera or Screen. Screen needs Screen Recording permission, which macOS applies after a relaunch.
// If no code is on screen, the alert offers Wait: it rescans every second, on every display, for up to two minutes.
// The preview is mirrored, like a mirror, and everything outside the dashed framing square is blurred.
// Trigger: menu-bar icon > Scan QR Code, or the global hotkey Control-Option-B.

import Cocoa
import AVFoundation
import Vision
import ScreenCaptureKit
import Carbon.HIToolbox

enum Source: String {
    case camera, screen
    static var current: Source {
        get { Source(rawValue: UserDefaults.standard.string(forKey: "source") ?? "") ?? .camera }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "source") }
    }
}

final class ScanPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
}

final class Scanner: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, NSWindowDelegate {
    private var panel: ScanPanel?
    private var session: AVCaptureSession?
    private var label: NSTextField?
    private let queue = DispatchQueue(label: "QRMacBrowser.scan")
    private var handled = false
    private var lastFrame = Date.distantPast
    private var screenBusy = false
    private var waitTimer: Timer?
    private var waitUntil = Date.distantPast
    var onWaitingChanged: ((Bool) -> Void)?

    func show() {
        if Source.current == .screen { scanScreen(); return }
        if let p = panel {
            p.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            start()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async { ok ? self.start() : self.denied() }
            }
        default:
            denied()
        }
    }

    private func denied() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Camera access is off for QRMacBrowser"
        a.informativeText = "Turn it on in System Settings > Privacy & Security > Camera."
        a.addButton(withTitle: "Open Settings")
        a.addButton(withTitle: "Cancel")
        if a.runModal() == .alertFirstButtonReturn,
           let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(u)
        }
    }

    private func start() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else {
            let a = NSAlert()
            a.messageText = "No camera found"
            a.runModal()
            return
        }
        let s = AVCaptureSession()
        s.sessionPreset = .high
        guard s.canAddInput(input) else { return }
        s.addInput(input)
        let out = AVCaptureVideoDataOutput()
        out.alwaysDiscardsLateVideoFrames = true
        out.setSampleBufferDelegate(self, queue: queue)
        guard s.canAddOutput(out) else { return }
        s.addOutput(out)

        let p = ScanPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 380),
                          styleMask: [.titled, .closable, .utilityWindow],
                          backing: .buffered, defer: false)
        p.title = "QRMacBrowser: hold a QR code up to the camera"
        p.level = .floating
        p.isReleasedWhenClosed = false
        p.delegate = self
        let v = NSView(frame: NSRect(x: 0, y: 0, width: 480, height: 380))
        v.wantsLayer = true
        let preview = AVCaptureVideoPreviewLayer(session: s)
        preview.videoGravity = .resizeAspectFill
        preview.frame = NSRect(x: 0, y: 40, width: 480, height: 340)
        v.layer?.addSublayer(preview)
        if let c = preview.connection, c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = true
        }
        // Blur and dim everything outside the framing square (cut out of the blur by an even-odd mask).
        let blur = CALayer()
        blur.frame = preview.frame
        blur.backgroundFilters = [CIFilter(name: "CIGaussianBlur", parameters: [kCIInputRadiusKey: 14])!]
        blur.backgroundColor = NSColor.black.withAlphaComponent(0.25).cgColor
        let hole = CGMutablePath()
        hole.addRect(CGRect(origin: .zero, size: blur.frame.size))
        hole.addRoundedRect(in: CGRect(x: 125, y: 55, width: 230, height: 230), cornerWidth: 14, cornerHeight: 14)
        let mask = CAShapeLayer()
        mask.path = hole
        mask.fillRule = .evenOdd
        blur.mask = mask
        v.layer?.addSublayer(blur)
        let guide = CAShapeLayer()
        guide.path = CGPath(roundedRect: CGRect(x: 125, y: 95, width: 230, height: 230), cornerWidth: 14, cornerHeight: 14, transform: nil)
        guide.fillColor = nil
        guide.strokeColor = NSColor.white.withAlphaComponent(0.9).cgColor
        guide.lineWidth = 3
        guide.lineDashPattern = [10, 7]
        v.layer?.addSublayer(guide)
        let l = NSTextField(wrappingLabelWithString: "Looking for a QR code…")
        l.frame = NSRect(x: 10, y: 6, width: 460, height: 28)
        l.isSelectable = true
        l.lineBreakMode = .byTruncatingMiddle
        v.addSubview(l)
        p.contentView = v
        p.center()
        p.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        panel = p
        label = l
        session = s
        handled = false
        DispatchQueue.global(qos: .userInitiated).async { s.startRunning() }
    }

    func windowWillClose(_ notification: Notification) {
        let s = session
        DispatchQueue.global(qos: .userInitiated).async { s?.stopRunning() }
        session = nil
        panel = nil
        label = nil
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = Date()
        guard now.timeIntervalSince(lastFrame) > 0.15 else { return }
        lastFrame = now
        let req = VNDetectBarcodesRequest()
        req.symbologies = [.qr]
        let h = VNImageRequestHandler(cmSampleBuffer: sampleBuffer, orientation: .up, options: [:])
        try? h.perform([req])
        if let payload = req.results?.compactMap({ $0.payloadStringValue }).first {
            DispatchQueue.main.async { self.handle(payload) }
        }
    }

    private func webURL(_ text: String) -> URL? {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    // MARK: Screen source

    private func scanScreen() {
        stopWaiting()
        guard !screenBusy else { return }
        screenBusy = true
        Task {
            do {
                let found = try await readScreen()
                await MainActor.run { self.screenBusy = false; self.handleScreen(found) }
            } catch {
                await MainActor.run { self.screenBusy = false; self.screenDenied() }
            }
        }
    }

    /// Screen Recording is off. The first time, only the macOS permission prompt appears; after that
    /// an alert explains where to turn it on and offers a relaunch, because a new grant applies only to a fresh launch.
    private func screenDenied() {
        if !UserDefaults.standard.bool(forKey: "screenAsked") {
            UserDefaults.standard.set(true, forKey: "screenAsked")
            CGRequestScreenCaptureAccess()
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Screen Recording is off for QRMacBrowser"
        a.informativeText = "Turn it on in System Settings > Privacy & Security > Screen & System Audio Recording. macOS applies the change only after QRMacBrowser restarts, so then choose Quit and Reopen."
        a.addButton(withTitle: "Open Settings")
        a.addButton(withTitle: "Quit and Reopen")
        a.addButton(withTitle: "Cancel")
        switch a.runModal() {
        case .alertFirstButtonReturn:
            if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(u)
            }
        case .alertSecondButtonReturn:
            relaunch()
        default:
            break
        }
    }

    private func relaunch() {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: cfg) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    private func readScreen() async throws -> [String] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        var found: [String] = []
        for d in content.displays {
            let cfg = SCStreamConfiguration()
            cfg.width = d.width * 2
            cfg.height = d.height * 2
            guard let shot = try? await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(display: d, excludingWindows: []), configuration: cfg) else { continue }
            let req = VNDetectBarcodesRequest()
            req.symbologies = [.qr]
            try? VNImageRequestHandler(cgImage: shot).perform([req])
            found += req.results?.compactMap { $0.payloadStringValue } ?? []
        }
        return found
    }

    private func handleScreen(_ found: [String]) {
        let texts = found.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let url = texts.lazy.compactMap({ self.webURL($0) }).first {
            NSSound(named: "Pop")?.play()
            openInBrowser(url)
        } else if let text = texts.first {
            NSSound(named: "Basso")?.play()
            alert("QR code is not a web link", text)
        } else {
            NSSound(named: "Basso")?.play()
            offerWait()
        }
    }

    // MARK: Waiting for a code

    private func offerWait() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "No QR code found on screen"
        a.informativeText = "Make the whole code visible, or choose Wait and QRMacBrowser keeps scanning every display until one appears (up to two minutes)."
        a.addButton(withTitle: "Wait")
        a.addButton(withTitle: "OK")
        if a.runModal() == .alertFirstButtonReturn { startWaiting() }
    }

    private func startWaiting() {
        waitUntil = Date().addingTimeInterval(120)
        waitTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.waitTick() }
        onWaitingChanged?(true)
    }

    func stopWaiting() {
        guard waitTimer != nil else { return }
        waitTimer?.invalidate()
        waitTimer = nil
        onWaitingChanged?(false)
    }

    private func waitTick() {
        guard waitTimer != nil, !screenBusy else { return }
        if Date() > waitUntil {
            stopWaiting()
            NSSound(named: "Basso")?.play()
            return
        }
        screenBusy = true
        Task {
            do {
                let found = try await readScreen()
                await MainActor.run {
                    self.screenBusy = false
                    if self.waitTimer != nil, !found.isEmpty {
                        self.stopWaiting()
                        self.handleScreen(found)
                    }
                }
            } catch {
                await MainActor.run { self.screenBusy = false; self.stopWaiting(); self.screenDenied() }
            }
        }
    }

    private func alert(_ title: String, _ info: String, settings: String? = nil) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = info
        if settings != nil { a.addButton(withTitle: "Open Settings") }
        a.addButton(withTitle: settings == nil ? "OK" : "Cancel")
        if a.runModal() == .alertFirstButtonReturn, let s = settings,
           let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(s)") {
            NSWorkspace.shared.open(u)
        }
    }

    private func handle(_ raw: String) {
        guard !handled, panel != nil else { return }
        handled = true
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = webURL(text) {
            NSSound(named: "Pop")?.play()
            openInBrowser(url)
            panel?.close()
        } else {
            NSSound(named: "Basso")?.play()
            panel?.title = "QR code is not a web link"
            label?.stringValue = text
            session.map { s in DispatchQueue.global().async { s.stopRunning() } }
        }
    }

    /// Copies the address to the clipboard, then opens it in whichever browser macOS has set as the default.
    private func openInBrowser(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
        NSWorkspace.shared.open(url)
    }
}

let scanner = Scanner()
var hotKeyRef: EventHotKeyRef?

final class AppDelegate: NSObject, NSApplicationDelegate {
    var item: NSStatusItem!
    var sourceItems: [NSMenuItem] = []
    var stopItem: NSMenuItem!

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "qrcode.viewfinder", accessibilityDescription: "QRMacBrowser")
        let m = NSMenu()
        let scan = NSMenuItem(title: "Scan QR Code", action: #selector(scanNow), keyEquivalent: "b")
        scan.keyEquivalentModifierMask = [.control, .option]
        scan.target = self
        m.addItem(scan)
        stopItem = NSMenuItem(title: "Stop Waiting for QR Code", action: #selector(stopWaiting), keyEquivalent: "")
        stopItem.target = self
        stopItem.isHidden = true
        m.addItem(stopItem)
        m.addItem(.separator())
        let header = NSMenuItem(title: "Read From", action: nil, keyEquivalent: "")
        header.isEnabled = false
        m.addItem(header)
        for (title, src) in [("Camera", Source.camera), ("Screen", Source.screen)] {
            let it = NSMenuItem(title: title, action: #selector(setSource(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = src.rawValue
            it.indentationLevel = 1
            sourceItems.append(it)
            m.addItem(it)
        }
        refreshSourceChecks()
        m.addItem(.separator())
        m.addItem(NSMenuItem(title: "Quit QRMacBrowser", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
        item.button?.toolTip = "QRMacBrowser - scan a QR code on your Mac"
        item.menu = m

        scanner.onWaitingChanged = { [weak self] waiting in
            self?.stopItem.isHidden = !waiting
            self?.item.button?.image = NSImage(systemSymbolName: waiting ? "hourglass" : "qrcode.viewfinder", accessibilityDescription: "QRMacBrowser")
        }

        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { scanner.show() }
            return noErr
        }, 1, &spec, nil, nil)
        RegisterEventHotKey(UInt32(kVK_ANSI_B), UInt32(controlKey | optionKey),
                            EventHotKeyID(signature: OSType(0x51524252), id: 1),
                            GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    @objc func scanNow() { scanner.show() }
    @objc func stopWaiting() { scanner.stopWaiting() }

    @objc func setSource(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let s = Source(rawValue: raw) { Source.current = s }
        refreshSourceChecks()
    }

    private func refreshSourceChecks() {
        for it in sourceItems { it.state = (it.representedObject as? String) == Source.current.rawValue ? .on : .off }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
