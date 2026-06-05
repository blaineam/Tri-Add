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
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Original game & inspiration")
                            .font(.subheadline.weight(.semibold))
                        Text("Austin & Blaine")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("Reborn in 2026 — rebuilt from the ground up.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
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

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}
