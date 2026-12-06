// The window of "Xbox + Mac.app": picks the screen mode and turns the Xbox on. Build with ./build.sh
// Built with the Command Line Tools only, so no macro property wrappers (@State, @Observable).
import SwiftUI
import Combine
import UniformTypeIdentifiers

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

// Why turning the console on or off failed, from xbl's "error: ..." line.
func xboxLive(_ answer: String) -> String {
    // Xbox Live took the command but could not push it to the console: its channel goes stale now and then.
    if answer.contains("ErrorCallingWNS") {
        return t("Xbox Live cannot reach the console. Turn it on by hand and off again from here, then it wakes again.",
                 "Xbox Live non raggiunge la console. Accendila a mano e rispegnila da qui: poi torna ad accendersi.")
    }
    return "Xbox Live: " + answer.replacingOccurrences(of: "error: ", with: "")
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
    // A picture of your own behind the window: picked from the window (kept in the app's preferences),
    // or BACKGROUND in the settings file.
    @Published var picture: NSImage? = {
        let path = arg("--background") ?? UserDefaults.standard.string(forKey: "background") ?? run("background")
        return path.isEmpty ? nil : NSImage(contentsOfFile: path)
    }()
    func chooseBackground() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.image]
        panel.message = t("Choose a picture for the background", "Scegli un'immagine per lo sfondo")
        if panel.runModal() == .OK, let url = panel.url { setBackground(url) }
    }
    func setBackground(_ url: URL) {
        guard let image = NSImage(contentsOf: url) else { return }
        UserDefaults.standard.set(url.path, forKey: "background"); picture = image
        anchor = CGPoint(x: 0.5, y: 0.5); zoom = 1; blur = 0
    }
    func removeBackground() { UserDefaults.standard.set("", forKey: "background"); picture = nil; adjusting = false }
    // A picture dropped on the window: a file is used where it is, anything else (a picture dragged out of
    // a browser, say) is saved in Application Support first.
    nonisolated func drop(_ providers: [NSItemProvider]) -> Bool {
        guard let p = providers.first else { return false }
        if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                if let url { Task { @MainActor in self.setBackground(url) } }
            }
            return true
        }
        guard p.hasItemConformingToTypeIdentifier(UTType.image.identifier) else { return false }
        _ = p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
            guard let data else { return }
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("xbox-mac")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent("background")
            if (try? data.write(to: file)) != nil { Task { @MainActor in self.setBackground(file) } }
        }
        return true
    }
    // Where the picture sits: `anchor` says which part shows when it is larger than the window (0 = left/top
    // edge, 1 = right/bottom edge), `zoom` enlarges it, `blur` softens it. All set by hand in the adjusting mode.
    @Published var anchor = CGPoint(x: UserDefaults.standard.object(forKey: "bgX") as? Double ?? 0.5,
                                    y: UserDefaults.standard.object(forKey: "bgY") as? Double ?? 0.5) {
        didSet { UserDefaults.standard.set(anchor.x, forKey: "bgX"); UserDefaults.standard.set(anchor.y, forKey: "bgY") }
    }
    @Published var zoom: Double = UserDefaults.standard.object(forKey: "bgZoom") as? Double ?? 1 {
        didSet { UserDefaults.standard.set(zoom, forKey: "bgZoom") }
    }
    @Published var blur: Double = UserDefaults.standard.object(forKey: "bgBlur") as? Double ?? 0 {
        didSet { UserDefaults.standard.set(blur, forKey: "bgBlur") }
    }
    @Published var adjusting = false
    var dragStart: CGPoint? = nil
    func pan(_ move: CGSize, in size: CGSize) {
        guard let picture else { return }
        let start = dragStart ?? anchor; dragStart = start
        let scale = max(size.width / picture.size.width, size.height / picture.size.height) * zoom
        let spareX = picture.size.width * scale - size.width, spareY = picture.size.height * scale - size.height
        anchor = CGPoint(x: spareX > 1 ? min(1, max(0, start.x - move.width / spareX)) : 0.5,
                         y: spareY > 1 ? min(1, max(0, start.y - move.height / spareY)) : 0.5)
    }
    // How see-through the glass is, from the slider in the window: 0 clear ... 1 dark. Kept in the app's preferences.
    @Published var glass: Double = Double(arg("--glass") ?? "") ?? (UserDefaults.standard.object(forKey: "glass") as? Double ?? 0.3) {
        didSet { UserDefaults.standard.set(glass, forKey: "glass") }
    }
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
            let answer = run(m.rawValue)
            let why = answer == "xbox-off" ? t("The Xbox is off: turn it on, then try again.", "La Xbox è spenta: accendila e riprova.")
                : answer.hasPrefix("error: ") ? xboxLive(answer) : ""
            await MainActor.run { self.refresh(then: why) }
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
            default: xboxLive(answer)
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

let xboxColors = [hex(0x0e7a2a), hex(0x35d862)], macColors = [hex(0x2f6bff), hex(0x9a5cff)]
let faintEdge = Color.white.opacity(0.13), faintFill = Color.white.opacity(0.06), backColor = hex(0x14151b)

extension Mode {
    var colors: [Color] {
        switch self { case .mac: macColors; case .split: [xboxColors[1], macColors[1]]; case .xbox: xboxColors }
    }
}

struct Backdrop: View {
    let picture: NSImage?
    var anchor = CGPoint(x: 0.5, y: 0.5), zoom = 1.0, blur = 0.0
    var body: some View {
        if let picture {
            GeometryReader { g in   // fills the window, then is enlarged by `zoom` and shifted by `anchor`
                let w = g.size.width, h = g.size.height
                let scale = max(w / picture.size.width, h / picture.size.height) * zoom
                let pw = picture.size.width * scale, ph = picture.size.height * scale
                Image(nsImage: picture).resizable().frame(width: pw, height: ph)
                    .offset(x: -(pw - w) * anchor.x, y: -(ph - h) * anchor.y)
                    .frame(width: w, height: h, alignment: .topLeading).clipped()
                    .blur(radius: blur, opaque: true)   // opaque, or the edges of the window would fade out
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

// The adjusting mode: the controls step aside, dragging moves the picture and a slider enlarges it.
struct Adjust: View {
    @ObservedObject var m: Model
    func setting(_ title: String, _ low: String, _ high: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 12)).frame(width: 74, alignment: .leading)
            Image(systemName: low).font(.system(size: 11)).frame(width: 14)
            Slider(value: value, in: range).controlSize(.small)
            Image(systemName: high).font(.system(size: 11)).frame(width: 14)
        }
    }
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.001).contentShape(Rectangle())
                    .gesture(DragGesture().onChanged { m.pan($0.translation, in: g.size) }.onEnded { _ in m.dragStart = nil })
                VStack(spacing: 8) {
                    HStack {
                        Label(t("Drag the picture to move it", "Trascina l'immagine per spostarla"), systemImage: "hand.draw")
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        Button(t("Done", "Fine")) { m.adjusting = false }.buttonStyle(.borderedProminent).controlSize(.small)
                    }
                    setting(t("Size", "Grandezza"), "minus.magnifyingglass", "plus.magnifyingglass", $m.zoom, 1...3)
                    setting(t("Blur", "Sfocatura"), "drop", "drop.fill", $m.blur, 0...30)
                }
                .foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 12).frame(width: 330)
                .glass(RoundedRectangle(cornerRadius: 22, style: .continuous), level: 0.7)
                .padding(.bottom, 16)
            }
        }
    }
}

// Liquid Glass, the system's own, so it diffuses whatever is behind it and gets its edge and highlights
// from the system. `level` is the window's own slider, like the one in System Settings: 0 is clear glass,
// then regular glass, then regular glass darkened more and more. Only the selected tile has a colour.
// ImageRenderer cannot draw glass, so snapshots use a look-alike fill instead.
nonisolated(unsafe) var snapshotting = false
extension View {
    @ViewBuilder func glass(_ shape: RoundedRectangle, level: Double, tint: Color? = nil, interactive: Bool = false) -> some View {
        let dark = max(0, level - 0.3) * 0.95
        if snapshotting {
            background { shape.fill(Color.black.opacity(0.08 + level * 0.55)); if let tint { shape.fill(tint) } }
                .overlay(shape.strokeBorder(faintEdge, lineWidth: 1))
        } else if level < 0.15 {
            glassEffect(Glass.clear.tint(tint).interactive(interactive), in: shape)
        } else {
            glassEffect(Glass.regular.tint(tint ?? (dark > 0 ? backColor.opacity(dark) : nil)).interactive(interactive), in: shape)
        }
    }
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
    let mode: Mode, selected: Bool, xboxLeft: Bool, level: Double, action: () -> Void
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let colors = mode == .split && !xboxLeft ? Array(mode.colors.reversed()) : mode.colors
        let gradient = LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
        Button(action: action) {
            VStack(spacing: 12) {
                MiniScreen(mode: mode, xboxLeft: xboxLeft).frame(width: 104, height: 46).opacity(selected ? 1 : 0.7)
                HStack(spacing: 5) {
                    if selected { Image(systemName: "checkmark.circle.fill").font(.system(size: 12)) }
                    Text(mode.title(xboxLeft: xboxLeft)).font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(Color.white.opacity(selected ? 1 : 0.7))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 18)
            // the ring is part of the label: an overlay outside the glass is not drawn on screen
            .overlay { if selected { shape.strokeBorder(gradient, lineWidth: 2) } }
            .contentShape(shape)
        }
        .buttonStyle(Pressed())
        .glass(shape, level: level, tint: selected ? mode.colors[1].opacity(0.32) : nil, interactive: true)
        .background { if selected { shape.fill(mode.colors[1]).blur(radius: 18).opacity(0.35) } }
        .animation(.easeInOut(duration: 0.25), value: selected)
    }
}

struct Content: View {
    @ObservedObject var m: Model
    func pill(_ title: String, _ symbol: String, _ colors: [Color], action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 7)
                .background(LinearGradient(colors: colors, startPoint: .bottomLeading, endPoint: .topTrailing), in: Capsule())
        }
        .buttonStyle(Pressed()).disabled(m.busy).opacity(m.busy ? 0.6 : 1)
    }
    var body: some View {
        VStack(spacing: 14) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 12) {
                    ForEach(Mode.allCases) { mode in
                        Tile(mode: mode, selected: m.mode == mode, xboxLeft: m.xboxLeft, level: m.glass) { m.set(mode) }
                    }
                }
            }
            .disabled(m.busy).opacity(m.busy ? 0.6 : 1)

            let row = RoundedRectangle(cornerRadius: 18, style: .continuous)
            HStack(spacing: 12) {
                Image(systemName: "xbox.logo").font(.system(size: 26))
                    .foregroundStyle(m.consoleOn ? xboxColors[1] : Color.white.opacity(0.45))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Xbox").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    Text(m.consoleOn ? t("On", "Accesa") : t("Off", "Spenta")).font(.system(size: 11, weight: .medium))
                        .foregroundStyle(m.consoleOn ? xboxColors[1] : Color.white.opacity(0.5))
                }
                Spacer()
                if !m.signedIn {
                    pill(t("Sign in", "Accedi"), "person.crop.circle", macColors) { m.signIn() }
                } else if m.consoleOn {
                    pill(t("Turn off", "Spegni"), "power", [Color.white.opacity(0.16), Color.white.opacity(0.22)]) { m.power(on: false) }
                } else {
                    pill(t("Turn on", "Accendi"), "power", xboxColors) { m.power(on: true) }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .glass(row, level: m.glass)

            let canSwap = m.mode == .split && !m.busy
            HStack(spacing: 12) {
                Image(systemName: "arrow.left.arrow.right").font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.75)).frame(width: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(t("Sides", "Lati")).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    Text(m.xboxLeft ? t("Xbox left · Mac right", "Xbox a sinistra · Mac a destra") : t("Mac left · Xbox right", "Mac a sinistra · Xbox a destra"))
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.white.opacity(0.5))
                }
                Spacer()
                Button { m.swap() } label: {
                    Text(t("Swap", "Scambia")).font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 7)
                        .background(LinearGradient(colors: macColors, startPoint: .bottomLeading, endPoint: .topTrailing), in: Capsule())
                }
                .buttonStyle(Pressed()).disabled(!canSwap).opacity(canSwap ? 1 : 0.4)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .glass(row, level: m.glass)

            HStack(spacing: 8) {
                if m.busy { ProgressView().controlSize(.small) }
                Text(m.note).font(.callout).foregroundStyle(Color.white.opacity(m.picture != nil ? 0.95 : 0.6))
                    .shadow(color: .black.opacity(m.picture != nil ? 0.6 : 0), radius: 3)   // it sits straight on the picture
                Spacer(minLength: 0)
                if !snapshotting {   // on glass of their own, to be seen on any picture
                    HStack(spacing: 7) {
                        // the Liquid Glass slider, as in System Settings: clear on the left, dark on the right
                        Image(systemName: "square.on.square").font(.system(size: 11))
                        Slider(value: $m.glass, in: 0...1).controlSize(.mini).frame(width: 100)
                            .help(t("Liquid Glass: how see-through the controls are", "Liquid Glass: quanto sono trasparenti i comandi"))
                        Image(systemName: "square.fill.on.square.fill").font(.system(size: 11))
                        Menu {
                            Button(t("Choose a background…", "Scegli uno sfondo…")) { m.chooseBackground() }
                            if m.picture != nil {
                                Button(t("Adjust the background: position, size, blur", "Regola lo sfondo: posizione, grandezza, sfocatura")) { m.adjusting = true }
                                Button(t("Remove the background", "Togli lo sfondo")) { m.removeBackground() }
                            }
                        } label: { Image(systemName: "photo").font(.system(size: 13, weight: .medium)) }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .help(t("Background: choose a picture here, or drop one on the window", "Sfondo: scegli un'immagine qui, oppure trascinala sulla finestra"))
                        .padding(.leading, 6)
                    }
                    .foregroundStyle(Color.white.opacity(0.85)).padding(.horizontal, 12).frame(height: 30)
                    .glass(RoundedRectangle(cornerRadius: 15, style: .continuous), level: max(m.glass, 0.45))
                }
            }
            .frame(height: 30)
        }
        .opacity(m.adjusting ? 0 : 1).allowsHitTesting(!m.adjusting)
        .padding(.horizontal, 20).padding(.top, 44).padding(.bottom, 12)
        .frame(width: 470)
        .overlay { if m.adjusting { Adjust(m: m) } }
        .background { Backdrop(picture: m.picture, anchor: m.anchor, zoom: m.zoom, blur: m.blur).ignoresSafeArea() }
        .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: nil) { m.drop($0) }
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
