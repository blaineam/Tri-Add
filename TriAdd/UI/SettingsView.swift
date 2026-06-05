import SwiftUI
import TriAddCore

struct SettingsView: View {
    @EnvironmentObject private var audio: AudioManager
    @EnvironmentObject private var store: GameStore
    @EnvironmentObject private var gameCenter: GameCenterManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Audio") {
                    Toggle("Music", isOn: $audio.musicEnabled)
                    Toggle("Sound Effects", isOn: $audio.sfxEnabled)
                }
                Section("Progress") {
                    LabeledContent("Best Score", value: "\(store.bestScore)")
                    LabeledContent("Max Difficulty", value: "\(Int(store.maxDifficulty * 100))%")
                    Button("Game Center") { gameCenter.showDashboard() }
                }
                Section("Achievements") {
                    ForEach(Achievements.registry) { ach in
                        HStack {
                            Image(systemName: store.achievements.unlocked.contains(ach.id)
                                  ? "checkmark.seal.fill" : "seal")
                                .foregroundStyle(store.achievements.unlocked.contains(ach.id) ? .green : .secondary)
                            VStack(alignment: .leading) {
                                Text(ach.title).font(.subheadline.weight(.semibold))
                                Text(ach.detail).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section("Credits") {
                    VStack(alignment: .leading, spacing: 4) {
                        creditRow("Original game", "Austin Buck & Blaine Miller")
                        creditRow("The name “Tri-Add”", "Crystal Buck")
                        creditRow("2026 rebuild", "Blaine Miller")
                    }
                    .padding(.vertical, 2)
                }
                Section("The Story") {
                    Text(originStory)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 2)
                }
                Section {
                    LabeledContent("Version", value: appVersion)
                } footer: {
                    Text("Tri-Add — no ads, no tracking. Made with ❤️")
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func creditRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.subheadline.weight(.semibold))
            Text(value).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private let originStory = """
    Tri-Add started as a late-night idea right after high school — an offhand "what if" \
    one evening between friends. By the next day it was a whole app. Austin Buck and Blaine \
    Miller built the original in about 24 hours: an idea one night, a shipped game the next, \
    fueled by friendship and the fun of making something together. Crystal Buck gave it its \
    name. This version is a complete, ground-up rebuild more than a decade later — modern \
    tools, modern polish, and a few features we always wished it had — staying faithful to \
    the spirit of that time and the fun we shared.
    """

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}
