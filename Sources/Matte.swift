import AppKit
import Carbon.HIToolbox
import ServiceManagement

// MARK: - Models

enum GrainTone: Int, CaseIterable {
    case monochrome = 0
    case warm = 1
    case cool = 2

    var label: String {
        switch self {
        case .monochrome: return "Mono"
        case .warm: return "Warm"
        case .cool: return "Cool"
        }
    }
}

struct GrainPreset {
    let name: String
    let intensity: Double
    let scale: Double
    let tone: GrainTone
    let vignette: Double
}

let builtInPresets: [GrainPreset] = [
    GrainPreset(name: "Subtle", intensity: 0.06, scale: 1.0, tone: .monochrome, vignette: 0.0),
    GrainPreset(name: "35mm", intensity: 0.12, scale: 1.35, tone: .monochrome, vignette: 0.05),
    GrainPreset(name: "Night", intensity: 0.10, scale: 1.1, tone: .warm, vignette: 0.08),
    GrainPreset(name: "Heavy", intensity: 0.18, scale: 1.6, tone: .monochrome, vignette: 0.06)
]

// MARK: - Settings

final class GrainSettings {
    static let shared = GrainSettings()
    private let defaults = UserDefaults.standard

    static let defaultExcludedBundleIDs: [String] = [
        "com.apple.Photos",
        "com.adobe.LightroomCC",
        "com.adobe.LightroomClassicCC7",
        "com.figma.Desktop",
        "com.blackmagic-design.DaVinciResolve",
        "com.apple.FinalCut"
    ]

    var isEnabled: Bool {
        get { defaults.object(forKey: "isEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "isEnabled") }
    }

    var intensity: Double {
        get { min(max(defaults.object(forKey: "intensity") as? Double ?? 0.08, 0.01), 0.30) }
        set { defaults.set(min(max(newValue, 0.01), 0.30), forKey: "intensity") }
    }

    var grainScale: Double {
        get { min(max(defaults.object(forKey: "grainScale") as? Double ?? 1.0, 0.75), 3.0) }
        set { defaults.set(min(max(newValue, 0.75), 3.0), forKey: "grainScale") }
    }

    var vignette: Double {
        get { min(max(defaults.object(forKey: "vignette") as? Double ?? 0.0, 0.0), 0.25) }
        set { defaults.set(min(max(newValue, 0.0), 0.25), forKey: "vignette") }
    }

    var tone: GrainTone {
        get { GrainTone(rawValue: defaults.object(forKey: "tone") as? Int ?? 0) ?? .monochrome }
        set { defaults.set(newValue.rawValue, forKey: "tone") }
    }

    var hideFromCapture: Bool {
        get { defaults.object(forKey: "hideFromCapture") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "hideFromCapture") }
    }

    var autoPauseEnabled: Bool {
        get { defaults.object(forKey: "autoPauseEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "autoPauseEnabled") }
    }

    var excludedBundleIDs: Set<String> {
        get {
            if let list = defaults.array(forKey: "excludedBundleIDs") as? [String] {
                return Set(list)
            }
            return Set(Self.defaultExcludedBundleIDs)
        }
        set {
            defaults.set(Array(newValue).sorted(), forKey: "excludedBundleIDs")
        }
    }

    var seed: UInt64 {
        get {
            if let num = defaults.object(forKey: "seed") as? NSNumber {
                return num.uint64Value
            }
            return 0xF11A_6A1A_2027_0001
        }
        set { defaults.set(NSNumber(value: newValue), forKey: "seed") }
    }

    var launchAtLogin: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }

    @discardableResult
    func setLaunchAtLogin(_ enabled: Bool) -> Bool {
        guard #available(macOS 13.0, *) else { return false }
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            return false
        }
    }

    func applyPreset(_ preset: GrainPreset) {
        intensity = preset.intensity
        grainScale = preset.scale
        tone = preset.tone
        vignette = preset.vignette
    }
}

// MARK: - Deterministic PRNG

struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) { self.state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func nextUnit() -> Double {
        Double(next() >> 11) * (1.0 / 9007199254740992.0)
    }
}

// MARK: - Static 512x512 Organic Grain Texture Generator

enum GrainTextureGenerator {
    static let tileSize = 512

    static func makeCGImage(tone: GrainTone, seed: UInt64) -> CGImage {
        let count = tileSize * tileSize
        var pixels = [UInt8](repeating: 0, count: count * 4)
        var rng = SplitMix64(seed: seed)

        for i in 0..<count {
            // Average of 3 uniforms yields a Gaussian-like analog film luminance profile.
            let u = (rng.nextUnit() + rng.nextUnit() + rng.nextUnit()) / 3.0 // [0, 1]
            let centered = (u - 0.5) * 2.0 // [-1, 1]
            let isLight = centered >= 0
            let strength = abs(centered)
            let alpha = UInt8(min(255.0, max(0.0, pow(strength, 1.35) * 255.0 * 1.65)))

            var r: Double = isLight ? 255.0 : 0.0
            var g: Double = isLight ? 255.0 : 0.0
            var b: Double = isLight ? 255.0 : 0.0

            switch tone {
            case .monochrome:
                break
            case .warm:
                if isLight {
                    r = 255.0; g = 238.0; b = 208.0
                } else {
                    r = 28.0; g = 18.0; b = 10.0
                }
            case .cool:
                if isLight {
                    r = 220.0; g = 236.0; b = 255.0
                } else {
                    r = 10.0; g = 18.0; b = 32.0
                }
            }

            let af = Double(alpha) / 255.0
            let idx = i * 4
            pixels[idx + 0] = UInt8(min(255.0, r * af))
            pixels[idx + 1] = UInt8(min(255.0, g * af))
            pixels[idx + 2] = UInt8(min(255.0, b * af))
            pixels[idx + 3] = alpha
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        return pixels.withUnsafeMutableBytes { buf in
            let ctx = CGContext(
                data: buf.baseAddress,
                width: tileSize,
                height: tileSize,
                bitsPerComponent: 8,
                bytesPerRow: tileSize * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )!
            return ctx.makeImage()!
        }
    }

    static func makePatternImage(
        cgImage: CGImage,
        scale: Double,
        backingScaleFactor: CGFloat
    ) -> NSImage {
        let factor = max(1.0, Double(backingScaleFactor))
        let pointDimension = max(64.0, (Double(cgImage.width) / factor) * scale)
        return NSImage(cgImage: cgImage, size: NSSize(width: pointDimension, height: pointDimension))
    }
}

// MARK: - Overlay View

final class GrainOverlayView: NSView {
    private var patternColor: NSColor = .clear
    private var grainAlpha: CGFloat = 0.08
    private var vignetteAlpha: CGFloat = 0.0

    override var isOpaque: Bool { false }

    func update(patternImage: NSImage, grainAlpha: Double, vignetteAlpha: Double) {
        self.patternColor = NSColor(patternImage: patternImage)
        self.grainAlpha = CGFloat(grainAlpha)
        self.vignetteAlpha = CGFloat(vignetteAlpha)
        self.needsDisplay = true
    }

    func updateOpacities(grainAlpha: Double, vignetteAlpha: Double) {
        self.grainAlpha = CGFloat(grainAlpha)
        self.vignetteAlpha = CGFloat(vignetteAlpha)
        self.needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let nsCtx = NSGraphicsContext.current else { return }
        let cg = nsCtx.cgContext

        if grainAlpha > 0 {
            cg.saveGState()
            cg.setAlpha(grainAlpha)
            nsCtx.imageInterpolation = .none
            patternColor.setFill()
            dirtyRect.fill()
            cg.restoreGState()
        }

        if vignetteAlpha > 0.001 {
            cg.saveGState()
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let colors = [
                NSColor(calibratedWhite: 0, alpha: 0).cgColor,
                NSColor(calibratedWhite: 0, alpha: 0).cgColor,
                NSColor(calibratedWhite: 0, alpha: vignetteAlpha).cgColor
            ] as CFArray
            let locations: [CGFloat] = [0.0, 0.52, 1.0]
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) {
                let center = CGPoint(x: bounds.midX, y: bounds.midY)
                let radius = hypot(bounds.width, bounds.height) * 0.56
                cg.drawRadialGradient(
                    gradient,
                    startCenter: center,
                    startRadius: 0,
                    endCenter: center,
                    endRadius: radius,
                    options: [.drawsAfterEndLocation]
                )
            }
            cg.restoreGState()
        }
    }
}

// MARK: - Overlay Manager

final class GrainOverlayManager {
    private var windows: [NSWindow] = []
    private var cachedCGImage: CGImage?
    private(set) var isPausedForApp: Bool = false

    var effectivelyVisible: Bool {
        GrainSettings.shared.isEnabled && !isPausedForApp
    }

    func setPausedForApp(_ paused: Bool) {
        guard isPausedForApp != paused else { return }
        isPausedForApp = paused
        applyVisibilityAndOpacity()
    }

    func rebuildTextureAndApply() {
        let s = GrainSettings.shared
        cachedCGImage = GrainTextureGenerator.makeCGImage(tone: s.tone, seed: s.seed)
        syncWindows()
    }

    func applyVisibilityAndOpacity() {
        let s = GrainSettings.shared
        let show = s.isEnabled && !isPausedForApp
        for win in windows {
            win.sharingType = s.hideFromCapture ? .none : .readOnly
            if let view = win.contentView as? GrainOverlayView {
                view.updateOpacities(
                    grainAlpha: show ? s.intensity : 0.0,
                    vignetteAlpha: show ? s.vignette : 0.0
                )
            }
            if show {
                win.orderFrontRegardless()
            } else {
                win.orderOut(nil)
            }
        }
    }

    func ensureOnTop() {
        guard effectivelyVisible else { return }
        for win in windows {
            win.orderFrontRegardless()
        }
    }

    func syncWindows() {
        let screens = NSScreen.screens
        let s = GrainSettings.shared
        let show = s.isEnabled && !isPausedForApp

        if cachedCGImage == nil {
            cachedCGImage = GrainTextureGenerator.makeCGImage(tone: s.tone, seed: s.seed)
        }

        while windows.count > screens.count {
            let win = windows.removeLast()
            win.orderOut(nil)
            win.close()
        }

        for (idx, screen) in screens.enumerated() {
            let win: NSWindow
            if idx < windows.count {
                win = windows[idx]
                win.setFrame(screen.frame, display: false)
            } else {
                win = NSWindow(
                    contentRect: screen.frame,
                    styleMask: .borderless,
                    backing: .buffered,
                    defer: false,
                    screen: screen
                )
                win.isReleasedWhenClosed = false
                win.isOpaque = false
                win.backgroundColor = .clear
                win.hasShadow = false
                win.ignoresMouseEvents = true
                win.level = .screenSaver
                win.collectionBehavior = [
                    .canJoinAllSpaces,
                    .fullScreenAuxiliary,
                    .stationary,
                    .ignoresCycle
                ]
                win.contentView = GrainOverlayView(frame: NSRect(origin: .zero, size: screen.frame.size))
                windows.append(win)
            }

            if let view = win.contentView as? GrainOverlayView, let cg = cachedCGImage {
                let pattern = GrainTextureGenerator.makePatternImage(
                    cgImage: cg,
                    scale: s.grainScale,
                    backingScaleFactor: screen.backingScaleFactor
                )
                view.frame = NSRect(origin: .zero, size: screen.frame.size)
                view.update(
                    patternImage: pattern,
                    grainAlpha: show ? s.intensity : 0.0,
                    vignetteAlpha: show ? s.vignette : 0.0
                )
            }

            win.sharingType = s.hideFromCapture ? .none : .readOnly
            if show {
                win.orderFrontRegardless()
            } else {
                win.orderOut(nil)
            }
        }
    }

    func tearDown() {
        for win in windows {
            win.orderOut(nil)
            win.close()
        }
        windows.removeAll()
    }
}

// MARK: - Popover Controls View Controller

final class ControlsViewController: NSViewController {
    private let onChanged: (_ rebuildTexture: Bool) -> Void
    private let onQuit: () -> Void
    private let currentAppProvider: () -> (bundleID: String, name: String)?
    private let statusTextProvider: () -> String?

    private let enableSwitch = NSSwitch()
    private let statusLabel = NSTextField(labelWithString: "")
    private let intensitySlider = NSSlider(value: 0.08, minValue: 0.01, maxValue: 0.30, target: nil, action: nil)
    private let intensityValueLabel = NSTextField(labelWithString: "8%")
    private let scaleSlider = NSSlider(value: 1.0, minValue: 0.75, maxValue: 3.0, target: nil, action: nil)
    private let scaleValueLabel = NSTextField(labelWithString: "1.00×")
    private let vignetteSlider = NSSlider(value: 0.0, minValue: 0.0, maxValue: 0.25, target: nil, action: nil)
    private let vignetteValueLabel = NSTextField(labelWithString: "0%")
    private let toneControl = NSSegmentedControl(labels: GrainTone.allCases.map(\.label), trackingMode: .selectOne, target: nil, action: nil)
    private let hideCheckbox = NSButton(checkboxWithTitle: "Hide from screenshots & shares", target: nil, action: nil)
    private let autoPauseCheckbox = NSButton(checkboxWithTitle: "Auto-pause in excluded apps", target: nil, action: nil)
    private let excludeAppButton = NSButton(title: "Exclude current app", target: nil, action: nil)
    private let loginCheckbox = NSButton(checkboxWithTitle: "Launch at login", target: nil, action: nil)

    init(
        onChanged: @escaping (_ rebuildTexture: Bool) -> Void,
        onQuit: @escaping () -> Void,
        currentAppProvider: @escaping () -> (bundleID: String, name: String)?,
        statusTextProvider: @escaping () -> String?
    ) {
        self.onChanged = onChanged
        self.onQuit = onQuit
        self.currentAppProvider = currentAppProvider
        self.statusTextProvider = statusTextProvider
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not implemented") }

    override func loadView() {
        let width: CGFloat = 304
        let inner: CGFloat = width - 32
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 424))

        let title = NSTextField(labelWithString: "Matte")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        let ver = NSTextField(labelWithString: "1.1.2")
        ver.font = .systemFont(ofSize: 11, weight: .medium)
        ver.textColor = .tertiaryLabelColor
        let titleGroup = NSStackView(views: [title, ver])
        titleGroup.orientation = .horizontal
        titleGroup.alignment = .lastBaseline
        titleGroup.spacing = 5

        enableSwitch.target = self
        enableSwitch.action = #selector(toggleEnabled)

        let header = NSStackView(views: [titleGroup, NSView(), enableSwitch])
        header.orientation = .horizontal
        header.alignment = .centerY

        statusLabel.font = .systemFont(ofSize: 11, weight: .medium)
        statusLabel.textColor = .systemOrange
        statusLabel.isHidden = true

        // Presets row
        let presetButtons: [NSButton] = builtInPresets.enumerated().map { idx, preset in
            let btn = NSButton(title: preset.name, target: self, action: #selector(presetClicked(_:)))
            btn.tag = idx
            btn.bezelStyle = .rounded
            btn.controlSize = .small
            return btn
        }
        let presetRow = NSStackView(views: presetButtons)
        presetRow.orientation = .horizontal
        presetRow.distribution = .fillEqually
        presetRow.spacing = 6

        // Sliders
        let intensityRow = makeLabelRow("Intensity", valueLabel: intensityValueLabel)
        configureSlider(intensitySlider, action: #selector(intensityChanged))

        let scaleRow = makeLabelRow("Grain size", valueLabel: scaleValueLabel)
        configureSlider(scaleSlider, action: #selector(scaleChanged))

        let vignetteRow = makeLabelRow("Vignette", valueLabel: vignetteValueLabel)
        configureSlider(vignetteSlider, action: #selector(vignetteChanged))

        // Tone
        let toneTitle = NSTextField(labelWithString: "Tone")
        toneTitle.font = .systemFont(ofSize: 12, weight: .medium)
        toneTitle.textColor = .secondaryLabelColor
        toneControl.target = self
        toneControl.action = #selector(toneChanged)
        toneControl.segmentStyle = .rounded
        let toneRow = NSStackView(views: [toneTitle, NSView(), toneControl])
        toneRow.orientation = .horizontal
        toneRow.alignment = .centerY

        // Checkboxes
        for cb in [hideCheckbox, autoPauseCheckbox, loginCheckbox] {
            cb.target = self
            cb.font = .systemFont(ofSize: 12)
        }
        hideCheckbox.action = #selector(hideChanged)
        autoPauseCheckbox.action = #selector(autoPauseChanged)
        loginCheckbox.action = #selector(loginChanged)

        excludeAppButton.target = self
        excludeAppButton.action = #selector(toggleExcludeCurrentApp)
        excludeAppButton.bezelStyle = .rounded
        excludeAppButton.controlSize = .small

        // Footer
        let regenButton = NSButton(title: "New pattern", target: self, action: #selector(regenerateSeed))
        regenButton.bezelStyle = .rounded
        regenButton.controlSize = .small

        let quitButton = NSButton(title: "Quit", target: self, action: #selector(quitClicked))
        quitButton.bezelStyle = .rounded
        quitButton.controlSize = .small

        let footer = NSStackView(views: [regenButton, NSView(), quitButton])
        footer.orientation = .horizontal
        footer.alignment = .centerY

        let shortcutHint = NSTextField(labelWithString: "Toggle anywhere: ⌃⌥G")
        shortcutHint.font = .systemFont(ofSize: 11)
        shortcutHint.textColor = .tertiaryLabelColor
        shortcutHint.alignment = .center

        let div1 = makeSeparator()
        let div2 = makeSeparator()
        let div3 = makeSeparator()

        let stack = NSStackView(views: [
            header,
            statusLabel,
            presetRow,
            div1,
            intensityRow,
            intensitySlider,
            scaleRow,
            scaleSlider,
            vignetteRow,
            vignetteSlider,
            toneRow,
            div2,
            hideCheckbox,
            autoPauseCheckbox,
            excludeAppButton,
            loginCheckbox,
            div3,
            footer,
            shortcutHint
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 12, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            header.widthAnchor.constraint(equalToConstant: inner),
            presetRow.widthAnchor.constraint(equalToConstant: inner),
            div1.widthAnchor.constraint(equalToConstant: inner),
            intensityRow.widthAnchor.constraint(equalToConstant: inner),
            intensitySlider.widthAnchor.constraint(equalToConstant: inner),
            scaleRow.widthAnchor.constraint(equalToConstant: inner),
            scaleSlider.widthAnchor.constraint(equalToConstant: inner),
            vignetteRow.widthAnchor.constraint(equalToConstant: inner),
            vignetteSlider.widthAnchor.constraint(equalToConstant: inner),
            toneRow.widthAnchor.constraint(equalToConstant: inner),
            div2.widthAnchor.constraint(equalToConstant: inner),
            excludeAppButton.widthAnchor.constraint(equalToConstant: inner),
            div3.widthAnchor.constraint(equalToConstant: inner),
            footer.widthAnchor.constraint(equalToConstant: inner),
            shortcutHint.widthAnchor.constraint(equalToConstant: inner)
        ])

        self.view = root
        syncFromSettings()
    }

    private func makeLabelRow(_ titleText: String, valueLabel: NSTextField) -> NSStackView {
        let title = NSTextField(labelWithString: titleText)
        title.font = .systemFont(ofSize: 12, weight: .medium)
        title.textColor = .secondaryLabelColor
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        valueLabel.alignment = .right
        let row = NSStackView(views: [title, NSView(), valueLabel])
        row.orientation = .horizontal
        return row
    }

    private func configureSlider(_ slider: NSSlider, action: Selector) {
        slider.target = self
        slider.action = action
        slider.isContinuous = true
    }

    private func makeSeparator() -> NSBox {
        let sep = NSBox()
        sep.boxType = .separator
        return sep
    }

    func syncFromSettings() {
        let s = GrainSettings.shared
        enableSwitch.state = s.isEnabled ? .on : .off
        intensitySlider.doubleValue = s.intensity
        intensityValueLabel.stringValue = "\(Int((s.intensity * 100.0).rounded()))%"
        scaleSlider.doubleValue = s.grainScale
        scaleValueLabel.stringValue = String(format: "%.2f×", s.grainScale)
        vignetteSlider.doubleValue = s.vignette
        vignetteValueLabel.stringValue = "\(Int((s.vignette * 100.0).rounded()))%"
        toneControl.selectedSegment = s.tone.rawValue
        hideCheckbox.state = s.hideFromCapture ? .on : .off
        autoPauseCheckbox.state = s.autoPauseEnabled ? .on : .off
        loginCheckbox.state = s.launchAtLogin ? .on : .off

        if let status = statusTextProvider(), !status.isEmpty {
            statusLabel.stringValue = status
            statusLabel.isHidden = false
        } else {
            statusLabel.isHidden = true
        }

        if let app = currentAppProvider() {
            let isExcluded = s.excludedBundleIDs.contains(app.bundleID)
            excludeAppButton.title = isExcluded ? "Resume in \(app.name)" : "Exclude \(app.name)"
            excludeAppButton.isEnabled = true
        } else {
            excludeAppButton.title = "No active app to exclude"
            excludeAppButton.isEnabled = false
        }
    }

    @objc private func toggleEnabled() {
        GrainSettings.shared.isEnabled = (enableSwitch.state == .on)
        onChanged(false)
        syncFromSettings()
    }

    @objc private func presetClicked(_ sender: NSButton) {
        guard sender.tag >= 0 && sender.tag < builtInPresets.count else { return }
        GrainSettings.shared.applyPreset(builtInPresets[sender.tag])
        GrainSettings.shared.isEnabled = true
        onChanged(true)
        syncFromSettings()
    }

    @objc private func intensityChanged() {
        let value = intensitySlider.doubleValue
        GrainSettings.shared.intensity = value
        intensityValueLabel.stringValue = "\(Int((value * 100.0).rounded()))%"
        onChanged(false)
    }

    @objc private func scaleChanged() {
        let value = scaleSlider.doubleValue
        GrainSettings.shared.grainScale = value
        scaleValueLabel.stringValue = String(format: "%.2f×", value)
        onChanged(true)
    }

    @objc private func vignetteChanged() {
        let value = vignetteSlider.doubleValue
        GrainSettings.shared.vignette = value
        vignetteValueLabel.stringValue = "\(Int((value * 100.0).rounded()))%"
        onChanged(false)
    }

    @objc private func toneChanged() {
        GrainSettings.shared.tone = GrainTone(rawValue: toneControl.selectedSegment) ?? .monochrome
        onChanged(true)
    }

    @objc private func hideChanged() {
        GrainSettings.shared.hideFromCapture = (hideCheckbox.state == .on)
        onChanged(false)
    }

    @objc private func autoPauseChanged() {
        GrainSettings.shared.autoPauseEnabled = (autoPauseCheckbox.state == .on)
        onChanged(false)
        syncFromSettings()
    }

    @objc private func toggleExcludeCurrentApp() {
        guard let app = currentAppProvider() else { return }
        var set = GrainSettings.shared.excludedBundleIDs
        if set.contains(app.bundleID) {
            set.remove(app.bundleID)
        } else {
            set.insert(app.bundleID)
        }
        GrainSettings.shared.excludedBundleIDs = set
        onChanged(false)
        syncFromSettings()
    }

    @objc private func loginChanged() {
        let desired = (loginCheckbox.state == .on)
        let ok = GrainSettings.shared.setLaunchAtLogin(desired)
        if !ok {
            loginCheckbox.state = GrainSettings.shared.launchAtLogin ? .on : .off
        }
    }

    @objc private func regenerateSeed() {
        GrainSettings.shared.seed = UInt64.random(in: 1...UInt64.max)
        onChanged(true)
    }

    @objc private func quitClicked() {
        onQuit()
    }
}

// MARK: - App Delegate

private weak var globalAppDelegate: AppDelegate?

private func hotKeyHandler(
    _: EventHandlerCallRef?,
    _: EventRef?,
    _: UnsafeMutableRawPointer?
) -> OSStatus {
    DispatchQueue.main.async {
        globalAppDelegate?.toggleFromHotkey()
    }
    return noErr
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let overlay = GrainOverlayManager()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var controlsVC: ControlsViewController!
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var lastNonSelfApp: (bundleID: String, name: String)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        globalAppDelegate = self

        controlsVC = ControlsViewController(
            onChanged: { [weak self] rebuild in
                guard let self else { return }
                self.evaluateAutoPause()
                if rebuild {
                    self.overlay.rebuildTextureAndApply()
                } else {
                    self.overlay.applyVisibilityAndOpacity()
                }
                self.updateStatusIcon()
            },
            onQuit: {
                NSApp.terminate(nil)
            },
            currentAppProvider: { [weak self] in
                self?.lastNonSelfApp
            },
            statusTextProvider: { [weak self] in
                guard let self else { return nil }
                if GrainSettings.shared.isEnabled && self.overlay.isPausedForApp,
                   let name = self.lastNonSelfApp?.name {
                    return "Paused for \(name)"
                }
                return nil
            }
        )

        popover.contentViewController = controlsVC
        popover.behavior = .transient
        popover.animates = true

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover)
        }

        if let front = NSWorkspace.shared.frontmostApplication,
           let bid = front.bundleIdentifier,
           bid != Bundle.main.bundleIdentifier {
            lastNonSelfApp = (bid, front.localizedName ?? bid)
        }

        evaluateAutoPause()
        overlay.rebuildTextureAndApply()
        updateStatusIcon()

        let appNC = NotificationCenter.default
        let wsNC = NSWorkspace.shared.notificationCenter

        appNC.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        wsNC.addObserver(self, selector: #selector(activeAppChanged(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        wsNC.addObserver(self, selector: #selector(systemWoke), name: NSWorkspace.didWakeNotification, object: nil)
        wsNC.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)

        registerGlobalHotkey()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let hk = hotKeyRef { UnregisterEventHotKey(hk) }
        if let eh = eventHandlerRef { RemoveEventHandler(eh) }
        overlay.tearDown()
    }

    func toggleFromHotkey() {
        GrainSettings.shared.isEnabled.toggle()
        evaluateAutoPause()
        overlay.applyVisibilityAndOpacity()
        updateStatusIcon()
        controlsVC.syncFromSettings()
    }

    private func evaluateAutoPause() {
        let s = GrainSettings.shared
        guard s.autoPauseEnabled, let app = lastNonSelfApp else {
            overlay.setPausedForApp(false)
            return
        }
        overlay.setPausedForApp(s.excludedBundleIDs.contains(app.bundleID))
    }

    private func makeMenuBarIcon(active: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()

            let cx: CGFloat = 8.4
            let cy: CGFloat = 8.5
            let r: CGFloat = 5.9
            let circleRect = NSRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)

            let dotX: CGFloat = 14.7
            let dotY: CGFloat = 14.4
            let dotR: CGFloat = 1.4

            if active {
                NSGraphicsContext.saveGraphicsState()
                let leftClip = NSBezierPath(rect: NSRect(x: 0, y: 0, width: cx, height: size.height))
                leftClip.addClip()
                NSBezierPath(ovalIn: circleRect).fill()
                NSGraphicsContext.restoreGraphicsState()

                let columns: [(dx: CGFloat, yOffsets: [CGFloat], dotRadius: CGFloat)] = [
                    (1.35, [-4.3, -2.58, -0.86, 0.86, 2.58, 4.3], 0.66),
                    (3.15, [-3.4, -1.7, 0.0, 1.7, 3.4], 0.52),
                    (4.75, [-1.5, 0.0, 1.5], 0.40)
                ]
                for col in columns {
                    for dy in col.yOffsets {
                        if hypot(col.dx, dy) <= r - 0.15 {
                            let dr = col.dotRadius
                            let dotRect = NSRect(
                                x: cx + col.dx - dr,
                                y: cy + dy - dr,
                                width: dr * 2,
                                height: dr * 2
                            )
                            NSBezierPath(ovalIn: dotRect).fill()
                        }
                    }
                }

                let satRect = NSRect(x: dotX - dotR, y: dotY - dotR, width: dotR * 2, height: dotR * 2)
                NSBezierPath(ovalIn: satRect).fill()
            } else {
                let ring = NSBezierPath(ovalIn: circleRect.insetBy(dx: 0.6, dy: 0.6))
                ring.lineWidth = 1.25
                ring.stroke()

                let sat = NSBezierPath(ovalIn: NSRect(x: dotX - 1.2, y: dotY - 1.2, width: 2.4, height: 2.4))
                sat.lineWidth = 1.1
                sat.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private func updateStatusIcon() {
        guard let button = statusItem.button else { return }
        let s = GrainSettings.shared
        let active = s.isEnabled && !overlay.isPausedForApp
        let image = makeMenuBarIcon(active: active)
        image.accessibilityDescription = "Matte"
        button.image = image
        button.title = ""
        button.alphaValue = active ? 1.0 : (overlay.isPausedForApp && s.isEnabled ? 0.72 : 0.45)
        if !s.isEnabled {
            button.toolTip = "Matte (Off) — ⌃⌥G to toggle"
        } else if overlay.isPausedForApp, let name = lastNonSelfApp?.name {
            button.toolTip = "Matte (Paused for \(name))"
        } else {
            button.toolTip = "Matte (On) — ⌃⌥G to toggle"
        }
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            controlsVC.syncFromSettings()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    @objc private func activeAppChanged(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let bid = app.bundleIdentifier,
              bid != Bundle.main.bundleIdentifier else { return }
        lastNonSelfApp = (bid, app.localizedName ?? bid)
        evaluateAutoPause()
        updateStatusIcon()
        if popover.isShown {
            controlsVC.syncFromSettings()
        }
    }

    @objc private func screensChanged() {
        overlay.syncWindows()
    }

    @objc private func systemWoke() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.overlay.syncWindows()
        }
    }

    @objc private func spaceChanged() {
        overlay.ensureOnTop()
    }

    private func registerGlobalHotkey() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            hotKeyHandler,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )
        let hotKeyID = EventHotKeyID(signature: OSType(0x4D41_5454), id: 1) // "MATT"
        RegisterEventHotKey(
            UInt32(kVK_ANSI_G),
            UInt32(controlKey | optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }
}

// MARK: - Entry Point

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
