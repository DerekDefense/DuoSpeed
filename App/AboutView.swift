import SwiftUI

let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
private let page = URL(string: "https://github.com/DerekDefense/DuoSpeed")!
private let licence = URL(string: "https://github.com/DerekDefense/DuoSpeed/blob/main/LICENSE")!

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("DuoSpeed").font(.title.bold())
                        Text("Version \(appVersion)").foregroundStyle(.secondary)
                        Text("Shares no code with DuoLight")
                    }
                }
                Section {
                    Link("DuoSpeed on GitHub", destination: page)
                    Link("Licence: GPL-3.0", destination: licence)
                }
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done") { dismiss() }
            }
        }
        .presentationDetents([.medium])
    }
}
