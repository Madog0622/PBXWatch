import SwiftUI

enum Theme {
    static let background = Color.black
    static let surface = Color(red: 0.10, green: 0.10, blue: 0.11)
    static let surfaceAlt = Color(red: 0.16, green: 0.16, blue: 0.18)
    static let stroke = Color.white.opacity(0.12)
    static let accent = Color(red: 0.98, green: 0.54, blue: 0.16)
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.7)
    static let success = Color(red: 0.10, green: 0.62, blue: 0.35)
    static let warning = Color(red: 0.84, green: 0.38, blue: 0.15)
}

struct SectionHeader: View {
    let title: String

    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundColor(Theme.textSecondary)
            Spacer()
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Theme.accent)
            .foregroundColor(.white)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1.0)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Theme.surfaceAlt)
            .foregroundColor(Theme.textPrimary)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Theme.stroke)
            )
            .opacity(configuration.isPressed ? 0.9 : 1.0)
    }
}
