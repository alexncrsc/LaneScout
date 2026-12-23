import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var key = ""
    @State private var message = ""
    @State private var checking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Cheie Riot API").font(.headline)
            SecureField(model.hasKey ? "O cheie este deja salvată" : "RGAPI-…", text: $key)
                .textFieldStyle(.roundedBorder).onSubmit(save)
            Text("Cheia de development expiră după 24 de ore. Se salvează doar în Keychain, pe acest Mac.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Link("Obține o cheie", destination: URL(string: "https://developer.riotgames.com")!)
                Spacer()
                Button(checking ? "Se verifică…" : "Salvează", action: save)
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
                message = "Cheia funcționează și a fost salvată."
                key = ""
            }
            checking = false
        }
    }
}
