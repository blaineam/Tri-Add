import SwiftUI
import TriAddCore

/// Shared match-setup UI (mode + round pickers + a CTA) styled like Ridgeshot's
/// iMessage menu — compact gradient-filled pills, tiny tracked section labels,
/// and an accent-gradient action button in rounded heavy type. Used by BOTH the
/// in-app Game Center lobby and the iMessage new-match screen so they look
/// identical. Pure SwiftUI + TriAddCore so it links into the extension.
struct MatchSetupView: View {
    @Binding var mode: MatchMode
    @Binding var rounds: Int
    var roundOptions: [Int] = [5, 8, 10, 15, 20]
    var ctaTitle: String
    var ctaIcon: String
    var ctaEnabled: Bool = true
    var onStart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SetupSectionLabel(String(localized: "MODE"))
            HStack(spacing: 8) {
                ModeChoicePill(mode: .competitive, selected: mode == .competitive) { mode = .competitive }
                ModeChoicePill(mode: .coop, selected: mode == .coop) { mode = .coop }
            }

            SetupSectionLabel(String(localized: "ROUNDS")).padding(.top, 2)
            HStack(spacing: 6) {
                ForEach(roundOptions, id: \.self) { n in
                    RoundPill(n: n, selected: rounds == n) { rounds = n }
                }
            }

            AccentButton(title: ctaTitle, icon: ctaIcon, enabled: ctaEnabled, action: onStart)
                .accessibilityIdentifier("setup.cta")
                .padding(.top, 6)
        }
    }
}

struct SetupSectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .heavy, design: .rounded)).tracking(3)
            .foregroundStyle(.white.opacity(0.8))
            .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
    }
}

private struct ModeChoicePill: View {
    let mode: MatchMode
    let selected: Bool
    let action: () -> Void

    private var tint: Color { mode == .competitive ? .pink : .green }
    private var title: String { mode == .competitive ? String(localized: "Versus") : String(localized: "Co-op") }
    private var icon: String { mode == .competitive ? "flag.checkered" : "person.2.fill" }
    private var blurb: String { mode == .competitive ? String(localized: "High score wins") : String(localized: "Shared streak") }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Label(title, systemImage: icon)
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                Text(blurb).font(.system(size: 10, weight: .medium, design: .rounded)).opacity(0.85)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(
                selected
                    ? AnyShapeStyle(LinearGradient(colors: [tint, tint.opacity(0.72)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing))
                    : AnyShapeStyle(.ultraThinMaterial)
            )
            .foregroundStyle(selected ? .white : .primary)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? tint : .white.opacity(0.12), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: selected ? tint.opacity(0.4) : .clear, radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(mode == .competitive ? "setup.mode.competitive" : "setup.mode.coop")
        .uiTestValue(selected ? "selected" : "unselected")
    }
}

private struct RoundPill: View {
    let n: Int
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text("\(n)")
                .font(.system(size: 16, weight: .heavy, design: .rounded)).monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(
                    selected
                        ? AnyShapeStyle(LinearGradient(colors: [.cyan, .blue],
                                                       startPoint: .top, endPoint: .bottom))
                        : AnyShapeStyle(.ultraThinMaterial)
                )
                .foregroundStyle(selected ? .white : .primary)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Color.cyan : .white.opacity(0.12), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("setup.rounds.\(n)")
        .uiTestValue(selected ? "selected" : "unselected")
    }
}

struct AccentButton: View {
    let title: String
    let icon: String
    var enabled: Bool = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.system(size: 16, weight: .heavy, design: .rounded))
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(LinearGradient(colors: [.cyan, .blue],
                                       startPoint: .leading, endPoint: .trailing))
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .blue.opacity(0.4), radius: 10, y: 5)
            .opacity(enabled ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
