// Where the iPhone and iPad app and the Apple TV app draw the same screen differently: the
// presentation the shared screens ask for by intent, and each platform's way of giving it.
// A TV has no navigation bar, no inspector and no touch: a panel slides in from the right over a
// dimmed screen and takes the focus, as SovEmu.Android's TV side panels do, and Menu closes it.
import SovEmuKit
import SwiftUI
import WebRTC
#if os(tvOS)
import GameController
#endif

/// The video decoders a stream uses (and the capabilities report): on a TV, VP9 is the app's own
/// libvpx, on several threads and in 4:4:4 (`AppVideoDecoderFactory`, SovEmu.iOS#68); the paused
/// iPhone and iPad app keeps WebRTC's.
func videoDecoderFactory() -> RTCVideoDecoderFactory {
    #if os(tvOS)
    AppVideoDecoderFactory()
    #else
    RTCDefaultVideoDecoderFactory()
    #endif
}

extension ClientNoun {
    /// The client this app runs on, as the text a player sees names it ("This TV is falling
    /// behind."): the one place it is decided, from the idiom (an iPad is a tablet).
    @MainActor static var current: ClientNoun {
        switch UIDevice.current.userInterfaceIdiom {
        case .tv: .tv
        case .pad: .tablet
        default: .phone
        }
    }
}

/// A size for a phone or tablet, or a TV's (seen from across a room, at 1920 points wide).
func onTV(_ value: CGFloat, tv: CGFloat) -> CGFloat {
    #if os(tvOS)
    tv
    #else
    value
    #endif
}

extension View {
    /// A page title kept small: inline in the navigation bar on iOS; tvOS has no bar to put it in.
    @ViewBuilder func inlineTitle() -> some View {
        #if os(tvOS)
        self
        #else
        navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// A list drawn on the screen's own background rather than the system's grouped one.
    @ViewBuilder func plainListBackground() -> some View {
        #if os(tvOS)
        self
        #else
        scrollContentBackground(.hidden)
        #endif
    }

    /// The search field: always showing under the title on iOS; tvOS's own search screen, with
    /// its keyboard, on a TV.
    @ViewBuilder func searchField(_ text: Binding<String>, prompt: String) -> some View {
        #if os(tvOS)
        searchable(text: text, prompt: prompt)
        #else
        searchable(text: text, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
        #endif
    }

    /// A game's panel beside the page: an inspector on iOS (a sheet on an iPhone); on a TV, a
    /// panel over the right of the screen that keeps the focus until Menu closes it.
    @ViewBuilder func sidePanel<Panel: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder panel: @escaping () -> Panel
    ) -> some View {
        #if os(tvOS)
        modifier(TVSidePanel(isPresented: isPresented, panel: panel))
        #else
        inspector(isPresented: isPresented) {
            panel()
                .inspectorColumnWidth(min: 360, ideal: 420, max: 480)
                .presentationDetents([.medium, .large])
                .presentationBackground(Sov.surface)
        }
        #endif
    }

    /// The player's screen: no status bar on iOS; on a TV it holds the focus, so the remote's
    /// commands reach the player (which handles them).
    @ViewBuilder func playerChrome() -> some View {
        #if os(tvOS)
        focusable()
        #else
        statusBarHidden()
        #endif
    }

    /// A text field with a border on iOS; tvOS draws its own fields.
    @ViewBuilder func roundedField() -> some View {
        #if os(tvOS)
        self
        #else
        textFieldStyle(.roundedBorder)
        #endif
    }

    /// A game's or a system's card. On a TV the focused card grows by 5% inside the focus halo,
    /// as SovEmu.Android's `FocusCard`, and its caption keeps its colours (tvOS's `.plain` and
    /// `.card` styles put a white platter behind the whole label, and `.borderless` lifts only
    /// images, which a card without artwork has none of); a plain button elsewhere.
    @ViewBuilder func cardButtonStyle() -> some View {
        #if os(tvOS)
        buttonStyle(TVCardStyle())
        #else
        buttonStyle(.plain)
        #endif
    }
}

#if os(tvOS)
private struct TVCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TVCard(label: configuration.label)
    }
}

/// `FocusCard`'s look: no shadow and no ring of its own, the halo (scaled with the card, as
/// Android draws it inside the card's scaled layer) round its 12 dp corners.
private struct TVCard<Label: View>: View {
    let label: Label
    @Environment(\.isFocused) private var focused

    var body: some View {
        label
            .focusHalo(focused, corner: 12 * dp)
            .scaleEffect(focused ? 1.05 : 1)
            .animation(.easeOut(duration: 0.15), value: focused)
    }
}

/// The TV's side panel, as SovEmu.Android's `SidePanel`: 448 dp on the right edge, on the sheet's
/// colour with a hairline edge, over the scrim. Nothing behind it can take the focus while it is
/// open (the screen behind is disabled under the scrim), and Menu closes it, so the focus comes
/// back to the card that opened it.
private struct TVSidePanel<Panel: View>: ViewModifier {
    @Binding var isPresented: Bool
    let panel: () -> Panel
    @Namespace private var scope
    @Environment(\.resetFocus) private var resetFocus

    func body(content: Content) -> some View {
        ZStack(alignment: .trailing) {
            content
                .disabled(isPresented)
            if isPresented {
                Sov.scrim
                    .ignoresSafeArea()
                    .transition(.opacity)
                panel()
                    .frame(width: 448 * dp)
                    .frame(maxHeight: .infinity)
                    .background(Sov.sheet.ignoresSafeArea())
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Sov.hairline).frame(width: 1 * dp).ignoresSafeArea()
                    }
                    .focusSection()
                    .onExitCommand { isPresented = false }
                    .transition(.move(edge: .trailing))
            }
        }
        .focusScope(scope)
        // A disabled view keeps the focus it had: hand it to the panel once it is there, and back
        // to the page (the focus engine's choice) when it closes.
        .onChange(of: isPresented) { _, _ in
            DispatchQueue.main.async { resetFocus(in: scope) }
        }
        .animation(.easeOut(duration: 0.25), value: isPresented)
        .dimsNav(isPresented)
    }
}
#endif

#if os(tvOS)
/// A game's screen on tvOS: GameController's event view controller around it, which, while
/// `owned`, keeps every controller's and the remote's presses from UIKit (no Back, no focus
/// moves, no Play/Pause), so they reach the game and its menu through GameController alone.
struct GameControllers<Content: View>: UIViewControllerRepresentable {
    let owned: Bool
    let content: Content

    func makeUIViewController(context: Context) -> GCEventViewController {
        let events = GCEventViewController()
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = .clear
        events.addChild(host)
        host.view.frame = events.view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        events.view.addSubview(host.view)
        host.didMove(toParent: events)
        events.controllerUserInteractionEnabled = !owned
        return events
    }

    func updateUIViewController(_ events: GCEventViewController, context: Context) {
        events.controllerUserInteractionEnabled = !owned
        (events.children.first as? UIHostingController<Content>)?.rootView = content
    }
}
#endif
