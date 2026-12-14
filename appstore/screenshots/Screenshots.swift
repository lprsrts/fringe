// Mac App Store screenshots of the real app: drives AppState headlessly, solves each
// scene at final quality (or checks a puzzle's reference design and lets the reveal
// settle), renders FringeWindow in an offscreen NSWindow (never ordered front, made key or
// sent input) in the shot's light or dark appearance, and captures the whole window, title
// bar and toolbar included, with cacheDisplay at 2x. The capture is kept as it is in
// FRINGE_RAW_DIR for review, then set on a 2880 x 1800 page in the manner of Apple's own
// Mac App Store pages: the window with macOS corners, a hairline edge and a soft shadow,
// over a calm background made from its own blurred field image, under a short headline
// (and a quieter line) set with Core Text at full resolution. Written as opaque sRGB PNGs.
//
// Compiled together with the app sources (minus FringeMain.swift) by build.sh.
// usage: fringe-screenshots OUT_DIR [ONLY_PREFIX]
import AppKit
import CoreImage
import QuartzCore
import SwiftUI

// MARK: - Shots

struct Shot {
    var file: String
    /// The line above the window, and an optional quieter line under it.
    var headline: String
    var subline: String? = nil
    /// Dark or light appearance, for the window and the page around it.
    var dark: Bool
    var example: String = "lens"
    /// A puzzle to open with its reference solution, checked and revealed, instead of an example.
    var puzzle: String? = nil
    var method: SolverMethod = .fdtd
    var quantity: Quantity = .intensity
    var colormap: ColormapName? = nil
    var phaseDeg: Double? = nil
    var selection: @MainActor (AppState) -> SidebarItem = firstSource
    /// How the image meets the canvas: the domain grown or cropped to the canvas shape with
    /// the image following the window, or a fixed output aspect ratio.
    var fit: Fit = .grow
    /// Scrolls the inspector to the first offset at or past this many points from the top
    /// where both its top edge (the toolbar) and its bottom edge (the window's) fall between
    /// rows rather than through one.
    var inspectorFrom: CGFloat? = nil
    /// Closes the results panel under the canvas, which opens for scenes with detectors.
    var hideResults = false
    var prepare: (inout FringeDocument) -> Void = { _ in }

    enum Fit { case grow, crop, aspect(OutputAspect) }
}

/// The scene's first source in the sidebar.
@MainActor func firstSource(_ m: AppState) -> SidebarItem { m.scene.sources.first.map { .source($0.id) } ?? .illumination }

@MainActor let shots: [Shot] = [
    // A biconvex lens focusing a Gaussian beam (FDTD), with the source inspector.
    Shot(file: "01-lens-focus", headline: "Watch a lens focus light",
         subline: "A Gaussian beam, solved in the time domain with FDTD", dark: true,
         example: "lens", method: .fdtd, quantity: .intensity, colormap: .inferno,
         selection: firstSource, inspectorFrom: 0, prepare: { $0.display.showParaxialFocus = false }),
    // A photonic nanojet behind a glass cylinder (FEM), with the solver inspector.
    Shot(file: "02-nanojet-solvers", headline: "Three solvers, checked against exact solutions",
         subline: "A photonic nanojet behind a glass cylinder, solved with finite elements", dark: false,
         example: "mie_dielectric", method: .fem, quantity: .intensity, colormap: .plasma,
         selection: { _ in .simulation }, fit: .crop, inspectorFrom: 0),
    // Young's double slit in the phase of the field, weighted by its strength (MoM), with
    // the display inspector.
    Shot(file: "03-double-slit-phase", headline: "Interference, in the phase of the field",
         subline: "Young\u{2019}s double slit, solved with the method of moments", dark: true,
         example: "double_slit", method: .mom, quantity: .phase, colormap: .twilight, phaseDeg: 0,
         selection: { _ in .display }, fit: .crop, inspectorFrom: 0, prepare: { $0.display.phaseWeighted = true }),
    // A pair of silver nanocylinders (MoM), with one selected: silver's dispersion model.
    Shot(file: "04-silver-dispersion", headline: "Real metals, with their dispersion",
         subline: "Gold, silver, copper and aluminium as Lorentz\u{2013}Drude models", dark: false,
         example: "silver_dimer", method: .mom, quantity: .intensity, colormap: nil,
         selection: { m in m.scene.elements.first.map { .element($0.id) } ?? .illumination },
         inspectorFrom: SilverScroll.from, hideResults: true,
         prepare: { doc in
             // Closer in than the template, so the two cylinders and their gap read at a glance.
             doc.scene.domain.set(centerX: 0.5, centerY: 0, width: 3.2, height: 3.0)
             // Names that fit the sidebar.
             for (i, name) in ["Upper cylinder", "Lower cylinder"].enumerated() where i < doc.scene.elements.count {
                 doc.scene.elements[i].name = name
             }
         }),
    // The XOR gate solved with its reference design, checked: truth table, score and charts.
    Shot(file: "05-puzzle-xor", headline: "Twenty puzzles, scored by a full solve",
         subline: "An XOR gate made of light, checked case by case", dark: true,
         puzzle: "logic-xor"),
    // A Talbot carpet (FDTD) at a square output (about the canvas's own shape, so the
    // export fills it) of the largest size, with the output inspector.
    Shot(file: "06-export", headline: "Export images up to 16384 pixels",
         subline: "PNG in any aspect ratio, animation frames and the complex field", dark: false,
         example: "talbot", method: .fdtd, quantity: .intensity, colormap: .asympton,
         selection: { _ in .output }, fit: .aspect(.r1x1), prepare: { $0.output.longEdge = .custom(16384) }),
]

/// The silver shot's inspector offset (FRINGE_SILVER_SCROLL overrides it, for tuning).
enum SilverScroll {
    static var from: CGFloat { ProcessInfo.processInfo.environment["FRINGE_SILVER_SCROLL"].flatMap(Double.init).map { CGFloat($0) } ?? 250 }
}

/// Where the bare window captures go, for review (FRINGE_RAW_DIR, else target/...).
let rawDir = ProcessInfo.processInfo.environment["FRINGE_RAW_DIR"] ?? "target/appstore-screenshots/raw"

/// Window size in points, captured at 2x: exactly the 2880 x 1800 App Store size.
let windowSize = CGSize(width: 1440, height: 900)
/// The unified toolbar's height, which the panes scroll under.
let toolbarHeight: CGFloat = 52

/// The inspector's scroll view: the rightmost SwiftUI scroll view.
@MainActor func inspectorScrollView(_ root: NSView) -> NSScrollView? {
    findViews(root) { typeName($0) == "HostingScrollView" }
        .max { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX } as? NSScrollView
}

// MARK: - Entry

@main
enum Screenshots {
    static func main() {
        // Positional arguments come before the first option (the -Apple... defaults).
        let args = Array(CommandLine.arguments.prefix { !$0.hasPrefix("-") })
        guard args.count >= 2 else {
            FileHandle.standardError.write("usage: fringe-screenshots OUT_DIR [ONLY_PREFIX]\n".data(using: .utf8)!)
            exit(2)
        }
        setvbuf(stdout, nil, _IOLBF, 0)
        try? FileManager.default.createDirectory(atPath: rawDir, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        // Silent: no sound engine is built for the puzzle's reveal.
        LaunchOptions.sound = .off
        // The canvas draws the field on the CPU: a Metal layer is not captured offscreen.
        ViewportMode.override = .cpu
        // AppState restores and saves a document and puzzle progress in the standard
        // defaults (this harness's own domain); start clean.
        resetDefaults()
        _ = MainActor.assumeIsolated {
            Task {
                var failed = false
                for shot in shots where args.count < 3 || shot.file.hasPrefix(args[2]) {
                    do { try await render(shot, out: args[1]) } catch {
                        print("FAIL \(shot.file): \(error)"); failed = true
                    }
                }
                resetDefaults()
                exit(failed ? 1 : 0)
            }
        }
        RunLoop.main.run()
    }
}

/// Forgets every document, mode and puzzle progress the harness saved.
func resetDefaults() {
    let defaults = UserDefaults.standard
    for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("fringe.") {
        defaults.removeObject(forKey: key)
    }
    defaults.synchronize()
}

/// Draws as the active window, as in a screenshot of the app in use, without ever being
/// ordered front or made key.
final class OffscreenKeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

struct ShotError: Error, CustomStringConvertible { var description: String }

@MainActor func wait(_ seconds: Double, until done: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while !done() {
        if Date() > end { return false }
        try? await Task.sleep(for: .milliseconds(50))
    }
    return true
}

@MainActor func render(_ shot: Shot, out: String) async throws {
    Look.dark = shot.dark
    let appearance = NSAppearance(named: shot.dark ? .darkAqua : .aqua)
    NSApp.appearance = appearance
    resetDefaults()
    let model = AppState()
    var original = model.scene.domain.rect
    if let id = shot.puzzle {
        model.setMode(.puzzles, puzzle: id)
        guard let puzzle = model.activePuzzle else { throw ShotError(description: "no puzzle \(id)") }
        // The puzzle's own reference solution, as a player would have placed it.
        let doc = AppState.puzzleDocument(puzzle, design: puzzle.reference, display: model.document.display)
        model.replaceDocument(doc, selection: .illumination)
    } else {
        guard let info = model.examples.first(where: { $0.name == shot.example }) else { throw ShotError(description: "no example \(shot.example)") }
        model.loadExample(info)
        // The example's domain; with the Window aspect its height follows the canvas.
        original = model.scene.domain.rect
        model.edit("Prepare") { doc in
            doc.scene.solver.method = shot.method
            doc.display.quantity = shot.quantity
            if let colormap = shot.colormap { doc.display.colormap = colormap }
            if let phase = shot.phaseDeg { doc.display.phaseDeg = phase }
            doc.display.showParaxialFocus = true
            if case .aspect(let aspect) = shot.fit { doc.output.aspect = aspect } else { doc.output.aspect = .window }
            shot.prepare(&doc)
        }
        model.selection = shot.selection(model)
    }
    if shot.hideResults { model.isResultsPresented = false }

    let host = NSHostingView(rootView: FringeWindow().environment(model))
    host.sceneBridgingOptions = [.toolbars, .title]
    let window = OffscreenKeyWindow(
        contentRect: NSRect(origin: .zero, size: windowSize),
        styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
        backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = appearance
    window.toolbarStyle = .unified
    window.title = "Fringe"
    window.contentView = host
    window.setContentSize(windowSize)
    // Never ordered front: the window lives offscreen and is only drawn into a bitmap.

    _ = await wait(10) { model.containerSize.width > 0 }
    try? await Task.sleep(for: .milliseconds(400))
    let canvas = model.containerSize
    let canvasAspect = Double(canvas.width / canvas.height)
    if shot.puzzle != nil {
        try await checkPuzzle(model)
    } else {
        try await solveFinal(model, shot: shot, original: original, canvasAspect: canvasAspect)
    }
    if let from = shot.inspectorFrom, let sv = inspectorScrollView(host), let doc = sv.documentView, let docLayer = doc.layer,
       let root = host.window?.contentView?.superview?.layer {
        func leaves(_ l: CALayer) -> [CALayer] { (l.sublayers ?? []).flatMap { [$0] + leaves($0) } }
        // Text, controls and separators, in window coordinates at the current (top) scroll.
        let parts = leaves(docLayer).filter { !$0.isHidden && ($0.contents != nil || $0.backgroundColor != nil) }
            .map { root.convert($0.bounds, from: $0) }.filter { $0.height < 40 && $0.width < 300 }
        let clip = sv.contentView, origin = clip.bounds.origin
        doc.scrollToVisible(NSRect(x: 0, y: doc.isFlipped ? doc.bounds.maxY - 1 : 0, width: 1, height: 1))
        let maxScroll = Int(abs(clip.bounds.origin.y - origin.y).rounded(.down))
        let top = windowSize.height - toolbarHeight
        let start = min(maxScroll, max(0, Int(from)))
        if ProcessInfo.processInfo.environment["FRINGE_DEBUG_SCROLL"] != nil {
            for r in parts {
                let q = r.offsetBy(dx: 0, dy: CGFloat(start)).insetBy(dx: 0, dy: -2)
                if (q.minY < top && q.maxY > top) || (q.minY < 0 && q.maxY > 0) { print("  straddles at \(start): \(r)") }
            }
        }
        let scroll = (Array(start...maxScroll) + Array((0..<start).reversed())).first { s in
            parts.allSatisfy { r in
                let r = r.offsetBy(dx: 0, dy: CGFloat(s)).insetBy(dx: 0, dy: -2)
                return !(r.minY < top && r.maxY > top) && !(r.minY < 0 && r.maxY > 0)
            }
        } ?? 0
        clip.scroll(to: NSPoint(x: origin.x, y: origin.y + CGFloat(doc.isFlipped ? scroll : -scroll)))
        sv.reflectScrolledClipView(clip)
        print("  \(shot.file): inspector scrolled \(scroll) of \(maxScroll) pt")
    }
    try? await Task.sleep(for: .seconds(1.5))
    print("\(shot.file): \(model.caption.map(MathTypesetter.plain) ?? "-") container=\(model.containerSize)")

    let windowImage = try captureWindow(window)
    let raw = try flatten(windowImage)
    try writePNG(raw, to: "\(rawDir)/\(shot.file).png")
    try writePNG(try composite(raw, shot: shot, canvas: lastCanvasRect), to: "\(out)/\(shot.file).png")
    window.contentView = nil
    window.close()
}

/// Fits the domain to the canvas as the shot asks and runs the final solve.
@MainActor func solveFinal(_ model: AppState, shot: Shot, original: RectUm, canvasAspect: Double) async throws {
    switch shot.fit {
    case .grow:
        model.edit("Fill Canvas") { doc in doc.scene.domain.set(doc.scene.domain.rect.grown(toAspect: canvasAspect)) }
    case .crop:
        // Rounded to values a user would type: the width down to 0.1 µm.
        crop(model, original: original, width: (min(original.width, original.height * canvasAspect) * 10).rounded(.down) / 10,
             canvasAspect: canvasAspect)
    case .aspect: break
    }
    try await runFinal(model, shot: shot)
    // The field is sampled on nodes from the domain's lower-left corner, so up to one node
    // spacing at the top and right edges is left uncovered and shows the canvas's dark
    // letterbox: a seam under the light toolbar. Narrow the crop to a whole number of node
    // spacings whose height (at the canvas shape) is also within a quarter point of whole
    // ones, so no pixel row or column of letterbox is left, and solve again.
    if case .crop = shot.fit, let g = model.solver.shown?.info.grid, g.dxUm > 0 {
        let rect = model.scene.domain.rect, points = Double(model.containerSize.height)
        func gap(_ length: Double) -> Double { let n = length / g.dxUm + 1e-9; return (n - n.rounded(.down)) * g.dxUm }
        func seam(_ w: Double) -> Double { max(gap(w), gap(w / canvasAspect)) * points * canvasAspect / w }
        if seam(rect.width) > 0.25 {
            let most = Int((rect.width / g.dxUm + 1e-9).rounded(.down))
            let pick = (0..<max(1, most * 15 / 100)).map { Double(most - $0) * g.dxUm }.first { seam($0) < 0.25 }
            if let w = pick {
                print("  \(shot.file): width \(rect.width) -> \(w) µm (\(Int((w / g.dxUm).rounded())) node spacings of \(g.dxUm) µm), so the field fills the canvas")
                crop(model, original: original, width: w, canvasAspect: canvasAspect)
                try await runFinal(model, shot: shot)
            } else {
                print("  \(shot.file): warning: the field leaves a \(seam(rect.width)) pt seam (dx \(g.dxUm) µm, grid \(g.nx) x \(g.ny))")
            }
        }
        if let g2 = model.solver.shown?.info.grid {
            let r = model.scene.domain.rect
            print("  \(shot.file): field reaches \((r.xMax - g2.x0Um - Double(g2.nx - 1) * g2.dxUm) * points / r.height) pt short of the right, \((r.yMax - g2.y0Um - Double(g2.ny - 1) * g2.dxUm) * points / r.height) pt short of the top")
        }
    }
    let rendered = await wait(60) { model.isViewportCurrent }
    guard rendered else { throw ShotError(description: "render did not finish") }
}

/// The original domain cropped to `width` at the canvas shape, on its input side.
@MainActor func crop(_ model: AppState, original r: RectUm, width: Double, canvasAspect: Double) {
    model.edit("Fill Canvas") { doc in
        let height = width / canvasAspect
        // Light runs along +x: keep the input side, where the source and the optics are.
        // The centre rounded to 0.05 µm.
        let centerX = ((r.xMin + width / 2) * 20).rounded() / 20, centerY = (((r.yMin + r.yMax) / 2) * 20).rounded() / 20
        doc.scene.domain.set(centerX: centerX, centerY: centerY, width: width, height: height)
    }
}

/// Runs the final solve and waits for it.
@MainActor func runFinal(_ model: AppState, shot: Shot) async throws {
    try? await Task.sleep(for: .milliseconds(300))
    // Wait for the automatic preview to settle, then run the final solve.
    _ = await wait(120) { !model.solver.isRunning }
    model.runFinal()
    var lastLog = Date()
    let solved = await wait(900) {
        if Date().timeIntervalSince(lastLog) > 10 {
            lastLog = Date()
            print("  \(shot.file): \(model.solver.status.title) running=\(model.solver.isRunning) canFinal=\(model.solver.canRunFinal) domain=\(model.scene.domain.rect)")
        }
        if model.solver.status.title.contains("failed") { return true }
        // A Run Final asked for while a preview still ran can be dropped: ask again once
        // the solver is idle and the final result is still missing.
        if !model.solver.isRunning, model.solver.canRunFinal, model.solver.shown?.quality != .final {
            model.runFinal()
        }
        guard let shown = model.solver.shown else { return false }
        return shown.quality == .final && !model.solver.isRunning && !model.solver.isShownStale
    }
    guard solved, model.solver.shown?.quality == .final, !model.solver.isShownStale else { throw ShotError(description: "final solve did not finish: \(model.solver.status.title)") }
}

/// Checks the open puzzle and lets the reveal finish, so the window shows the settled
/// result: the truth table, the score and stars, and the charts.
@MainActor func checkPuzzle(_ model: AppState) async throws {
    _ = await wait(120) { !model.solver.isRunning }
    model.checkPuzzle()
    let checked = await wait(900) { !model.puzzles.isChecking }
    guard checked, model.isPuzzleCheckCurrent else {
        throw ShotError(description: "check did not finish: \(model.puzzles.session?.checkError ?? "-")")
    }
    _ = await wait(20) { !model.reveal.isActive }
    model.reveal.skip()
    // Show a bright case: A on, B off. The checked fields are combined at once, no solve.
    model.setPuzzleInput(1, on: false)
    try? await Task.sleep(for: .milliseconds(300))
    let rendered = await wait(60) { model.isViewportCurrent }
    guard rendered else { throw ShotError(description: "render did not finish") }
}

// MARK: - Capture

func findViews(_ root: NSView, where test: (NSView) -> Bool) -> [NSView] {
    (test(root) ? [root] : []) + root.subviews.flatMap { findViews($0, where: test) }
}

func typeName(_ v: Any) -> String { String(describing: type(of: v)) }

/// renderInContext (what cacheDisplay uses) cannot draw Liquid Glass: backdrop layers
/// blank their whole parent, and colour-matrix filters, which SwiftUI uses to tint its
/// white chrome, are ignored. Hide the backdrops and bake each matrix into its layer.
@MainActor enum Bake {
    static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

    static func isVibrant(_ f: AnyObject) -> Bool { (f.value(forKey: "type") as? String)?.hasPrefix("vibrantColorMatrix") ?? false }

    static func matrix(_ f: AnyObject) -> [Float]? {
        guard let t = f.value(forKey: "type") as? String, t == "colorMatrix" || t.hasPrefix("vibrantColorMatrix"),
              let v = f.value(forKey: "inputColorMatrix") as? NSValue else { return nil }
        var m = [Float](repeating: 0, count: 20)
        m.withUnsafeMutableBytes { v.getValue($0.baseAddress!, size: 80) }
        return m
    }

    static func apply(_ m: [Float], _ c: [CGFloat]) -> [CGFloat] {
        let r = Float(c[0]), g = Float(c[1]), b = Float(c[2]), a = Float(c[3])
        return (0..<4).map { i in
            CGFloat(min(1, max(0, m[i*5]*r + m[i*5+1]*g + m[i*5+2]*b + m[i*5+3]*a + m[i*5+4])))
        }
    }

    /// What a vibrant fill tints: the glass behind the layer, about this grey.
    static var backdrop: [CGFloat] { Look.dark ? [0.16, 0.16, 0.17, 1] : [0.93, 0.93, 0.94, 1] }

    /// A plain colour matrix recolours the layer's own pixels. A vibrant matrix is an
    /// identity plus a lift that on screen applies to the glass behind: a fill (a grouped
    /// form row, a track) becomes the lifted backdrop masked by the fill's alpha. (Vibrant
    /// text and symbols, drawn as black masks, are mapped to label greys in `run`.)
    static func filtered(_ m: [Float], vibrant: Bool, _ c: [CGFloat]) -> [CGFloat] {
        guard vibrant else { return apply(m, c) }
        let o = apply(m, backdrop)
        return [o[0], o[1], o[2], c[3] * (o[3] > 0 ? o[3] : 0)]
    }

    static func color(_ m: [Float], vibrant: Bool, _ color: CGColor?) -> CGColor? {
        guard let color, let rgb = color.converted(to: srgb, intent: .defaultIntent, options: nil),
              let c = rgb.components, c.count == 4 else { return color }
        let o = filtered(m, vibrant: vibrant, c)
        return CGColor(srgbRed: o[0], green: o[1], blue: o[2], alpha: o[3])
    }

    /// Every drawn pixel of `layer` and the layers below it, white at its own coverage.
    static func whiten(_ layer: CALayer, scale: CGFloat) {
        for s in layer.sublayers ?? [] { whiten(s, scale: scale) }
        guard !layer.isHidden, layer.contents != nil, layer.bounds.width >= 1, layer.bounds.height >= 1 else { return }
        let w = Int(ceil(layer.bounds.width * scale)), h = Int(ceil(layer.bounds.height * scale))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        let savedBG = layer.backgroundColor, savedSubs = layer.sublayers, savedFilters = layer.filters
        layer.backgroundColor = nil; layer.sublayers = nil; layer.filters = nil
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.translateBy(x: -layer.bounds.minX, y: -layer.bounds.minY)
        layer.render(in: ctx)
        layer.backgroundColor = savedBG; layer.sublayers = savedSubs; layer.filters = savedFilters
        let p = ctx.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
        for i in 0..<(w * h) { p[i*4] = p[i*4+3]; p[i*4+1] = p[i*4+3]; p[i*4+2] = p[i*4+3] }
        let baked = CALayer()
        baked.frame = layer.frame
        baked.contents = ctx.makeImage()
        baked.contentsScale = scale
        baked.contentsGravity = .resize
        layer.superlayer?.insertSublayer(baked, above: layer)
        layer.isHidden = true
    }

    static func hideBackdrops(_ layer: CALayer) {
        if typeName(layer).contains("Backdrop") { layer.isHidden = true }
        for s in layer.sublayers ?? [] { hideBackdrops(s) }
    }

    /// Hides the large glass shapes and tints of a pane (it is painted flat instead).
    static func hideGlassTint(_ layer: CALayer) {
        let name = typeName(layer)
        let big = layer.bounds.width >= 200 && layer.bounds.height >= 200
        let tint = layer.backgroundColor != nil && (layer.filters ?? []).contains { isVibrant($0 as AnyObject) }
        if big && (name == "CAChameleonLayer" || name == "CASDFLayer" || name == "SDFLayer" || tint) {
            layer.isHidden = true
            return
        }
        for s in layer.sublayers ?? [] { hideGlassTint(s) }
    }

    /// Window regions (points, origin bottom-left) for the label levels below.
    static var sidebarMaxX: CGFloat = 0
    static var toolbarMinY: CGFloat = .infinity

    /// The grey a vibrant label shows on screen, from the lift of its matrix: about 0.95 for
    /// primary text, 0.3 for secondary, 0.2 for tertiary and 0.08 for quaternary. The
    /// sidebar and the toolbar draw their primary labels at the lower lifts over brighter
    /// glass, so they map higher there.
    static func labelGray(lift: CGFloat, in rect: CGRect) -> CGFloat {
        if !Look.dark { return lightLabelGray(lift: lift, in: rect) }
        if rect.minY >= toolbarMinY { return 0.92 }
        if rect.maxX <= sidebarMaxX + 1 {
            switch lift {
            case 0.5...: return 0.92
            case 0.25...: return 0.86
            case 0.15...: return 0.56
            default: return 0.40
            }
        }
        switch lift {
        case 0.5...: return 0.92
        case 0.25...: return 0.56
        case 0.15...: return 0.42
        default: return 0.30
        }
    }

    /// The same in the light appearance, where labels are dark over pale glass.
    static func lightLabelGray(lift: CGFloat, in rect: CGRect) -> CGFloat {
        if rect.minY >= toolbarMinY { return 0.12 }
        switch abs(lift) {
        case 0.5...: return 0.10
        case 0.25...: return 0.45
        case 0.15...: return 0.55
        default: return 0.70
        }
    }

    /// Bakes each colour matrix into its layer and every layer below it, since a filter on
    /// a container recolours what its sublayers draw too.
    /// The accent (blue, in the shot's appearance) that sidebar icons, switches and slider fills show
    /// in an active window.
    static var accent: [CGFloat] { Look.dark ? [10 / 255, 132 / 255, 1, 1] : [0, 122 / 255, 1, 1] }
    static var accentColor: CGColor { CGColor(srgbRed: accent[0], green: accent[1], blue: accent[2], alpha: 1) }

    static func run(_ layer: CALayer, scale: CGFloat, inherited: (m: [Float], vibrant: Bool)? = nil) {
        let filters = layer.filters ?? []
        // A matrix can also come as the compositing filter (vibrant symbols: the sidebar icons).
        var sidebarIcon = false
        if let comp = layer.compositingFilter as? NSObject, let filterClass = NSClassFromString("CAFilter"),
           comp.isKind(of: filterClass), matrix(comp) != nil, layer.convert(layer.bounds, to: nil).maxX <= sidebarMaxX + 1 {
            layer.compositingFilter = nil
            layer.filters = filters + [comp]
            sidebarIcon = typeName(layer) == "ImageLayer"
        }
        let own = (layer.filters ?? []).first(where: { matrix($0 as AnyObject) != nil })
        let current = own.flatMap { f in matrix(f as AnyObject).map { (m: $0, vibrant: isVibrant(f as AnyObject)) } } ?? inherited
        for s in layer.sublayers ?? [] { run(s, scale: scale, inherited: current) }
        guard let (m, vibrant) = current else { return }
        layer.backgroundColor = color(m, vibrant: vibrant, layer.backgroundColor)
        if layer.borderWidth > 0 { layer.borderColor = color(m, vibrant: vibrant, layer.borderColor) }
        if let shape = layer as? CAShapeLayer {
            shape.fillColor = color(m, vibrant: vibrant, shape.fillColor)
            shape.strokeColor = color(m, vibrant: vibrant, shape.strokeColor)
        }
        if layer.contents != nil, layer.bounds.width >= 1, layer.bounds.height >= 1 {
            let w = Int(ceil(layer.bounds.width * scale)), h = Int(ceil(layer.bounds.height * scale))
            if let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                let savedBG = layer.backgroundColor, savedSubs = layer.sublayers, savedFilters = layer.filters
                layer.backgroundColor = nil; layer.sublayers = nil; layer.filters = nil
                // Render top-down, the way the layer's contents are stored.
                ctx.translateBy(x: 0, y: CGFloat(h))
                ctx.scaleBy(x: scale, y: -scale)
                ctx.translateBy(x: -layer.bounds.minX, y: -layer.bounds.minY)
                layer.render(in: ctx)
                layer.backgroundColor = savedBG; layer.sublayers = savedSubs; layer.filters = savedFilters
                let p = ctx.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
                let rect = layer.convert(layer.bounds, to: nil)
                // Sidebar symbols: a tinting matrix (not an identity plus a lift) over a faint mask.
                let symbol = sidebarIcon || (vibrant && m[0] < 0.9)
                let gray = symbol ? (Look.dark ? 0.72 : 0.35) : vibrant ? labelGray(lift: CGFloat(m[4]), in: rect) : 0
                var maxAlpha: CGFloat = 0
                if symbol { for i in 0..<(w * h) { maxAlpha = max(maxAlpha, CGFloat(p[i*4+3]) / 255) } }
                let alphaGain = symbol && maxAlpha > 0 ? 1 / maxAlpha : 1
                for i in 0..<(w * h) {
                    let a = CGFloat(p[i*4+3]) / 255
                    guard a > 0 else { continue }
                    let c = [CGFloat(p[i*4]) / 255 / a, CGFloat(p[i*4+1]) / 255 / a, CGFloat(p[i*4+2]) / 255 / a, a]
                    // Vibrant text and symbols are drawn as black masks; on screen the glass
                    // behind shows through them, lifted to the label's level.
                    let o = sidebarIcon ? [accent[0], accent[1], accent[2], min(1, a * alphaGain)]
                        : vibrant && c[0] + c[1] + c[2] < 1.5 ? [gray, gray, gray, min(1, a * alphaGain)] : filtered(m, vibrant: vibrant, c)
                    p[i*4] = UInt8((o[0] * o[3] * 255).rounded()); p[i*4+1] = UInt8((o[1] * o[3] * 255).rounded())
                    p[i*4+2] = UInt8((o[2] * o[3] * 255).rounded()); p[i*4+3] = UInt8((o[3] * 255).rounded())
                }
                if symbol || typeName(layer) == "ImageLayer", let superlayer = layer.superlayer {
                    // Symbol image layers redraw their own contents; show the baked image in
                    // a plain layer next to it instead.
                    let baked = CALayer()
                    baked.frame = layer.frame
                    baked.contents = ctx.makeImage()
                    baked.contentsScale = scale
                    baked.contentsGravity = .resize
                    superlayer.insertSublayer(baked, above: layer)
                    layer.isHidden = true
                } else {
                    layer.contents = ctx.makeImage()
                    layer.contentsScale = scale
                    layer.contentsGravity = .resize
                    layer.contentsRect = CGRect(x: 0, y: 0, width: 1, height: 1)
                    layer.contentsCenter = CGRect(x: 0, y: 0, width: 1, height: 1)
                }
            }
        }
        if own != nil { layer.filters = (layer.filters ?? []).filter { matrix($0 as AnyObject) == nil } }
    }
}

// Colours of the parts of the window that are Liquid Glass and so cannot be captured.
/// The appearance of the shot being rendered, and the colours that follow it.
@MainActor enum Look {
    static var dark = true
    static func rgb(_ d: (CGFloat, CGFloat, CGFloat), _ l: (CGFloat, CGFloat, CGFloat)) -> CGColor {
        let c = dark ? d : l
        return CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
    }
}
@MainActor var windowBase: CGColor { Look.rgb((0.110, 0.110, 0.118), (0.925, 0.925, 0.930)) }
@MainActor var inspectorFill: CGColor { Look.rgb((0.137, 0.137, 0.145), (0.965, 0.965, 0.968)) }
@MainActor var platterSelected: CGColor { Look.rgb((0.36, 0.36, 0.38), (1, 1, 1)) }
@MainActor var rowSelected: CGColor { Look.rgb((0.27, 0.27, 0.29), (0.84, 0.84, 0.855)) }
@MainActor var segmentLabel: NSColor { Look.dark ? NSColor(white: 0.62, alpha: 1) : NSColor(white: 0.35, alpha: 1) }
@MainActor var segmentSelectedLabel: NSColor { Look.dark ? .white : NSColor(white: 0.1, alpha: 1) }

/// The canvas of the last capture, in window points (origin bottom-left).
@MainActor var lastCanvasRect = CGRect.zero

/// Captures the whole window (title bar, toolbar, sidebar, canvas, inspector) at 2x and
/// paints in what renderInContext leaves out: the selected sidebar row, the prominent
/// Export button, the selected toolbar segment and the traffic lights.
@MainActor func captureWindow(_ window: NSWindow) throws -> CGImage {
    let scale: CGFloat = 2
    guard let frameView = window.contentView?.superview, let rootLayer = frameView.layer else {
        throw ShotError(description: "no frame view")
    }
    frameView.layoutSubtreeIfNeeded()
    frameView.displayIfNeeded()
    let size0 = frameView.bounds.size
    let all = findViews(frameView) { _ in true }
    func rect(_ v: NSView) -> CGRect { v.convert(v.bounds, to: nil) } // window coords, origin bottom-left

    // Gather what has to be painted before the glass is stripped.
    let glass = all.filter { typeName($0) == "NSGlassEffectView" }
    let panes = glass.filter { $0.frame.height > 300 }.map(rect).sorted { $0.minX < $1.minX }
    // The prominent Export button: the one toolbar item that is not on a glass capsule.
    func onGlass(_ v: NSView) -> Bool { v.superview.map { typeName($0) == "NSGlassEffectView" || onGlass($0) } ?? false }
    let exportButton = all.first { v in
        typeName(v).hasPrefix("ToolbarItemHostingView") && rect(v).width > 60 && rect(v).width < 120
            && rect(v).minY > windowSize.height - 60 && !onGlass(v)
    }
    let selectedRows = all.filter { v in
        typeName(v) == "NSVisualEffectView" && v.superview.map(typeName) == "ListTableRowView"
    }
    for v in selectedRows { v.isHidden = true }
    // The window's own material and the split-view shadows draw as opaque grey offscreen.
    for v in all where (typeName(v) == "NSVisualEffectView" && v.superview === frameView) || typeName(v) == "_NSSplitViewShadowView" {
        v.isHidden = true
    }

    Bake.hideBackdrops(rootLayer)
    Bake.sidebarMaxX = panes.first?.maxX ?? 0
    Bake.toolbarMinY = size0.height - toolbarHeight
    // Inspector content scrolled under the toolbar is hidden there on screen by the scroll
    // edge effect; offscreen it would draw over the toolbar, so clip it at the toolbar.
    if let sv = inspectorScrollView(frameView), let clipLayer = sv.contentView.layer {
        let mask = CALayer()
        mask.frame = clipLayer.convert(CGRect(x: 0, y: 0, width: size0.width, height: size0.height - toolbarHeight), from: rootLayer)
        mask.backgroundColor = CGColor(gray: 1, alpha: 1)
        clipLayer.mask = mask
    }
    Bake.run(rootLayer, scale: scale)

    // Switches that are on and the filled part of slider tracks show the accent, as in an
    // active window; offscreen their fills are vibrant greys.
    func sublayers(_ l: CALayer) -> [CALayer] { (l.sublayers ?? []).flatMap { [$0] + sublayers($0) } }
    for v in all where typeName(v) == "PlatformSwitch" {
        guard let layer = v.layer else { continue }
        let r = rect(v)
        let filled = sublayers(layer).filter { $0.backgroundColor != nil }
        let tracks = filled.filter { abs($0.bounds.width - r.width) < 2 && abs($0.bounds.height - r.height) < 2 }
        guard let knob = filled.first(where: { $0.bounds.width < r.width * 0.8 }) else { continue }
        // A new accent track over the switch's own tracks, which AppKit redraws over any
        // colour set on their layers.
        guard knob.convert(knob.bounds, to: nil).midX > r.midX, let track = tracks.last, let parent = knob.superlayer,
              let at = parent.sublayers?.firstIndex(where: { $0.frame == knob.frame }) else { continue }
        let fill = CALayer()
        fill.frame = parent.convert(track.bounds, from: track)
        fill.cornerRadius = max(track.cornerRadius, fill.frame.height / 2)
        fill.cornerCurve = .continuous
        fill.backgroundColor = Bake.accentColor
        parent.insertSublayer(fill, at: UInt32(at))
        // The knob draws below the new track offscreen: set a white knob on top.
        let thumb = CALayer()
        thumb.frame = knob.frame
        thumb.cornerRadius = knob.frame.height / 2
        thumb.cornerCurve = .continuous
        thumb.backgroundColor = CGColor(gray: 1, alpha: 1)
        parent.insertSublayer(thumb, above: fill)
    }
    for l in [rootLayer] + sublayers(rootLayer) {
        let kids = (l.sublayers ?? []).filter { !$0.isHidden && $0.backgroundColor != nil }
        for track in kids where track.frame.height >= 2 && track.frame.height <= 8 && track.frame.width >= 60 {
            guard let knob = kids.first(where: { k in
                k !== track && (k.filters ?? []).isEmpty && (12...30).contains(k.frame.width) && (12...30).contains(k.frame.height)
                    && abs(k.frame.midY - track.frame.midY) < 3 && k.frame.midX >= track.frame.minX && k.frame.midX <= track.frame.maxX
            }) else { continue }
            let fill = CALayer()
            fill.frame = CGRect(x: track.frame.minX, y: track.frame.minY, width: knob.frame.midX - track.frame.minX, height: track.frame.height)
            fill.cornerRadius = track.cornerRadius
            fill.cornerCurve = track.cornerCurve
            fill.backgroundColor = Bake.accentColor
            // Below the knob (and its shadow) but above the track and any fill drawn on it.
            let at = (l.sublayers ?? []).firstIndex { $0.frame == knob.frame } ?? (l.sublayers ?? []).count
            l.insertSublayer(fill, at: UInt32(at))
        }
    }

    // Paint glass shapes in place, inside the view tree, below the controls drawn on them.
    // (The sidebar and inspector panes themselves are drawn by the capture as flat dark
    // panels; a floating Liquid Glass sidebar cannot be reproduced offscreen.)
    func underlay(_ host: NSView, frame: CGRect, color: CGColor, radius: CGFloat) {
        guard let layer = host.layer else { return }
        let fill = CALayer()
        fill.frame = frame
        fill.backgroundColor = color
        fill.cornerRadius = radius
        fill.cornerCurve = .continuous
        layer.insertSublayer(fill, at: 0)
    }
    // The canvas, between the sidebar and the inspector and under the toolbar: the page
    // behind the window is made from it.
    if let first = panes.first, let last = panes.last, panes.count > 1 {
        lastCanvasRect = CGRect(x: first.maxX, y: 0, width: last.minX - first.maxX, height: size0.height - toolbarHeight)
    } else {
        lastCanvasRect = CGRect(x: 0, y: 0, width: size0.width, height: size0.height - toolbarHeight)
    }
    let paneViews = glass.filter { $0.frame.height > 300 }.sorted { rect($0).minX < rect($1).minX }
    for pane in paneViews { if let l = pane.layer { Bake.hideGlassTint(l) } }
    if paneViews.count > 1, let inspector = paneViews.last {
        underlay(inspector, frame: inspector.bounds, color: inspectorFill, radius: 0)
    }
    for v in selectedRows {
        if let row = v.superview { underlay(row, frame: v.frame, color: rowSelected, radius: 10) }
    }
    // The prominent button's accent capsule is glass too, and its title and glyph, which
    // on screen are white over it, come out tinted: set them white.
    if let exportButton {
        if let l = exportButton.layer { Bake.whiten(l, scale: 2) }
        let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB)!.cgColor
        underlay(exportButton, frame: exportButton.bounds, color: accent, radius: exportButton.bounds.height / 2)
    }

    let size = frameView.bounds.size
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
        throw ShotError(description: "no bitmap")
    }
    rep.size = size
    frameView.cacheDisplay(in: frameView.bounds, to: rep)
    guard let ui = rep.cgImage else { throw ShotError(description: "capture failed") }

    let w = Int(size.width * scale), h = Int(size.height * scale)
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: Bake.srgb,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw ShotError(description: "no context") }
    ctx.scaleBy(x: scale, y: scale)
    let bounds = CGRect(origin: .zero, size: size)
    ctx.setFillColor(windowBase); ctx.fill(bounds)

    ctx.draw(ui, in: bounds)

    /// The colour of the capture at a point (window coordinates).
    func sample(_ p: CGPoint) -> CGColor {
        var px = [UInt8](repeating: 0, count: 4)
        let c = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: Bake.srgb,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(ui, in: CGRect(x: -p.x * scale, y: -p.y * scale, width: CGFloat(ui.width), height: CGFloat(ui.height)))
        return CGColor(srgbRed: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
    }

    // The selected segment of the toolbar's solver picker is a glass platter, and its label
    // is drawn on the glass: both are set again on top of the capture.
    for seg in all where typeName(seg) == "SwiftUISegmentedControl" && rect(seg).minY > size.height - 52 {
        guard let control = findViews(seg, where: { $0 is NSSegmentedControl }).first as? NSSegmentedControl else { continue }
        let r = rect(seg)
        let n = max(1, control.segmentCount), i = max(0, control.selectedSegment)
        let inner = r.insetBy(dx: 4, dy: 4)
        let segW = inner.width / CGFloat(n)
        let pill = CGRect(x: inner.minX + CGFloat(i) * segW, y: inner.minY, width: segW, height: inner.height)
        func drawLabel(_ k: Int, in box: CGRect, color: NSColor) {
            let attr = NSAttributedString(string: control.label(forSegment: k) ?? "", attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: color,
            ])
            let line = CTLineCreateWithAttributedString(attr)
            let b = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
            ctx.textPosition = CGPoint(x: box.midX - b.width / 2 - b.minX, y: box.midY - 4.5)
            CTLineDraw(line, ctx)
        }
        // The unselected labels draw at varying greys offscreen: set them again at one grey,
        // over the capsule's own colour.
        for k in 0..<n where k != i {
            let box = CGRect(x: inner.minX + CGFloat(k) * segW, y: inner.minY, width: segW, height: inner.height)
            let probe = CGPoint(x: k == 0 ? box.maxX - 2 : box.minX + 2, y: box.midY)
            ctx.setFillColor(sample(probe))
            ctx.fill(box.insetBy(dx: 3, dy: 3))
            drawLabel(k, in: box, color: segmentLabel)
        }
        ctx.setFillColor(platterSelected)
        ctx.addPath(CGPath(roundedRect: pill, cornerWidth: pill.height / 2, cornerHeight: pill.height / 2, transform: nil)); ctx.fillPath()
        drawLabel(i, in: pill, color: segmentSelectedLabel)
    }

    // Traffic lights as in an active window (offscreen they draw as inactive grey).
    let lights: [String: (CGColor, CGColor)] = [
        "_NSThemeCloseWidget": (CGColor(srgbRed: 1.0, green: 0.373, blue: 0.341, alpha: 1), CGColor(srgbRed: 0.88, green: 0.27, blue: 0.24, alpha: 1)),
        "_NSThemeWidget": (CGColor(srgbRed: 0.996, green: 0.737, blue: 0.180, alpha: 1), CGColor(srgbRed: 0.87, green: 0.62, blue: 0.13, alpha: 1)),
        "_NSThemeZoomWidget": (CGColor(srgbRed: 0.157, green: 0.784, blue: 0.251, alpha: 1), CGColor(srgbRed: 0.10, green: 0.66, blue: 0.19, alpha: 1)),
    ]
    for v in all {
        guard let (fill, rim) = lights[typeName(v)] else { continue }
        let r = rect(v).insetBy(dx: 0.5, dy: 0.5)
        ctx.setFillColor(fill); ctx.fillEllipse(in: r)
        ctx.setStrokeColor(rim); ctx.setLineWidth(0.5); ctx.strokeEllipse(in: r)
    }
    guard let image = ctx.makeImage() else { throw ShotError(description: "compose window failed") }
    return image
}

// MARK: - Output

/// The window as an opaque sRGB image: App Store Connect rejects an alpha channel.
@MainActor func flatten(_ window: CGImage) throws -> CGImage {
    let w = window.width, h = window.height
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: Bake.srgb,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw ShotError(description: "no canvas") }
    let full = CGRect(x: 0, y: 0, width: w, height: h)
    ctx.setFillColor(windowBase); ctx.fill(full)
    ctx.draw(window, in: full)
    guard let image = ctx.makeImage() else { throw ShotError(description: "flatten failed") }
    return image
}

// MARK: - Page

/// The page layout, in pixels of the 2880 x 1800 image (origin top-left for reading):
/// the same for every shot, so the set reads as one family.
enum Page {
    static let size = CGSize(width: 2880, height: 1800)
    /// The window is drawn at this fraction of its 2x capture.
    /// (0.68: a 1958 x 1224 window, which floats with room below it for its shadow.)
    static let windowScale: CGFloat = 0.68
    static var windowSize: CGSize { CGSize(width: size.width * windowScale, height: size.height * windowScale) }
    /// The window's top edge, from the top of the page.
    static let windowTop: CGFloat = 338
    /// macOS window corner radius (points) for a window with a toolbar.
    static let cornerRadius: CGFloat = 26
    static let headlineSize: CGFloat = 80
    static let sublineSize: CGFloat = 40
    /// Baselines, from the top of the page.
    static let headlineBaseline: CGFloat = 178
    static let sublineBaseline: CGFloat = 248
}

/// The window, with macOS corners, a hairline edge and a soft shadow, on a calm page made
/// from its own field image, under the shot's headline.
@MainActor func composite(_ window: CGImage, shot: Shot, canvas: CGRect) throws -> CGImage {
    let W = Int(Page.size.width), H = Int(Page.size.height)
    guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: Bake.srgb,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw ShotError(description: "no page") }
    ctx.interpolationQuality = .high
    let page = CGRect(origin: .zero, size: Page.size)
    ctx.draw(try background(window, dark: shot.dark, canvas: canvas), in: page)

    // The window, centred, its top edge on the grid line.
    let ws = Page.windowSize
    let frame = CGRect(x: (Page.size.width - ws.width) / 2, y: Page.size.height - Page.windowTop - ws.height,
                       width: ws.width, height: ws.height)
    let radius = Page.cornerRadius * 2 * Page.windowScale
    let shape = CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
    // Two shadows, as macOS draws an active window: a wide soft one and a close one.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -46), blur: 150,
                  color: CGColor(gray: 0, alpha: shot.dark ? 0.62 : 0.26))
    ctx.addPath(shape); ctx.setFillColor(windowBase); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 18,
                  color: CGColor(gray: 0, alpha: shot.dark ? 0.5 : 0.16))
    ctx.addPath(shape); ctx.setFillColor(windowBase); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    ctx.draw(window, in: frame)
    ctx.restoreGState()
    // The window's edge: a light hairline in the dark appearance, a dark one in the light.
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: frame.insetBy(dx: 0.75, dy: 0.75), cornerWidth: radius - 0.75, cornerHeight: radius - 0.75, transform: nil))
    ctx.setStrokeColor(shot.dark ? CGColor(gray: 1, alpha: 0.16) : CGColor(gray: 0, alpha: 0.14))
    ctx.setLineWidth(1.5)
    ctx.strokePath()
    ctx.restoreGState()

    // Headline and subline, centred, set at full resolution.
    let ink = shot.dark ? NSColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 1) : NSColor(srgbRed: 0.114, green: 0.114, blue: 0.122, alpha: 1)
    let quiet = shot.dark ? NSColor(srgbRed: 0.70, green: 0.70, blue: 0.73, alpha: 1) : NSColor(srgbRed: 0.431, green: 0.431, blue: 0.451, alpha: 1)
    drawCentred(shot.headline, font: NSFont.systemFont(ofSize: Page.headlineSize, weight: .semibold), color: ink,
                baseline: Page.size.height - Page.headlineBaseline, in: ctx)
    if let subline = shot.subline {
        drawCentred(subline, font: NSFont.systemFont(ofSize: Page.sublineSize, weight: .regular), color: quiet,
                    baseline: Page.size.height - Page.sublineBaseline, in: ctx)
    }
    guard let image = ctx.makeImage() else { throw ShotError(description: "page failed") }
    return image
}

func drawCentred(_ text: String, font: NSFont, color: NSColor, baseline: CGFloat, in ctx: CGContext) {
    let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
    let line = CTLineCreateWithAttributedString(attr)
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    ctx.saveGState()
    ctx.setShouldSmoothFonts(false)
    ctx.setAllowsFontSubpixelPositioning(true)
    ctx.textMatrix = .identity
    ctx.textPosition = CGPoint(x: ((Page.size.width - CGFloat(width)) / 2).rounded(), y: baseline)
    CTLineDraw(line, ctx)
    ctx.restoreGState()
}

/// The page behind the window: the shot's own field image, scaled to fill, blurred until
/// only its colours remain, then darkened (dark shots) or washed towards white (light).
@MainActor func background(_ window: CGImage, dark: Bool, canvas: CGRect) throws -> CGImage {
    // Canvas in pixels of the 2x capture, origin top-left; a little inside its edges.
    let scale: CGFloat = 2
    let px = CGRect(x: canvas.minX * scale, y: (windowSize.height - canvas.maxY) * scale,
                    width: canvas.width * scale, height: canvas.height * scale).insetBy(dx: 24, dy: 24)
    guard let crop = window.cropping(to: px.integral) else { throw ShotError(description: "no canvas crop") }
    var image = CIImage(cgImage: crop)
    let fill = max(Page.size.width / image.extent.width, Page.size.height / image.extent.height) * 1.25
    image = image.transformed(by: CGAffineTransform(scaleX: fill, y: fill))
    image = image.transformed(by: CGAffineTransform(translationX: (Page.size.width - image.extent.width) / 2 - image.extent.minX,
                                                    y: (Page.size.height - image.extent.height) / 2 - image.extent.minY))
    image = image.clampedToExtent().applyingGaussianBlur(sigma: 110)
    image = image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: dark ? 0.9 : 0.75])
    let page = CGRect(origin: .zero, size: Page.size)
    image = image.cropped(to: page)
    let context = CIContext(options: [.workingColorSpace: Bake.srgb, .outputColorSpace: Bake.srgb])
    guard let blurred = context.createCGImage(image, from: page, format: .RGBA8, colorSpace: Bake.srgb) else {
        throw ShotError(description: "no background")
    }
    let W = Int(Page.size.width), H = Int(Page.size.height)
    guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: Bake.srgb,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw ShotError(description: "no page") }
    ctx.draw(blurred, in: page)
    // A veil: dark shots towards near-black, light towards near-white, a touch stronger at
    // the top where the headline sits.
    let veil = dark ? (0.06 as CGFloat, 0.06 as CGFloat, 0.07 as CGFloat) : (0.975 as CGFloat, 0.975 as CGFloat, 0.98 as CGFloat)
    let colors = [CGColor(srgbRed: veil.0, green: veil.1, blue: veil.2, alpha: dark ? 0.86 : 0.86),
                  CGColor(srgbRed: veil.0, green: veil.1, blue: veil.2, alpha: dark ? 0.62 : 0.66)] as CFArray
    let gradient = CGGradient(colorsSpace: Bake.srgb, colors: colors, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: Page.size.height), end: CGPoint(x: 0, y: 0), options: [])
    guard let out = ctx.makeImage() else { throw ShotError(description: "no background") }
    return out
}

func writePNG(_ image: CGImage, to path: String) throws {
    let url = URL(fileURLWithPath: path) as CFURL
    guard let dest = CGImageDestinationCreateWithURL(url, "public.png" as CFString, 1, nil) else {
        throw ShotError(description: "cannot write \(path)")
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { throw ShotError(description: "cannot write \(path)") }
    print("wrote \(path)")
}
