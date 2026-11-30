import SwiftUI

struct DynamicIslandBanner: View {
    let status: DynamicIslandStatus
    let gazeState: GazeState
    let focusScore: Int

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(gazeState.accentColor)
                .frame(width: 8, height: 8)
                .shadow(color: gazeState.accentColor, radius: 6)

            Text(status.badgeText)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.abyssInk)
                .lineLimit(1)

            Spacer(minLength: 8)

            Text("\(focusScore)%")
                .font(.system(size: 12, weight: .heavy, design: .monospaced))
                .foregroundStyle(gazeState.accentColor)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            Capsule()
                .fill(Color.white)
                .overlay(
                    Capsule()
                        .strokeBorder(gazeState.accentColor.opacity(0.35), lineWidth: 1.2)
                )
        )
        .shadow(color: Color(hex: "#8C7E6A").opacity(0.14), radius: 8, y: 3)
        .accessibilityIdentifier("dynamicIslandBanner")
    }
}
