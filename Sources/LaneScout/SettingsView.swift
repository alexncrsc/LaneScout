import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var key = ""
    @State private var message = ""
    @State private var checking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Riot API key").font(.headline)
            SecureField(model.hasKey ? "A key is already saved" : "RGAPI-…", text: $key)
                .textFieldStyle(.roundedBorder).onSubmit(save)
            Link(destination: URL(string: "https://developer.riotgames.com")!) {
                Label("Get a new key: developer.riotgames.com", systemImage: "arrow.up.right.square")
            }
            .pointerStyleLink()
            Text("Development keys expire after 24 hours. Your key is stored only in Keychain on this Mac.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(checking ? "Checking…" : "Save", action: save)
                    .keyboardShortcut(.defaultAction).disabled(trimmed.isEmpty || checking)
            }
            if !message.isEmpty { Text(message).font(.callout) }
            Divider()
            Text("LaneScout isn't endorsed by Riot Games and doesn't reflect the views or opinions of Riot Games or anyone officially involved in producing or managing Riot Games properties. Riot Games, and all associated properties are trademarks or registered trademarks of Riot Games, Inc.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20).frame(width: 400)
    }

    private var trimmed: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        guard !trimmed.isEmpty, !checking else { return }
        checking = true
        message = ""
        Task {
            if let error = await model.saveKey(trimmed) { message = error } else {
                message = "The key works and has been saved."
                key = ""
            }
            checking = false
        }
    }
}

private extension View {
    /// Cursorul „mână” peste link, unde sistemul îl oferă.
    @ViewBuilder func pointerStyleLink() -> some View {
        if #available(macOS 15, *) { pointerStyle(.link) } else { self }
    }
}
