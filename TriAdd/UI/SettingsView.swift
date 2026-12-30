import SwiftUI
import MillerKit
import TriAddCore

struct SettingsView: View {
    @EnvironmentObject private var audio: AudioManager
    @EnvironmentObject private var store: GameStore
    @EnvironmentObject private var gameCenter: GameCenterManager
    @Environment(\.dismiss) private var dismiss
    private let packs = PackStore.shared
    @State private var showPacks = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Audio") {
                    Toggle("Music", isOn: $audio.musicEnabled)
                        .accessibilityIdentifier("settings.music")
                    Toggle("Sound Effects", isOn: $audio.sfxEnabled)
                        .accessibilityIdentifier("settings.sfx")
                }
                Section("Progress") {
                    LabeledContent("Best Score") {
                        Text(verbatim: "\(store.bestScore)").accessibilityIdentifier("settings.bestScore")
                    }
                    LabeledContent("Max Difficulty") {
                        Text(verbatim: "\(Int(store.maxDifficulty * 100))%").accessibilityIdentifier("settings.maxDifficulty")
                    }
                    Button("Game Center") { gameCenter.showDashboard() }
                        .accessibilityIdentifier("settings.gameCenter")
                }
                Section("Achievements") {
                    ForEach(Achievements.registry) { ach in
                        HStack(spacing: 12) {
                            AchievementBadge(achievementID: ach.id,
                                             unlocked: store.achievements.unlocked.contains(ach.id))
                            VStack(alignment: .leading) {
                                Text(ach.localizedTitle).font(.subheadline.weight(.semibold))
                                    .accessibilityIdentifier("settings.achievement.\(ach.id)")
                                    .uiTestValue(store.achievements.unlocked.contains(ach.id) ? "unlocked" : "locked")
                                Text(ach.localizedDetail).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section {
                    lookRow(nil)
                    ForEach(GamePack.lookPacks) { lookRow($0) }
                    Button("Packs and plans") { showPacks = true }
                        .accessibilityIdentifier("settings.packs")
                } header: {
                    Text("Look & Sound")
                } footer: {
                    Text("Optional. Changes only the backdrop colours and the music. The mixing colours, scoring and accessibility features never change, and the classic look stays free.")
                }
                Section("Credits") {
                    VStack(alignment: .leading, spacing: 4) {
                        creditRow(String(localized: "Original game"), "Austin Buck & Blaine Miller")
                        creditRow(String(localized: "The name “Tri-Add”"), "Crystal Buck")
                        creditRow(String(localized: "2026 rebuild"), "Blaine Miller")
                    }
                    .padding(.vertical, 2)
                }
                Section("The Story") {
                    Text(originStory)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 2)
                }
                LoveThisAppSection(app: .triAdd)
                // Version came from a hand-rolled Info.plist read, and there was
                // no privacy-policy row at all. AboutSection owns both: the
                // version from the app bundle, the policy from the one URL that
                // actually resolves.
                AboutSection(app: .triAdd)
                // A row of its own, last: always here, for anyone, and well away from the rating row.
                Section { SupportDisclosure(app: .triAdd, surface: .feedback).accessibilityIdentifier("settings.reportProblem") }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("settings.done")
                }
            }
        }
        .sheet(isPresented: $showPacks) { PackSheet(isPresented: $showPacks) }
    }

    /// One choice in the Look & Sound list. A locked pack opens the pack sheet
    /// instead of selecting.
    private func lookRow(_ pack: GamePack?) -> some View {
        let unlocked = pack.map { packs.isUnlocked($0) } ?? true
        let selected = packs.effectiveLook == pack
        let palette = pack?.palette ?? .classic
        return Button {
            if unlocked { packs.selectLook(pack) } else { showPacks = true }
        } label: {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    ForEach([palette.first, palette.second, palette.third], id: \.self) { c in
                        Circle().fill(c).frame(width: 14, height: 14)
                    }
                }
                .accessibilityHidden(true)
                Text(pack?.displayName ?? String(localized: "Classic"))
                Spacer()
                if !unlocked {
                    Image(systemName: "lock.fill").foregroundStyle(.secondary)
                } else if selected {
                    Image(systemName: "checkmark").foregroundStyle(.tint)
                }
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
        .accessibilityIdentifier("settings.look.\(pack?.rawValue ?? "classic")")
        .uiTestValue(!unlocked ? "locked" : selected ? "selected" : "available")
    }

    private func creditRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.subheadline.weight(.semibold))
            Text(value).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private let originStory = String(localized: """
    Tri-Add started as a late-night idea right after high school — an offhand "what if" \
    one evening between friends. By the next day it was a whole app. Austin Buck and Blaine \
    Miller built the original in about 24 hours: an idea one night, a shipped game the next, \
    fueled by friendship and the fun of making something together. Crystal Buck gave it its \
    name. This version is a complete, ground-up rebuild more than a decade later — modern \
    tools, modern polish, and a few features we always wished it had — staying faithful to \
    the spirit of that time and the fun we shared.
    """)

}
