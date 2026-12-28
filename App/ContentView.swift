import SwiftUI
import UIKit

private let accent = Color(red: 0xDB / 255, green: 0x2B / 255, blue: 0x5C / 255)
private let command = "curl -sL https://raw.githubusercontent.com/DerekDefense/DuoSpeed/main/duospeed.py | python3 -"

struct ContentView: View {
    @State private var tester = Tester()
    @AppStorage("address") private var address = ""
    @State private var pattern = "game"
    @State private var copied = false
    @State private var about = false
    @Environment(\.colorScheme) private var scheme

    private var host: String { address.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("DuoSpeed")
                        .font(.largeTitle.bold())
                    Spacer()
                    Button("About", systemImage: "info.circle") { about = true }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.glass)
                }
                connection
                controls
                if tester.verdict != nil || tester.message != nil { result }
                if !tester.steps.isEmpty { table }
                if let long = tester.sustained { longTest(long) }
            }
            .padding()
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .background {
            LinearGradient(colors: [Color.orange.opacity(scheme == .dark ? 0.30 : 0.25), accent.opacity(scheme == .dark ? 0.30 : 0.18)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .background(Color(.systemBackground))
                .ignoresSafeArea()
        }
        .tint(accent)
        .sheet(isPresented: $about) { AboutView() }
        .task(id: host) {
            #if targetEnvironment(simulator)
            if tester.stage() {
                address = "192.168.1.20"
                return
            }
            #endif
            await tester.look(for: host)
        }
    }

    private var connection: some View {
        card {
            TextField("PC address", text: $address)
                .keyboardType(.numbersAndPunctuation)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .disabled(tester.running)
            Text(tester.status)
                .font(.headline)
            if let warning = tester.link?.warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            Text("Run this on the PC:")
                .foregroundStyle(.secondary)
            Text(command)
                .font(.caption.monospaced())
                .textSelection(.enabled)
            Button(copied ? "Copied" : "Copy", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = command
                copied = true
            }
            .buttonStyle(.glass)
        }
    }

    private var controls: some View {
        card {
            Picker("Pattern", selection: $pattern) {
                Text("Like a game").tag("game")
                Text("Steady").tag("steady")
            }
            .pickerStyle(.segmented)
            .disabled(tester.running)
            Button {
                if tester.running {
                    tester.cancel()
                } else {
                    tester.start(host: host, pattern: pattern)
                }
            } label: {
                Text(tester.running ? "Cancel" : "Run Test")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(host.isEmpty)
        }
    }

    private var result: some View {
        card {
            if let verdict = tester.verdict {
                Text(verdict)
                    .font(.title.bold())
            }
            if let sentence = tester.sentence {
                Text(sentence)
            }
            if let message = tester.message {
                Text(message)
                    .foregroundStyle(.secondary)
            }
            if !tester.running, !tester.steps.isEmpty {
                ShareLink(item: tester.report) {
                    Label("Share Report", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.glass)
            }
        }
    }

    private var table: some View {
        card {
            Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("Asked")
                    Text("Arrived")
                    Text("Lost")
                    Text("Gap")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                ForEach(tester.steps) { step in
                    GridRow {
                        Text("\(step.asked)")
                        Text(String(format: "%.0f", step.arrived))
                        Text(String(format: "%.2f%% · %.0f/s", step.lost, step.lostPerSecond))
                        Text(String(format: "%.0f ms", step.gap))
                    }
                    .monospacedDigit()
                    .foregroundStyle(colour(step))
                    .opacity(step.done ? 1 : 0.6)
                }
            }
            .frame(maxWidth: .infinity)
            Text("Mbps")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let download = tester.download {
                Text(String(format: "TCP download: %.0f Mbps", download))
                    .font(.headline)
            }
        }
    }

    private func colour(_ step: Step) -> Color {
        step.clean ? .green : step.lost < 2 ? .yellow : .red
    }

    private func longTest(_ step: Step) -> some View {
        card {
            Text("60 s at \(step.asked) Mbps")
                .font(.headline)
            if !step.done {
                ProgressView(value: min(step.elapsed, Tester.longSeconds), total: Tester.longSeconds)
            }
            Text(String(format: "%.0f s · arrived %.0f Mbps · longest gap %.0f ms", step.elapsed, step.arrived, step.gap))
                .monospacedDigit()
            Text(String(format: "Lost %d packets · %.2f%% · %.0f/s", step.lostPackets, step.lost, step.lostPerSecond))
                .monospacedDigit()
                .foregroundStyle(colour(step))
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }
}
