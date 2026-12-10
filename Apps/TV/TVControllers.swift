// The Controllers pages on a TV, in a game's menu and from the Account screen, as SovEmu.Android's
// `ControllerSettings` (`Controllers.kt`: the device list, then one device's bindings beside the
// console's pad and the player's controller) and its moulded `PadDiagram` (`Diagram.kt`), at 1.5
// points to the dp. The rows and their navigation are the shared `GameMenu`'s; this only draws them.
import SovEmuKit
import SwiftUI

/// One Android TV dp (or sp) in tvOS points: Android lays the TV out 1280 dp wide, tvOS 1920.
private func dp(_ value: CGFloat) -> CGFloat { value * 1.5 }

/// The panel both pages sit on.
private extension View {
    func controllersPanel() -> some View {
        padding(dp(20))
            .background(Sov.panel, in: RoundedRectangle(cornerRadius: dp(16), style: .circular))
            .overlay(RoundedRectangle(cornerRadius: dp(16), style: .circular).strokeBorder(Sov.edge, lineWidth: dp(1)))
    }
}

/// A gamepad in an accent circle: a device's mark.
private struct DeviceMark: View {
    var body: some View {
        Image(systemName: "gamecontroller").font(.sov(dp(20))).foregroundStyle(Sov.accent)
            .frame(width: dp(40), height: dp(40))
            .background(Sov.accent.opacity(0.2), in: Circle())
            .decorative()
    }
}

// MARK: - The device list

/// Every connected device on its card, as Android's `DeviceList`: its name and kind, Identify (a
/// controller's) and Buttons (a click opens them), then its player (for this session), and Done
/// under them all. The menu's polling moves the focus (`GameMenu.controllerCards`).
struct TVControllerList: View {
    let menu: GameMenu
    let items: [MenuItem]

    private var devices: [Controller.Device] { menu.devices }

    var body: some View {
        let focusedId = items.indices.contains(menu.focus) ? items[menu.focus].id : nil
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: dp(10)) {
                Image(systemName: "gamecontroller").font(.sov(dp(20))).foregroundStyle(.white).decorative()
                Text("Controllers").font(TVType.dialogTitle).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
            }
            Text("Any paired controller appears here.")
                .font(TVType.rowHint).foregroundStyle(Sov.slate400).lineSpacing(TVType.rowHintSpacing)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, dp(6)).padding(.bottom, dp(12))
            VStack(spacing: dp(10)) {
                if devices.isEmpty {
                    Text("No controller or keyboard connected.").font(.sov(dp(14))).foregroundStyle(Sov.slate300)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, dp(8))
                }
                ForEach(devices) { device in
                    card(device, focusedId: focusedId)
                }
            }
            TVButtonLabel(title: "Done", symbol: "checkmark", focused: focusedId == "back")
                .menuControl(in: items, id: "back", focused: focusedId == "back")
                .padding(.top, dp(14))
        }
        .frame(width: dp(560))
        .controllersPanel()
        .menuPage(title: "Controllers")
        .announcesMenuFocus(page: "Controllers") { page in
            items.indices.contains(menu.focus) ? items[menu.focus].announcement(page: page) : nil
        }
    }

    private func card(_ device: Controller.Device, focusedId: String?) -> some View {
        let key = device.key
        let pad = !device.identity.isKeyboard
        return VStack(alignment: .leading, spacing: dp(10)) {
            HStack(spacing: dp(12)) {
                DeviceMark()
                VStack(alignment: .leading, spacing: 0) {
                    Text(device.identity.name).font(.sov(dp(16), .semibold)).foregroundStyle(.white).lineLimit(1)
                    // Its kind. Android adds how it is connected ("Xbox · USB"); tvOS doesn't say.
                    Text(pad ? device.identity.family.displayName : "Keyboard")
                        .font(.sov(dp(12))).foregroundStyle(Sov.slate400)
                }
                Spacer(minLength: 0)
                if pad {
                    TVButtonLabel(title: "Identify", symbol: "iphone.radiowaves.left.and.right", variant: .glass,
                                  focused: focusedId == "identify:\(key)", large: false, wide: false)
                        .menuControl(in: items, id: "identify:\(key)", focused: focusedId == "identify:\(key)")
                }
                TVButtonLabel(title: menu.loading ? "Loading…" : "Buttons", symbol: "slider.horizontal.3", variant: .glass,
                              focused: focusedId == "buttons:\(key)", large: false, wide: false)
                    .menuControl(in: items, id: "buttons:\(key)", focused: focusedId == "buttons:\(key)")
            }
            if menu.cannotIdentify.contains(key) {
                Text(Identify.unsupported(device.identity.name, on: .current))
                    .font(TVType.rowHint).foregroundStyle(Sov.amber200).lineSpacing(TVType.rowHintSpacing)
                    .fixedSize(horizontal: false, vertical: true)
                    .announces(Identify.unsupported(device.identity.name, on: .current), initial: true)
            }
            HStack(spacing: dp(6)) {
                TVMenuEyebrow(text: "Player").padding(.trailing, dp(6))
                ForEach(0..<WireProtocol.maxPorts, id: \.self) { port in
                    PlayerToggle(number: port + 1, on: device.port == port, focused: focusedId == "port:\(key):\(port)")
                        .menuControl(in: items, id: "port:\(key):\(port)", focused: focusedId == "port:\(key):\(port)")
                }
                if pad {
                    Spacer(minLength: 0)
                    TVButtonLabel(title: "Check latency", symbol: "speedometer", variant: .glass,
                                  focused: focusedId == "latency:\(key)", large: false, wide: false)
                        .menuControl(in: items, id: "latency:\(key)", focused: focusedId == "latency:\(key)")
                }
            }
            if let check = menu.checks[key] { LatencyPanel(state: check) }
        }
        .padding(dp(14))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Sov.glass, in: RoundedRectangle(cornerRadius: dp(12), style: .circular))
        .overlay(RoundedRectangle(cornerRadius: dp(12), style: .circular).strokeBorder(Sov.hairline, lineWidth: dp(1)))
        // One node per device, named for it, holding its controls.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(device.identity.name)
    }
}

/// *Check latency*'s instruction or result, always with what the numbers can and can't say, as
/// Android's `LatencyPanel`.
private struct LatencyPanel: View {
    let state: GameMenu.LatencyState

    var body: some View {
        VStack(alignment: .leading, spacing: dp(6)) {
            switch state {
            case .measuring:
                Text(LatencyCheck.instruction).font(.sov(dp(14))).foregroundStyle(.white)
            case .noAnalog:
                Text(LatencyCheck.noAnalog).font(TVType.rowHint).foregroundStyle(Sov.amber200)
                    .lineSpacing(TVType.rowHintSpacing)
            case .done(nil):
                Text(LatencyCheck.tooFew).font(TVType.rowHint).foregroundStyle(Sov.amber200)
                    .lineSpacing(TVType.rowHintSpacing)
            case .done(let result?):
                Text(result.summary(.current)).font(TVType.body.weight(.semibold)).lineSpacing(TVType.bodySpacing)
                    .foregroundStyle(colour(result.verdict))
                Text(result.detail).font(.sov(dp(12))).foregroundStyle(Sov.slate400)
            }
            if state != .noAnalog {
                Text(LatencyCheck.help(.current)).font(TVType.caption).foregroundStyle(Sov.slate400)
                    .lineSpacing(TVType.captionSpacing)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .announces(spoken, initial: true)
    }

    /// What VoiceOver says as the check starts and when it has an answer.
    private var spoken: String {
        switch state {
        case .measuring: LatencyCheck.instruction
        case .noAnalog: LatencyCheck.noAnalog
        case .done(nil): LatencyCheck.tooFew
        case .done(let result?): result.summary(.current)
        }
    }

    private func colour(_ verdict: LatencyCheck.Verdict) -> Color {
        switch verdict {
        case .good: .white
        case .ok: Sov.slate300
        case .slow: Sov.amber200
        }
    }
}

/// A player's pill, as Android's `Toggle`: the accent, with a tick, when it is the device's, else
/// edged; the focus fill and the halo with the focus.
private struct PlayerToggle: View {
    let number: Int
    let on: Bool
    let focused: Bool

    var body: some View {
        HStack(spacing: dp(6)) {
            if on { Image(systemName: "checkmark").decorative().font(.sov(dp(14), .semibold)) }
            Text("\(number)").font(.sov(dp(14), .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, dp(12))
        .frame(height: dp(32))
        .background(on ? Sov.accent : focused ? Sov.focusFill : .clear, in: Capsule())
        .overlay { if !on { Capsule().strokeBorder(Sov.hairline, lineWidth: dp(1)) } }
        .focusHalo(focused, corner: dp(16))
    }
}

// MARK: - One device's bindings

/// A device's page, nearly the whole screen: the device and what is in force, the scope as a
/// strip of chips (the first row: left and right change it), a banner saying what to do, the
/// console's pad and the player's controller beside the buttons (the focused one lit on both),
/// and Reset and Back at the foot.
struct TVDevicePage: View {
    let menu: GameMenu
    let items: [MenuItem]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let focus = menu.focus
        let focusedId = items.indices.contains(focus) ? items[focus].id : nil
        let rows = Array(items.enumerated()).filter { !["scope", "reset", "back", "player"].contains($0.element.id) }
        let diagrams = menu.diagrams(items)
        GeometryReader { screen in
            VStack(alignment: .leading, spacing: 0) {
                // Above what follows, so the System dropdown opens over it.
                header(scopeFocused: focusedId == "scope").zIndex(1)
                banner(rows: rows)
                if menu.loading || menu.loadError != nil {
                    // Another system chosen: its mappings load in place.
                    Text(menu.loadError ?? "Loading \(menu.systemChoice)…").font(.sov(dp(16)))
                        .foregroundStyle(menu.loadError != nil ? Sov.red300 : Sov.slate300)
                        .padding(.vertical, dp(8))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                GeometryReader { area in
                    let w = area.size.width
                    let h = area.size.height
                    if let diagrams {
                        // The pads beside the buttons, side by side or stacked, whichever draws larger.
                        let pads = w * 0.6
                        let sideBySide = min(pads / 2 / 160, h / 100) >= min(pads / 160, h / 2 / 100)
                        HStack(spacing: dp(12)) {
                            DiagramPanels(diagrams: diagrams, sideBySide: sideBySide)
                                .frame(width: (w - dp(12)) * 0.6)
                            bindingList(rows, focus: focus)
                        }
                    } else {
                        bindingList(rows, focus: focus)
                    }
                }
                }
                HStack(spacing: dp(8)) {
                    Spacer()
                    if let reset = items.firstIndex(where: { $0.id == "reset" }) {
                        TVButtonLabel(title: "Reset to defaults", symbol: "arrow.counterclockwise", variant: .outline,
                                      focused: reset == focus, wide: false)
                            .menuControl(items[reset], focused: reset == focus)
                    }
                    TVButtonLabel(title: "Back", symbol: "chevron.left", focused: focusedId == "back", wide: false)
                        .menuControl(in: items, id: "back", focused: focusedId == "back")
                }
                .padding(.top, dp(12))
            }
            .controllersPanel()
            .menuPage(title: menu.openDevice?.identity.name ?? "Buttons")
            .announcesMenuFocus(page: menu.openDevice?.identity.name ?? "Buttons", speech: speech)
            .frame(width: screen.size.width * 0.97, height: screen.size.height * 0.96)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
    }

    /// What VoiceOver says of the focus: the System dropdown's choice while it is open, else the row.
    private func speech(page: String?) -> String? {
        if let open = menu.choicesFocus {
            let choices = menu.systemChoices
            guard choices.indices.contains(open) else { return nil }
            let choice = choices[open]
            return MenuSpeech.announcement(page: page, label: choice.label,
                                           value: choice.id == menu.chosenSystem ? MenuSpeech.inForce : nil)
        }
        return items.indices.contains(menu.focus) ? items[menu.focus].announcement(page: page) : nil
    }

    private func header(scopeFocused: Bool) -> some View {
        HStack(spacing: dp(12)) {
            DeviceMark()
            VStack(alignment: .leading, spacing: 0) {
                Text(menu.openDevice?.identity.name ?? "").font(TVType.dialogTitle).foregroundStyle(.white)
                    .lineLimit(1).accessibilityAddTraits(.isHeader)
                if let device = menu.openDevice {
                    Text("In force here: \(menu.inForce(device))").font(TVType.caption).foregroundStyle(Sov.slate400)
                }
            }
            Spacer(minLength: 0)
            SystemField(name: menu.systemChoice, focused: scopeFocused || menu.choicesFocus != nil)
                // The dropdown opens under the field, over the page.
                .overlay(alignment: .topLeading) {
                    if let open = menu.choicesFocus {
                        SystemChoices(choices: menu.systemChoices, chosen: menu.chosenSystem, focus: open)
                            .offset(y: dp(66))
                    }
                }
        }
    }

    /// What to do now: a bright banner while waiting for an input, else a quiet hint (or the
    /// last word: saved, not saved).
    private func banner(rows: [(offset: Int, element: MenuItem)]) -> some View {
        let capture = menu.capture
        return HStack(spacing: dp(10)) {
            Image(systemName: capture == nil ? "exclamationmark.circle" : "gamecontroller").font(.sov(dp(18)))
                .foregroundStyle(capture == nil ? Sov.slate400 : .white)
                .decorative()
            if let capture {
                let back = capture.identity.isKeyboard ? "Esc" : capture.identity.family.label(.east)
                Text("Press a button for ").font(.sov(dp(15))).foregroundStyle(.white)
                KeyCap(text: capture.label, accent: true)
                Text("  ·  tap \(back) to cancel, hold it to bind \(back)").font(.sov(dp(13))).foregroundStyle(Sov.slate300)
            } else {
                Text(menu.note ?? "Pick a button, then press what should drive it.").font(.sov(dp(14)))
                    .foregroundStyle(Sov.slate300)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, dp(14)).padding(.vertical, dp(10))
        .background(capture == nil ? .white.opacity(0.04) : Sov.accent.opacity(0.25), in: RoundedRectangle(cornerRadius: dp(10), style: .circular))
        .overlay { if capture != nil { RoundedRectangle(cornerRadius: dp(10), style: .circular).strokeBorder(Sov.accent, lineWidth: dp(1)) } }
        .padding(.vertical, dp(12))
        .announces(capture.map { capture in
            let back = capture.identity.isKeyboard ? "Esc" : capture.identity.family.label(.east)
            return "Press a button for \(capture.label). Tap \(back) to cancel, hold it to bind \(back)."
        } ?? menu.note)
    }

    private func bindingList(_ rows: [(offset: Int, element: MenuItem)], focus: Int) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: dp(4)) {
                    ForEach(rows, id: \.element.id) { index, item in
                        BindingRow(item: item, focused: index == focus,
                                   capturing: menu.capture != nil && menu.capture?.button.name == item.id)
                            .id(item.id)
                    }
                }
            }
            .onChange(of: focus, initial: true) { _, new in
                if items.indices.contains(new) { withAnimation(motion(.default, reduced: reduceMotion)) { proxy.scrollTo(items[new].id, anchor: .center) } }
            }
        }
    }
}

/// The *System* choice, as Android's `ChoiceField("System")` 280 dp wide: its label above a box
/// naming the system (or "All systems"); a click opens `SystemChoices` under it.
private struct SystemField: View {
    let name: String
    let focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: dp(6)) {
            TVMenuEyebrow(text: "System")
            HStack(spacing: dp(8)) {
                Text(name).font(.sov(dp(14))).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down").decorative().font(.sov(dp(13), .semibold))
                    .foregroundStyle(Sov.slate400)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, dp(12))
            .frame(height: dp(40))
            // As `TVBoxStyle`: the focus fill and the halo with the focus, the hairline always.
            .background(focused ? Sov.focusFill : .white.opacity(0.05), in: RoundedRectangle(cornerRadius: dp(8), style: .circular))
            .overlay(RoundedRectangle(cornerRadius: dp(8), style: .circular).strokeBorder(Sov.hairline, lineWidth: dp(1)))
            .focusHalo(focused, corner: dp(8))
        }
        .frame(width: dp(280))
        .menuControl(id: "scope", label: "System", value: name, focused: focused)
    }
}

/// The *System* dropdown, as Android's `DropdownMenu` (and `TVDropdown`, the sorts' and filters'):
/// "All systems", then each system, a tick on the one in force and the focused row lit. The
/// menu's polling drives it (up and down, a click chooses, Back closes), not tvOS's focus.
private struct SystemChoices: View {
    let choices: [(id: String?, label: String)]
    let chosen: String?
    let focus: Int

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(choices.enumerated()), id: \.offset) { i, choice in
                        HStack(spacing: dp(12)) {
                            ZStack {
                                if choice.id == chosen { Image(systemName: "checkmark").decorative().font(.sov(dp(12), .bold)) }
                            }
                            .frame(width: dp(14))
                            Text(choice.label).font(.sov(dp(14))).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Sov.slate200)
                        .padding(.horizontal, dp(12))
                        .frame(width: dp(280), height: dp(40))
                        // A menu's row keeps its own fill, no halo: the menu's rounded box would cut it.
                        .background(i == focus ? Sov.focusFill : .clear)
                        .menuControl(id: "system:\(choice.id ?? "all")", label: choice.label,
                                     value: choice.id == chosen ? MenuSpeech.inForce : nil, focused: i == focus)
                        .id(i)
                    }
                }
                .padding(.vertical, dp(8))
            }
            .onChange(of: focus, initial: true) { _, new in proxy.scrollTo(new, anchor: .center) }
        }
        .frame(width: dp(280), height: min(CGFloat(choices.count) * dp(40) + dp(16), dp(420)))
        // tvOS's scroll views don't clip: the lit row stays inside the box.
        .clipShape(RoundedRectangle(cornerRadius: dp(12), style: .circular))
        .background(Sov.panel, in: RoundedRectangle(cornerRadius: dp(12), style: .circular))
        .overlay(RoundedRectangle(cornerRadius: dp(12), style: .circular).strokeBorder(Sov.edge, lineWidth: dp(1)))
        .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
    }
}

/// A key cap: how an input or a console button is shown (the accent while it is being bound).
private struct KeyCap: View {
    let text: String
    var accent = false

    var body: some View {
        Text(text).font(.sov(dp(13), .bold)).foregroundStyle(.white).lineLimit(1)
            .padding(.horizontal, dp(8)).padding(.vertical, dp(3))
            .background(accent ? Sov.accent : .white.opacity(0.12), in: RoundedRectangle(cornerRadius: dp(6), style: .circular))
            .overlay(RoundedRectangle(cornerRadius: dp(6), style: .circular).strokeBorder(.white.opacity(accent ? 0.4 : 0.15), lineWidth: dp(1)))
    }
}

/// One of the system's buttons and what drives it: the console's label, then the bound inputs as
/// key caps. Focus is the halo's, over the focus fill; waiting for an input, it says so (the accent,
/// edged, with no halo).
private struct BindingRow: View {
    let item: MenuItem
    let focused: Bool
    let capturing: Bool

    var body: some View {
        HStack(spacing: dp(8)) {
            Text(item.title).font(TVType.rowLabel).foregroundStyle(.white).lineLimit(1)
            Spacer(minLength: 0)
            let keys = item.keys ?? []
            if capturing {
                Text("Press an input…").font(.sov(dp(13))).foregroundStyle(.white)
            } else if keys.isEmpty {
                Text("Not bound").font(.sov(dp(13))).foregroundStyle(Sov.slate500)
            } else {
                ForEach(Array(keys.prefix(3).enumerated()), id: \.offset) { _, key in KeyCap(text: key) }
            }
        }
        .padding(.horizontal, dp(12))
        .frame(height: dp(48))
        .background(
            capturing ? Sov.accent.opacity(0.35) : focused ? Sov.focusFill : .clear,
            in: RoundedRectangle(cornerRadius: dp(10), style: .circular))
        .overlay {
            if capturing { RoundedRectangle(cornerRadius: dp(10), style: .circular).strokeBorder(Sov.accent, lineWidth: dp(2)) }
        }
        .focusHalo(focused && !capturing, corner: dp(10))
        .menuControl(id: item.id, label: item.title, value: capturing ? "Press an input" : item.speech, focused: focused)
    }
}

/// The console's pad and the player's controller, each on its own panel, side by side or stacked.
private struct DiagramPanels: View {
    let diagrams: GameMenu.Diagrams
    let sideBySide: Bool

    var body: some View {
        if sideBySide {
            HStack(spacing: dp(8)) { panels }
        } else {
            VStack(spacing: dp(8)) { panels }
        }
    }

    @ViewBuilder private var panels: some View {
        if let system = diagrams.system { panel(system, diagrams.highlight.systemKeys) }
        if let controller = diagrams.controller {
            panel(controller, diagrams.highlight.controllerKeys)
        } else {
            Text("Keyboard: keys are listed by name.").font(.sov(dp(13))).foregroundStyle(Sov.slate400)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Sov.glass, in: RoundedRectangle(cornerRadius: dp(12), style: .circular))
        }
    }

    private func panel(_ layout: PadLayout, _ lit: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: dp(2)) {
            // The diagram itself carries the name.
            Text(layout.name).font(.sov(dp(12))).foregroundStyle(Sov.muted).padding(.leading, dp(4)).decorative()
            TVPadDiagram(layout: layout, lit: lit)
        }
        .padding(dp(12))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Sov.glass, in: RoundedRectangle(cornerRadius: dp(12), style: .circular))
    }
}

// MARK: - The moulded pad

private let bodyTop = Color(hex: 0x3A4357)
private let bodyBottom = Color(hex: 0x222836)
private let recessFill = Color(hex: 0x12151C)
private let keyTop = Color(hex: 0x5A647B)
private let keyBottom = Color(hex: 0x3A4255)
private let stickCap = Color(hex: 0x2A303D)
private let litFill = Sov.accent
/// The four D-pad keys, on a system's pad (RetroPad names) or a controller's (input names).
private let dpadKeys: Set<String> = ["UP", "DOWN", "LEFT", "RIGHT", "up", "down", "left", "right"]
private let stickKeys: Set<String> = ["L3", "R3", "l3", "r3"]

/// Face-button label colours by family, as the controllers print them.
private func faceColour(_ family: String, _ key: String) -> Color? {
    switch (family, key) {
    case ("xbox", "south"), ("generic", "south"): Color(hex: 0x4ADE80)
    case ("xbox", "east"), ("generic", "east"): Color(hex: 0xF87171)
    case ("xbox", "west"), ("generic", "west"): Color(hex: 0x60A5FA)
    case ("xbox", "north"), ("generic", "north"): Color(hex: 0xFACC15)
    case ("playstation", "south"): Color(hex: 0x93C5FD)
    case ("playstation", "east"): Color(hex: 0xFCA5A5)
    case ("playstation", "west"): Color(hex: 0xF9A8D4)
    case ("playstation", "north"): Color(hex: 0x86EFAC)
    default: nil
    }
}

/// A pad from the server's layout, drawn to look moulded rather than flat, as SovEmu.Android's
/// `PadDiagram`: the body's shapes merged into one shadowed, shaded silhouette with an edge;
/// recesses sunk into it; the D-pad as one cross; sticks as capped domes; face buttons in the
/// family's colours. The `lit` keys are the accent with a white edge.
struct TVPadDiagram: View {
    let layout: PadLayout
    let lit: Set<String>

    var body: some View {
        Canvas { context, size in
            let box = layout.visibleBounds
            let k = min(size.width / box.w, size.height / box.h)
            let dx = (size.width - box.w * k) / 2
            let dy = (size.height - box.h * k) / 2
            func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
                CGRect(x: dx + (x - box.x) * k, y: dy + (y - box.y) * k, width: w * k, height: h * k)
            }
            func rounded(_ r: CGRect, _ radius: Double) -> Path {
                Path(roundedRect: r, cornerRadius: min(radius * k, min(r.width, r.height) / 2), style: .circular)
            }
            func vertical(_ top: Color, _ bottom: Color, _ r: CGRect) -> GraphicsContext.Shading {
                .linearGradient(Gradient(colors: [top, bottom]), startPoint: CGPoint(x: r.midX, y: r.minY),
                                endPoint: CGPoint(x: r.midX, y: r.maxY))
            }

            // The body: one silhouette, shadowed, shaded top to bottom, with a faint edge.
            var silhouette = Path()
            for shape in layout.body where shape.tone == 0 {
                silhouette = silhouette.union(rounded(rect(shape.x, shape.y, shape.w, shape.h), shape.r))
            }
            let bounds = silhouette.boundingRect
            context.fill(silhouette.offsetBy(dx: 0, dy: dp(2.5)), with: .color(.black.opacity(0.35)))
            context.fill(silhouette, with: vertical(bodyTop, bodyBottom, bounds))
            context.stroke(silhouette, with: .color(.white.opacity(0.08)), lineWidth: dp(1))
            for shape in layout.body where shape.tone == 1 {
                let p = rounded(rect(shape.x, shape.y, shape.w, shape.h), shape.r)
                context.fill(p, with: .color(recessFill))
                context.stroke(p, with: .color(.black.opacity(0.4)), lineWidth: dp(1))
            }

            // The D-pad as one cross under its arms (its keys are four separate squares).
            let dpad = layout.keys.filter { dpadKeys.contains($0.key) }
            func arm(_ name: String) -> PadKey? { dpad.first { $0.key.lowercased() == name } }
            if dpad.count == 4, let up = arm("up"), let down = arm("down"), let left = arm("left"), let right = arm("right") {
                let column = rect(up.x, up.y, up.w, down.y + down.h - up.y)
                let row = rect(left.x, left.y, right.x + right.w - left.x, left.h)
                for r in [column, row] {
                    context.fill(Path(roundedRect: r, cornerRadius: 1.5 * k, style: .circular), with: vertical(keyTop, keyBottom, column))
                }
            }

            for key in layout.keys {
                let on = lit.contains(key.key)
                let r = rect(key.x, key.y, key.w, key.h)
                let p = rounded(r, key.r)
                if dpadKeys.contains(key.key) {
                    if on { context.fill(p, with: .color(litFill)) }
                } else if stickKeys.contains(key.key) {
                    drawStick(&context, r, on)
                } else {
                    context.fill(p, with: on ? .color(litFill) : vertical(keyTop, keyBottom, r))
                    context.stroke(p, with: .color(.white.opacity(0.12)), lineWidth: dp(0.75))
                }
                if on { context.stroke(p, with: .color(.white), lineWidth: dp(1.5)) }
                // The label, as large as fits: by its height, and by its width for longer labels.
                guard !key.label.isEmpty else { continue }
                let px = min(key.h * 0.62, key.w * 1.5 / Double(max(1, key.label.count))) * k
                let colour = on ? Color.white : faceColour(layout.id, key.key) ?? .white
                context.draw(Text(key.label).font(.sov(max(4, px), .bold)).foregroundStyle(colour),
                             at: CGPoint(x: r.midX, y: r.midY))
            }
        }
        .accessibilityLabel(layout.name)
    }

    /// A stick: a dark cap with a lighter, concave top.
    private func drawStick(_ context: inout GraphicsContext, _ r: CGRect, _ on: Bool) {
        let c = CGPoint(x: r.midX, y: r.midY)
        let radius = r.width / 2
        let outer = Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
        let inner = Path(ellipseIn: CGRect(x: c.x - radius * 0.7, y: c.y - radius * 0.7, width: radius * 1.4, height: radius * 1.4))
        context.fill(outer, with: .color(on ? litFill : stickCap))
        context.fill(inner, with: .radialGradient(
            Gradient(colors: [on ? litFill : keyBottom, on ? litFill.opacity(0.8) : keyTop]),
            center: CGPoint(x: c.x, y: c.y + radius * 0.2), startRadius: 0, endRadius: radius * 0.7))
        context.stroke(outer, with: .color(.white.opacity(0.1)), lineWidth: dp(0.75))
    }
}
