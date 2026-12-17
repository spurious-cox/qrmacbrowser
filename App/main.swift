// QRMacBrowser 1.0.0
// Menu-bar app: reads a handheld QR code with the Mac camera and opens web links in the default browser.
// The preview is mirrored, like a mirror, and everything outside the dashed framing square is blurred.
// Trigger: menu-bar icon > Scan QR Code, or the global hotkey Control-Option-B.

import Cocoa
import AVFoundation
import Vision
import Carbon.HIToolbox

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

    func show() {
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

    private func handle(_ raw: String) {
        guard !handled, panel != nil else { return }
        handled = true
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: text), let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty {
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

    /// Opens the link in whichever browser macOS has set as the default.
    private func openInBrowser(_ url: URL) {
        NSWorkspace.shared.open(url)
    }
}

let scanner = Scanner()
var hotKeyRef: EventHotKeyRef?

final class AppDelegate: NSObject, NSApplicationDelegate {
    var item: NSStatusItem!

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "qrcode.viewfinder", accessibilityDescription: "QRMacBrowser")
        let m = NSMenu()
        let scan = NSMenuItem(title: "Scan QR Code", action: #selector(scanNow), keyEquivalent: "b")
        scan.keyEquivalentModifierMask = [.control, .option]
        scan.target = self
        m.addItem(scan)
        m.addItem(.separator())
        m.addItem(NSMenuItem(title: "Quit QRMacBrowser", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
        item.button?.toolTip = "QRMacBrowser - scan a QR code on your Mac"
        item.menu = m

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
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
