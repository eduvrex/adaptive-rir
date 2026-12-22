//
//  Theme.swift
//  AdaptiveRIR
//
//  Dark-first bento design: near-black screen, flat cards, one colour per
//  metric (orange = load/strength, purple = effort/RIR, green = recovery/
//  consistency), big rounded numerals with small units.
//

import SwiftUI
import UIKit

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum Theme {
    // Metric colours
    static let orange = Color(red: 1.00, green: 0.48, blue: 0.24)
    static let purple = Color(red: 0.58, green: 0.50, blue: 1.00)
    static let green = Color(red: 0.19, green: 0.80, blue: 0.56)
    static let red = Color(red: 1.00, green: 0.36, blue: 0.37)

    // Surfaces (system semantic colours: black / #1C1C1E / #2C2C2E in dark)
    static let screen = Color(.systemGroupedBackground)
    static let card = Color(.secondarySystemGroupedBackground)
    static let inset = Color(.tertiarySystemGroupedBackground)

    static let corner: CGFloat = 22
    /// Readable line length on iPad; no effect on iPhone.
    static let maxContentWidth: CGFloat = 640
    /// Space the floating tab bar needs under scrolling content.
    static let tabBarInset: CGFloat = 96

    static func numeral(_ size: CGFloat = 32) -> Font {
        .system(size: size, weight: .bold, design: .rounded)
    }
}

// MARK: - Cards & layout

struct CardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}

/// Standard scrolling screen: grouped background, padded column, iPad width cap.
struct ScreenModifier: ViewModifier {
    func body(content: Content) -> some View {
        ScrollView {
            content
                .frame(maxWidth: Theme.maxContentWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
        .background(Theme.screen)
        .scrollDismissesKeyboard(.interactively)
    }
}

// MARK: - Buttons

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.vertical, 14)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(Theme.orange, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.orange)
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .background(Theme.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

// MARK: - Small components

struct SectionLabel: View {
    let text: String
    var body: some View {
        // textCase keeps the real string for VoiceOver (an uppercased string
        // can be spelled out letter by letter); the header trait feeds the rotor.
        Text(text)
            .textCase(.uppercase)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .kerning(0.6)
            .accessibilityAddTraits(.isHeader)
    }
}

struct Pill: View {
    let text: String
    var color: Color = Theme.orange
    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }
}

/// Big number with a small unit, e.g. 145 kg.
struct Numeral: View {
    let value: String
    var unit: String? = nil
    var color: Color = .primary
    var size: CGFloat = 32

    /// 1 at the default text size, growing with Dynamic Type. Capped so a
    /// half-width tile still fits "150 kg" at the largest sizes.
    @ScaledMetric(relativeTo: .title) private var typeScale: CGFloat = 1

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .font(Theme.numeral(size * min(typeScale, 1.5)))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let unit { Text(unit).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([value, unit].compactMap { $0 }.joined(separator: " "))
    }
}

/// Filled segments out of a total, like a stepped progress bar.
struct SegmentedBar: View {
    let filled: Int
    let total: Int
    var color: Color = Theme.orange
    var height: CGFloat = 10

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<max(total, 1), id: \.self) { index in
                RoundedRectangle(cornerRadius: 3)
                    .fill(index < filled ? color : Theme.inset)
                    .frame(height: height)
            }
        }
    }
}

/// Bento stat tile: label, numeral, and a small chart or bar underneath.
struct StatTile<Content: View>: View {
    let label: String
    let value: String
    var unit: String? = nil
    var color: Color = Theme.orange
    var valueSize: CGFloat = 28
    /// Fuller name for VoiceOver when the visible title is short ("Squat" → "Squat training max").
    var spokenLabel: String? = nil
    /// What the chart or caption under the number says, for VoiceOver.
    var detail: String? = nil
    @ViewBuilder var content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(label).font(.subheadline.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                Spacer(minLength: 0)
            }
            Numeral(value: value, unit: unit, size: valueSize)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            content()
        }
        .card()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([(spokenLabel ?? label) + ":", value, unit].compactMap { $0 }.joined(separator: " ") + (detail.map { ". " + $0 } ?? ""))
    }
}

struct EmptyCard: View {
    let title: String
    let message: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(.secondary)
        }
        .card()
    }
}

extension SlotRole {
    var label: String {
        switch self {
        case .main: return "Main"
        case .auxiliary: return "Variation"
        case .accessory: return "Accessory"
        }
    }

    var color: Color {
        switch self {
        case .main: return Theme.orange
        case .auxiliary: return Theme.purple
        case .accessory: return .secondary
        }
    }
}

extension View {
    func card() -> some View { modifier(CardModifier()) }
    func screen() -> some View { modifier(ScreenModifier()) }
    func primaryButton() -> some View { buttonStyle(PrimaryButtonStyle()) }
    func secondaryButton() -> some View { buttonStyle(SecondaryButtonStyle()) }
    /// Keeps scrolling content clear of the floating tab bar. Apply it to each
    /// tab page's own scroll view (root and pushed pages): an inset set outside
    /// the NavigationStack doesn't reach the pages inside it.
    func tabBarInset() -> some View {
        safeAreaPadding(.bottom, Theme.tabBarInset)
    }
}

// MARK: - Number entry

/// Text-backed numeric field: the bound value updates on every keystroke, so
/// tapping a button right after typing never loses the number.
struct NumberField: View {
    @Binding var value: Double
    var placeholder = "0"
    var integer = false
    var alignment: TextAlignment = .center

    @State private var text = ""

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(integer ? .numberPad : .decimalPad)
            .multilineTextAlignment(alignment)
            .onAppear { text = value == 0 ? "" : WeightFormat.string(value) }
            .onChange(of: text) { _, newText in
                value = Self.parse(newText)
            }
            .onChange(of: value) { _, newValue in
                if Self.parse(text) != newValue { text = newValue == 0 ? "" : WeightFormat.string(newValue) }
            }
    }

    /// Lenient, bounded parse: comma decimals, never NaN/∞, never negative.
    static func parse(_ text: String) -> Double {
        let value = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) ?? 0
        guard value.isFinite else { return 0 }
        return min(max(value, 0), PlanEngine.maximumWeight)
    }
}

enum Keyboard {
    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

// MARK: - Floating tab bar

struct FloatingTabBar: View {
    @Binding var selection: AppTab
    let isLive: Bool
    let onStart: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            item(.today, "Today", "house.fill")
            item(.plan, "Plan", "calendar")
            startButton
            item(.trends, "Trends", "chart.bar.fill")
            item(.profile, "Profile", "person.crop.circle")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
        .padding(.horizontal, 20)
        .padding(.bottom, 6)
        .frame(maxWidth: Theme.maxContentWidth)
        // Like the system tab bar, stop growing before the labels break mid-word.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func item(_ tab: AppTab, _ title: String, _ icon: String) -> some View {
        Button {
            selection = tab
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 20, weight: .semibold))
                Text(title).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(selection == tab ? Color.primary : Color.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier("tab-\(tab.rawValue)")
        .accessibilityAddTraits(selection == tab ? [.isSelected] : [])
    }

    private var startButton: some View {
        Button(action: onStart) {
            Image(systemName: isLive ? "play.fill" : "bolt.fill")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 58, height: 58)
                .background(
                    LinearGradient(colors: [Theme.orange, Theme.orange.opacity(0.75)], startPoint: .top, endPoint: .bottom),
                    in: Circle()
                )
                .shadow(color: Theme.orange.opacity(0.55), radius: 14, y: 4)
        }
        .buttonStyle(.plain)
        .offset(y: -10)
        .accessibilityLabel(isLive ? "Resume workout" : "Start workout")
        .accessibilityIdentifier("tab-start")
    }
}
