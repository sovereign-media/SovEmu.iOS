// The connection test on the Apple TV (SovEmu#395), from the Account screen's settings, over the
// whole screen. Counterparts: SovEmu.Android's feature-tv ConnectionTest.kt and SovEmu.Web's
// components/ConnectionTest.tsx: the title, the hint before a run, how a run is getting on, then
// the server's verdict and the result's rows, and the one button, which keeps the focus. Back
// closes it, and stops a run under way.

import SovEmuKit
import SwiftUI

/// One run at a time, its progress as it comes, and its result; the run is stopped when the
/// screen goes, so a partial result is never shown.
@MainActor @Observable
final class ConnectionTestModel {
    private(set) var running = false
    private(set) var progress: TestProgress?
    private(set) var result: ConnectionResult?
    private var run: Task<Void, Never>?

    func start(api: SovEmuAPI?) {
        guard !running, let api else { return }
        running = true
        progress = TestProgress(measuring: false, link: nil)
        run = Task {
            let outcome: ConnectionResult
            do {
                let servers = try await api.config().iceServers
                outcome = await runConnectionTest(api: api, iceServers: servers) { p in
                    Task { @MainActor [weak self] in if self?.running == true { self?.progress = p } }
                }
            } catch let error as APIError {
                outcome = .failed(error.message)
            } catch {
                outcome = .failed(error.localizedDescription)
            }
            guard !Task.isCancelled else { return }
            result = outcome
            running = false
            progress = nil
        }
    }

    func stop() {
        run?.cancel()
        run = nil
        running = false
    }
}

struct TVConnectionTest: View {
    let close: () -> Void
    @Environment(\.api) private var api
    @State private var model = ConnectionTestModel()
    @FocusState private var buttonFocused: Bool

    var body: some View {
        ZStack {
            Sov.surface.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 30) {
                Text(ConnectionTestText.title).font(.sov(45, .bold)).foregroundStyle(.white)
                content
                // Kept enabled while a run is under way, or it would lose the focus: a press then
                // does nothing (the model runs one at a time).
                Button {
                    model.start(api: api)
                } label: {
                    Label(label, systemImage: "gauge.with.dots.needle.33percent")
                }
                .buttonStyle(.launch())
                .focused($buttonFocused)
            }
            .padding(42)
            .frame(width: 960, alignment: .leading)
            .background(Sov.panel.opacity(0.95), in: RoundedRectangle(cornerRadius: 36))
            .overlay(RoundedRectangle(cornerRadius: 36).strokeBorder(Sov.edge, lineWidth: 3))
            .focusSection()
            .onExitCommand(perform: close)
        }
        .environment(\.colorScheme, .dark)
        .onAppear { buttonFocused = true }
        .onDisappear { model.stop() }
    }

    private var label: String {
        if model.running { return ConnectionTestText.testing }
        return model.result == nil ? ConnectionTestText.test : ConnectionTestText.again
    }

    @ViewBuilder private var content: some View {
        if model.running, let progress = model.progress {
            Text(progress.measuring
                ? ConnectionTestText.measuring(estimateKbps: progress.link?.estimateKbps ?? 0)
                : ConnectionTestText.connecting)
                .font(.sov(21)).foregroundStyle(Sov.slate300)
        } else if case .ok(let report) = model.result {
            ReportView(report: report)
        } else if case .failed(let reason) = model.result {
            line(symbol: "exclamationmark.circle", tint: Color(hex: 0xF59E0B), text: reason)
        } else {
            Text(ConnectionTestText.hint).font(.sov(21)).foregroundStyle(Sov.slate400)
        }
    }

    private struct ReportView: View {
        let report: TestReport

        var body: some View {
            VStack(alignment: .leading, spacing: 24) {
                if let verdict = report.verdict { VerdictView(verdict: verdict) }
                Grid(alignment: .leading, horizontalSpacing: 36, verticalSpacing: 6) {
                    ForEach(reportRows(report), id: \.label) { row in
                        GridRow {
                            Text(row.label).foregroundStyle(Sov.slate400)
                            Text(row.value).foregroundStyle(.white)
                        }
                        .font(.sov(21))
                    }
                }
            }
        }
    }

    /// The server's sentence, as it words it; its level picks the icon, and one this app does not
    /// know the neutral one.
    private struct VerdictView: View {
        let verdict: WireProtocol.TestResult

        var body: some View {
            let (symbol, tint): (String, Color) = switch verdict.level {
            case "good": ("checkmark.circle", Color(hex: 0x34D399))
            case "limited": ("exclamationmark.circle", Color(hex: 0xF59E0B))
            case "slow": ("wifi.exclamationmark", Sov.red400)
            default: ("info.circle", Sov.slate400)
            }
            line(symbol: symbol, tint: tint, text: verdict.line)
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

/// An icon and a sentence beside it, wrapping.
private func line(symbol: String, tint: Color, text: String) -> some View {
    HStack(alignment: .top, spacing: 18) {
        Image(systemName: symbol).font(.sov(30)).foregroundStyle(tint)
        Text(text).font(.sov(21)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
    }
}
