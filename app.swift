// The window of "Xbox + Mac.app": picks the screen mode and turns the Xbox on. Build with ./build.sh
// Built with the Command Line Tools only, so no macro property wrappers (@State, @Observable).
import SwiftUI
import Combine

let args = CommandLine.arguments
func arg(_ name: String) -> String? { args.firstIndex(of: name).flatMap { args.count > $0 + 1 ? args[$0 + 1] : nil } }

let italian = (arg("--lang") ?? Locale.preferredLanguages.first ?? "en").hasPrefix("it")
func t(_ en: String, _ it: String) -> String { italian ? it : en }

let script = Bundle.main.path(forResource: "monitor", ofType: "sh") ?? ""

func run(_ command: String) -> String {
    let p = Process(); p.executableURL = URL(fileURLWithPath: script); p.arguments = [command]
    let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
    do { try p.run() } catch { return "" }
    let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

enum Mode: String, CaseIterable, Identifiable {
    case mac, split, xbox
    var id: String { rawValue }
    func title(xboxLeft: Bool = true) -> String {
        switch self {
        case .mac: t("Mac only", "Solo Mac")
        case .split: xboxLeft ? "Xbox + Mac" : "Mac + Xbox"
        case .xbox: t("Xbox only", "Solo Xbox")
        }
    }
}

@MainActor final class Model: ObservableObject {
    @Published var mode: Mode? = nil
    @Published var consoleOn = false
    @Published var xboxLeft = true
    @Published var signedIn = false
    @Published var busy = true
    @Published var note = t("Reading the monitor…", "Leggo lo stato…")
    private var offInARow = 0

    func refresh(then after: String = "") {
        busy = true; if after.isEmpty { note = t("Reading the monitor…", "Leggo lo stato…") }
        Task.detached {
            let s = run("status"), c = run("console"), sides = run("sides"), signed = run("signed")
            await MainActor.run {
                self.mode = Mode(rawValue: s); self.consoleOn = c == "on"; self.xboxLeft = sides != "mac-xbox"
                self.signedIn = signed == "yes"; self.busy = false
                self.note = self.mode == nil ? t("The monitor is not answering: try again in a few seconds.", "Il monitor non risponde: riprova tra qualche secondo.") : after
            }
        }
    }
    func set(_ m: Mode) {
        guard m != mode, !busy else { return }
        mode = m; busy = true
        note = t("Switching to \(m.title(xboxLeft: xboxLeft))…", "Cambio schermo: \(m.title(xboxLeft: xboxLeft))…")
        Task.detached {
            let off = run(m.rawValue) == "xbox-off"
            await MainActor.run { self.refresh(then: off ? t("The Xbox is off: turn it on, then try again.", "La Xbox è spenta: accendila e riprova.") : "") }
        }
    }
    func swap() {
        guard mode == .split, !busy else { return }
        busy = true; note = t("Swapping the two halves…", "Scambio i due lati…")
        xboxLeft.toggle()   // shown at once, so the picture moves with the screen; the refresh puts it back if the swap fails
        Task.detached {
            let failed = run("swap") == "failed"
            await MainActor.run { self.refresh(then: failed ? t("The monitor ignored the swap: try again.", "Il monitor ha ignorato lo scambio: riprova.") : "") }
        }
    }
    // Turns the console on or off through Xbox Live, then watches the network until it has happened.
    func power(on: Bool) {
        busy = true; note = on ? t("Turning the Xbox on…", "Accendo la Xbox…") : t("Turning the Xbox off…", "Spengo la Xbox…")
        Task.detached {
            let answer = run(on ? "wake" : "off"); var done = false
            if answer == "ok" {
                for _ in 0..<20 {
                    if (run("console") == "on") == on { done = true; break }
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
            }
            let why: String = switch done ? "" : answer {
            case "": ""
            case "ok": on ? t("The Xbox did not turn on.", "La Xbox non si è accesa.") : t("The Xbox did not turn off.", "La Xbox non si è spenta.")
            case "not-signed-in": t("Sign in to Xbox Live first.", "Prima accedi a Xbox Live.")
            case "no-id": t("Set XBOX_ID in ~/.config/xbox-mac/config.sh first.", "Imposta prima XBOX_ID in ~/.config/xbox-mac/config.sh.")
            case "no-client-id": t("Set XBL_CLIENT_ID in ~/.config/xbox-mac/config.sh first.", "Imposta prima XBL_CLIENT_ID in ~/.config/xbox-mac/config.sh.")
            default: "Xbox Live: " + answer.replacingOccurrences(of: "error: ", with: "")
            }
            await MainActor.run { self.refresh(then: why) }
        }
    }
    func signIn() {
        busy = true; note = t("Finish the sign-in in the browser…", "Completa l'accesso nel browser…")
        Task.detached {
            let answer = run("login")
            let why = answer == "ok" ? "" : answer == "no-client-id"
                ? t("Set XBL_CLIENT_ID in ~/.config/xbox-mac/config.sh first.", "Imposta prima XBL_CLIENT_ID in ~/.config/xbox-mac/config.sh.")
                : "Xbox Live: " + answer.replacingOccurrences(of: "error: ", with: "")
            await MainActor.run { self.refresh(then: why) }
        }
    }
    // When the console goes off, its part of the screen has no signal (and in "Xbox only" this window
    // is not even visible): if it stays off for 30 s, go back to the Mac.
    func watchdog() {
        guard mode == .xbox || mode == .split, !busy else { offInARow = 0; return }
        Task.detached {
            let on = run("console") == "on"
            await MainActor.run {
                self.consoleOn = on; self.offInARow = on ? 0 : self.offInARow + 1
                if self.offInARow >= 3 { self.offInARow = 0; self.set(.mac) }
            }
        }
    }
}

func hex(_ h: UInt32) -> Color { Color(red: Double((h >> 16) & 255) / 255, green: Double((h >> 8) & 255) / 255, blue: Double(h & 255) / 255) }

// Two looks, picked with THEME in the settings file: "glass" (default) and "sunset" (a warm evening sky,
// palm trees, neon colours).
let sunset = (arg("--theme") ?? run("theme")) == "sunset"
let xboxColors = sunset ? [hex(0x00a99d), hex(0x35f0cd)] : [hex(0x0e7a2a), hex(0x35d862)]
let macColors = sunset ? [hex(0xff2e93), hex(0xff8a45)] : [hex(0x2f6bff), hex(0x9a5cff)]
// BACKGROUND in the settings file: a picture of your own behind the window, instead of the drawn backdrop.
let picture: NSImage? = { let p = arg("--background") ?? run("background"); return p.isEmpty ? nil : NSImage(contentsOfFile: p) }()
let faintEdge = Color.white.opacity(sunset || picture != nil ? 0.22 : 0.13)
let faintFill = picture != nil ? Color.white.opacity(0.14) : sunset ? hex(0x1a0b3d).opacity(0.38) : Color.white.opacity(0.06)
let backColor = sunset ? hex(0x1a0b3d) : hex(0x14151b)
func titleFont(_ size: CGFloat) -> Font { .system(size: size, weight: sunset ? .heavy : .semibold) }

struct Palm: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        var path = Path()
        path.move(to: p(0.44, 1)); path.addQuadCurve(to: p(0.53, 0.33), control: p(0.40, 0.62))   // trunk
        path.addLine(to: p(0.58, 0.33)); path.addQuadCurve(to: p(0.54, 1), control: p(0.50, 0.62)); path.closeSubpath()
        let fronds: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [   // tip, outer curve, inner curve
            (0.00, 0.54, 0.16, 0.08, 0.24, 0.25), (0.03, 0.26, 0.26, 0.04, 0.30, 0.19), (0.27, 0.02, 0.42, 0.05, 0.46, 0.17),
            (0.80, 0.00, 0.62, 0.05, 0.67, 0.17), (1.00, 0.24, 0.80, 0.05, 0.78, 0.19), (0.98, 0.58, 0.90, 0.10, 0.80, 0.27),
            (0.34, 0.52, 0.37, 0.25, 0.46, 0.37), (0.75, 0.54, 0.74, 0.27, 0.64, 0.38)]
        for f in fronds {
            path.move(to: p(0.55, 0.32)); path.addQuadCurve(to: p(f.0, f.1), control: p(f.2, f.3))
            path.addQuadCurve(to: p(0.55, 0.32), control: p(f.4, f.5)); path.closeSubpath()
        }
        return path
    }
}

struct Backdrop: View {
    var body: some View {
        if let picture {
            GeometryReader { g in
                ZStack {
                    Image(nsImage: picture).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height, alignment: .top).clipped()
                    LinearGradient(colors: [.clear, Color.black.opacity(0.28)], startPoint: .center, endPoint: .bottom)   // a little dimming under the controls
                }
            }
        } else if sunset {
            GeometryReader { g in
                let w = g.size.width, h = g.size.height, night = hex(0x150827)
                ZStack {
                    LinearGradient(stops: [.init(color: hex(0x1a0b3d), location: 0), .init(color: hex(0x4f1877), location: 0.36),
                                           .init(color: hex(0xb8237f), location: 0.64), .init(color: hex(0xff6240), location: 0.86),
                                           .init(color: hex(0xffc15e), location: 1)], startPoint: .top, endPoint: .bottom)
                    Circle().fill(hex(0xffd36e).opacity(0.45)).frame(width: 320, height: 320).blur(radius: 50).position(x: w / 2, y: h - 10)
                    Circle().fill(LinearGradient(colors: [hex(0xfff3b0), hex(0xff9a3d)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 140, height: 140).position(x: w / 2, y: h - 8)
                    Rectangle().fill(night).frame(height: 14).position(x: w / 2, y: h - 7)   // the shore
                    Palm().fill(night).frame(width: 130, height: 180).position(x: 50, y: h - 96)
                    Palm().fill(night).frame(width: 84, height: 118).position(x: 118, y: h - 64)
                    Palm().fill(night).frame(width: 110, height: 152).scaleEffect(x: -1).position(x: w - 44, y: h - 82)
                }
            }
        } else {
            ZStack {
                backColor
                RadialGradient(colors: [xboxColors[1].opacity(0.30), .clear], center: .init(x: 0.12, y: 0.25), startRadius: 0, endRadius: 280)
                RadialGradient(colors: [macColors[1].opacity(0.38), .clear], center: .init(x: 0.92, y: 0.2), startRadius: 0, endRadius: 300)
            }
        }
    }
}

extension Mode {
    var colors: [Color] {
        switch self { case .mac: macColors; case .split: [xboxColors[1], macColors[1]]; case .xbox: xboxColors }
    }
}

// Liquid Glass. Over a picture it is the clear kind, which lets the picture through and bends it at the
// edges. ImageRenderer cannot draw it, so snapshots use a look-alike fill instead.
nonisolated(unsafe) var snapshotting = false
extension View {
    @ViewBuilder func glass<S: InsettableShape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if snapshotting {
            background { shape.fill(faintFill); if let tint { shape.fill(tint) } }
                .overlay(shape.strokeBorder(faintEdge, lineWidth: 1))
        } else if picture != nil {
            glassEffect(Glass.clear.tint(tint).interactive(interactive), in: shape)
        } else {
            glassEffect(Glass.regular.tint(tint ?? (sunset ? faintFill : nil)).interactive(interactive), in: shape)
        }
    }
    // white text straight on a picture needs a shadow to stay readable
    func legible() -> some View { shadow(color: .black.opacity(picture != nil ? 0.55 : 0), radius: 3, y: 1) }
}

struct Pressed: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

// A miniature monitor showing how the screen will be shared
struct MiniScreen: View {
    let mode: Mode
    var xboxLeft = true
    var body: some View {
        GeometryReader { g in
            let gap: CGFloat = 2, w = (g.size.width - gap) / 2
            ZStack(alignment: .leading) {
                if mode == .split {   // both halves are laid out by offset, so a swap slides them past each other
                    half(xboxColors, "gamecontroller.fill").frame(width: w).offset(x: xboxLeft ? 0 : w + gap)
                    half(macColors, "apple.logo").frame(width: w).offset(x: xboxLeft ? w + gap : 0)
                } else {
                    half(mode == .mac ? macColors : xboxColors, mode == .mac ? "apple.logo" : "gamecontroller.fill")
                }
            }
            .animation(.spring(duration: 0.6, bounce: 0.3), value: xboxLeft)
        }
        .padding(3)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
    func half(_ c: [Color], _ symbol: String) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(LinearGradient(colors: c, startPoint: .bottomLeading, endPoint: .topTrailing))
            .overlay(Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white))
    }
}

struct Tile: View {
    let mode: Mode, selected: Bool, xboxLeft: Bool, action: () -> Void
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let colors = mode == .split && !xboxLeft ? Array(mode.colors.reversed()) : mode.colors
        let gradient = LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
        Button(action: action) {
            VStack(spacing: 12) {
                MiniScreen(mode: mode, xboxLeft: xboxLeft).frame(width: 104, height: 46).opacity(selected ? 1 : 0.7)
                HStack(spacing: 5) {
                    if selected { Image(systemName: "checkmark.circle.fill").font(.system(size: 12)) }
                    Text(mode.title(xboxLeft: xboxLeft)).font(titleFont(13)).italic(sunset).textCase(sunset ? .uppercase : nil)
                }
                .foregroundStyle(Color.white.opacity(selected ? 1 : picture != nil ? 0.92 : 0.6)).legible()
            }
            .frame(maxWidth: .infinity).padding(.vertical, 18)
            // the ring is part of the label: an overlay outside the glass is not drawn on screen
            .overlay { if selected { shape.strokeBorder(gradient, lineWidth: 2) } }
            .contentShape(shape)
        }
        .buttonStyle(Pressed())
        .glass(shape, tint: selected ? mode.colors[1].opacity(0.32) : nil, interactive: true)
        .background { if selected { shape.fill(mode.colors[1]).blur(radius: 18).opacity(0.35) } }
        .animation(.easeInOut(duration: 0.25), value: selected)
    }
}

struct Content: View {
    @ObservedObject var m: Model
    // Every control is its own piece of glass, side by side in one container, never glass inside glass.
    func pill(_ title: String, _ symbol: String, _ color: Color, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        let on = enabled && !m.busy
        return Button(action: action) {
            Label(title, systemImage: symbol).font(.system(size: 12, weight: .bold)).foregroundStyle(.white).legible()
                .padding(.horizontal, 16).frame(height: 52).contentShape(Capsule())
        }
        .buttonStyle(Pressed()).disabled(!on)
        .glass(Capsule(), tint: color.opacity(on ? 0.72 : 0.25), interactive: true)
        .opacity(on ? 1 : 0.55)
    }
    func info(_ symbol: String, _ tint: Color, _ title: String, _ detail: String, _ detailTint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: symbol == "xbox.logo" ? 26 : 18, weight: .semibold)).foregroundStyle(tint).frame(width: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(titleFont(13)).italic(sunset).textCase(sunset ? .uppercase : nil).foregroundStyle(.white)
                Text(detail).font(.system(size: 11, weight: .medium)).foregroundStyle(detailTint)
            }
            .legible()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).frame(height: 52)
        .glass(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
    var body: some View {
        let dim = Color.white.opacity(picture != nil ? 0.85 : 0.5)
        VStack(spacing: 14) {
            GlassEffectContainer(spacing: 10) {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        ForEach(Mode.allCases) { mode in
                            Tile(mode: mode, selected: m.mode == mode, xboxLeft: m.xboxLeft) { m.set(mode) }
                        }
                    }
                    .disabled(m.busy).opacity(m.busy ? 0.6 : 1)

                    HStack(spacing: 10) {
                        info("xbox.logo", m.consoleOn ? xboxColors[1] : Color.white.opacity(picture != nil ? 0.8 : 0.45), "Xbox",
                             m.consoleOn ? t("On", "Accesa") : t("Off", "Spenta"), m.consoleOn ? xboxColors[1] : dim)
                        if !m.signedIn {
                            pill(t("Sign in", "Accedi"), "person.crop.circle", macColors[0]) { m.signIn() }
                        } else if m.consoleOn {
                            pill(t("Turn off", "Spegni"), "power", Color.black) { m.power(on: false) }
                        } else {
                            pill(t("Turn on", "Accendi"), "power", xboxColors[0]) { m.power(on: true) }
                        }
                    }
                    HStack(spacing: 10) {
                        info("arrow.left.arrow.right", Color.white.opacity(0.85), t("Sides", "Lati"),
                             m.xboxLeft ? t("Xbox left · Mac right", "Xbox a sinistra · Mac a destra") : t("Mac left · Xbox right", "Mac a sinistra · Xbox a destra"), dim)
                        pill(t("Swap", "Scambia"), "arrow.left.arrow.right", macColors[0], enabled: m.mode == .split) { m.swap() }
                    }
                }
            }

            HStack(spacing: 8) {
                if m.busy { ProgressView().controlSize(.small) }
                Text(m.note).font(.callout).foregroundStyle(Color.white.opacity(picture != nil ? 0.95 : 0.6)).legible()
            }
            .frame(height: 16)
        }
        // with a picture the controls sit low, so its upper part shows
        .padding(.horizontal, 20).padding(.top, picture != nil ? 250 : 44).padding(.bottom, sunset && picture == nil ? 92 : 16)
        .frame(width: 470)
        .overlay(alignment: .top) {
            if sunset {   // a wordmark in the title bar
                Text("XBOX + MAC").font(.system(size: 19, weight: .black)).italic().kerning(1.5)
                    .foregroundStyle(LinearGradient(colors: [hex(0xff4fa3), hex(0xff8a45), hex(0xffd36e)], startPoint: .leading, endPoint: .trailing))
                    .shadow(color: hex(0xff2e93).opacity(0.7), radius: 8).padding(.top, 11)
            }
        }
        .background { Backdrop().ignoresSafeArea() }
    }
}

// Testing without clicks: `XboxMac --snapshot out.png [--set mac|split|xbox] [--swap 1] [--lang en|it] [--off 1] [--signed 1]`
// runs the action, saves a picture of the content and quits (--off and --signed only pretend, in the picture,
// that the Xbox is off and that the Xbox Live sign-in is done).
// Every flag takes a value: AppKit reads a bare word after a flag as a file to open, and no window appears.
@MainActor func selfTest(_ m: Model) {
    guard let path = arg("--snapshot") else { return }
    func after(_ s: Double, _ f: @escaping @MainActor () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s) { MainActor.assumeIsolated(f) } }
    @MainActor func shoot() {
        if m.busy { after(1, shoot); return }
        after(0.5) {
            if args.contains("--off") { m.consoleOn = false }
            if args.contains("--signed") { m.signedIn = true }
            snapshotting = true
            let r = ImageRenderer(content: Content(m: m).environment(\.colorScheme, .dark)); r.scale = 2
            if let tiff = r.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            NSApp.terminate(nil)
        }
    }
    @MainActor func act() {
        if m.busy { after(1, act); return }
        if let v = arg("--set"), let mode = Mode(rawValue: v) { m.set(mode) }
        if args.contains("--swap") { m.swap() }
        after(1, shoot)
    }
    after(1, act)
}

struct Root: View {
    @StateObject var m = Model()
    let timer = Timer.publish(every: 10, on: .main, in: .common).autoconnect()
    var body: some View {
        Content(m: m)
            .containerBackground(backColor, for: .window)
            .preferredColorScheme(.dark)
            .onAppear { m.refresh(); selfTest(m) }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                if !m.busy { m.refresh() }
            }
            .onReceive(timer) { _ in m.watchdog() }
    }
}

@main struct XboxMacApp: App {
    var body: some Scene {
        Window("Xbox + Mac", id: "main") { Root() }.windowResizability(.contentSize).windowStyle(.hiddenTitleBar)
    }
}
