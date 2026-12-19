import SwiftUI

/// Foggy, the studio's chibi panda mascot.
///
/// Drawn with SwiftUI shapes in Foggy's own blue (matching the Midnight app icon), so he looks
/// the same in every theme and follows light/dark appearance without shipping a bitmap. The
/// little float stops when Reduce Motion is on.
///
/// `assets/icon-ideas/README.md` documents every layer and coordinate, and how the Midnight app
/// icon and the other 1024 x 1024 previews are rendered from this view. Regenerate them with
/// `bash assets/icon-ideas/render.sh`.
struct MascotView: View {
    var size: CGFloat = 180
    var animated = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var floating = false

    private let ink = Color(red: 0.16, green: 0.16, blue: 0.21)
    private let fur = Color(red: 0.99, green: 0.985, blue: 0.97)
    /// Foggy's fixed hoodie blue, matching the Midnight icon (#007AFF).
    private let blue = Color(red: 0, green: 0.478, blue: 1)

    var body: some View {
        ZStack {
            fog
            character
            notes
        }
        .frame(width: 200, height: 200)
        .scaleEffect(size / 200)
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Foggy the panda mascot")
        .onAppear {
            guard animated, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                floating = true
            }
        }
    }

    private var fog: some View {
        ZStack {
            Circle()
                .fill(blue.opacity(0.09))
                .frame(width: 158, height: 158)
                .position(x: 100, y: 98)
            Ellipse()
                .fill(Color.primary.opacity(0.07))
                .frame(width: 136, height: 30)
                .position(x: 100, y: 183)
            Ellipse()
                .fill(Color.primary.opacity(0.05))
                .frame(width: 74, height: 20)
                .position(x: 45, y: 172)
            Ellipse()
                .fill(Color.primary.opacity(0.05))
                .frame(width: 68, height: 18)
                .position(x: 159, y: 170)
        }
        .offset(y: floating ? 2 : -2)
        .accessibilityHidden(true)
    }

    private var character: some View {
        ZStack {
            // Sleeve reaching out from behind the hoodie to the paw holding the microphone.
            Capsule()
                .fill(LinearGradient(colors: [blue.opacity(0.95), blue.opacity(0.72)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 13, height: 31)
                .overlay(Capsule().stroke(ink.opacity(0.25), lineWidth: 2))
                .rotationEffect(.degrees(59.4))
                .position(x: 145.5, y: 146)

            // Hoodie body and pocket.
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(LinearGradient(colors: [blue.opacity(0.95), blue.opacity(0.72)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 78, height: 62)
                .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(ink.opacity(0.25), lineWidth: 2))
                .position(x: 100, y: 158)
            Capsule()
                .fill(Color.white.opacity(0.22))
                .frame(width: 34, height: 8)
                .position(x: 100, y: 172)

            // Ears.
            ear(x: 56, y: 49)
            ear(x: 144, y: 49)

            // Head.
            Ellipse()
                .fill(LinearGradient(colors: [fur, Color(red: 0.945, green: 0.94, blue: 0.92)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 124, height: 108)
                .overlay(Ellipse().stroke(ink.opacity(0.35), lineWidth: 2.5))
                .position(x: 100, y: 96)

            // Spiky fringe on top of the head.
            Capsule().fill(ink).frame(width: 6, height: 19)
                .rotationEffect(.degrees(-28)).position(x: 91, y: 47)
            Capsule().fill(ink).frame(width: 6, height: 23)
                .rotationEffect(.degrees(4)).position(x: 100, y: 44)
            Capsule().fill(ink).frame(width: 6, height: 19)
                .rotationEffect(.degrees(30)).position(x: 110, y: 47)

            // Panda eye patches.
            Ellipse().fill(ink).frame(width: 36, height: 42)
                .rotationEffect(.degrees(15)).position(x: 73, y: 99)
            Ellipse().fill(ink).frame(width: 36, height: 42)
                .rotationEffect(.degrees(-15)).position(x: 127, y: 99)

            // Big anime eyes.
            eye(x: 74, y: 99)
            eye(x: 126, y: 99)

            // Blush, nose and mouth.
            Ellipse().fill(Color.pink.opacity(0.5)).frame(width: 20, height: 10)
                .position(x: 52, y: 123)
            Ellipse().fill(Color.pink.opacity(0.5)).frame(width: 20, height: 10)
                .position(x: 148, y: 123)
            Ellipse().fill(ink).frame(width: 10, height: 7)
                .position(x: 100, y: 116)
            MascotSmile()
                .stroke(ink, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                .frame(width: 20, height: 9)
                .position(x: 100, y: 126)

            // Paw and microphone held out to the side, clear of the chin.
            Capsule().fill(ink)
                .frame(width: 7.5, height: 34)
                .rotationEffect(.degrees(34.8))
                .position(x: 165, y: 129.5)
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.90), Color(white: 0.52)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 22, height: 22)
                .overlay(Circle().stroke(Color.white.opacity(0.55), lineWidth: 1.5))
                .overlay(Circle().fill(Color.white.opacity(0.35)).frame(width: 7, height: 7)
                    .offset(x: -4, y: -4))
                .position(x: 173, y: 118)
            Circle()
                .fill(fur)
                .frame(width: 17, height: 17)
                .overlay(Circle().stroke(ink.opacity(0.3), lineWidth: 1.8))
                .overlay(Capsule().fill(ink.opacity(0.22)).frame(width: 7, height: 1.5)
                    .rotationEffect(.degrees(55)))
                .position(x: 157, y: 141)
        }
        .offset(y: floating ? -4 : 3)
    }

    private func ear(x: CGFloat, y: CGFloat) -> some View {
        ZStack {
            Circle().fill(ink).frame(width: 38, height: 38)
                .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 2))
            Circle().fill(blue.opacity(0.6)).frame(width: 15, height: 15)
        }
        .position(x: x, y: y)
    }

    private func eye(x: CGFloat, y: CGFloat) -> some View {
        ZStack {
            Ellipse()
                .fill(LinearGradient(colors: [Color(red: 0.67, green: 0.52, blue: 1.0),
                                               Color(red: 0.42, green: 0.27, blue: 0.86),
                                               ink],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 21, height: 25)
                .overlay(Ellipse().stroke(Color.white.opacity(0.92), lineWidth: 1.5))
            Circle().fill(Color.white).frame(width: 8, height: 8).offset(x: -4, y: -6)
            Circle().fill(Color.white.opacity(0.9)).frame(width: 4, height: 4).offset(x: 4, y: 6)
            Circle().fill(Color.black.opacity(0.75)).frame(width: 6, height: 6).offset(y: 1)
        }
        .position(x: x, y: y)
    }

    private var notes: some View {
        ZStack {
            Image(systemName: "music.note")
                .font(.system(size: 23, weight: .semibold))
                .foregroundStyle(blue.opacity(0.85))
                .position(x: 174, y: 55)
                .offset(y: floating ? -6 : 5)
            Image(systemName: "music.note")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(blue.opacity(0.55))
                .scaleEffect(x: -1)
                .rotationEffect(.degrees(-12))
                .position(x: 29, y: 78)
                .offset(y: floating ? 5 : -5)
            Image(systemName: "sparkle")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color.yellow.opacity(0.9))
                .position(x: 44, y: 38)
                .opacity(floating ? 1 : 0.45)
        }
        .accessibilityHidden(true)
    }
}

/// Preference keys for showing or hiding the mascot.
enum FoggyPreferences {
    /// Settings ▸ Appearance toggle. Defaults to on so Foggy stays visible after updating.
    static let visibleKey = "showFoggy"
}

/// Foggy, unless he is hidden from his right-click menu or Settings ▸ Appearance.
struct FoggyView: View {
    var size: CGFloat = 180
    var animated = true
    var help = "Foggy the panda, your YuE Studio mascot."

    @AppStorage(FoggyPreferences.visibleKey) private var visible = true

    var body: some View {
        if visible {
            MascotView(size: size, animated: animated)
                .help(help)
                .contextMenu {
                    Button("Hide Foggy") { visible = false }
                        .help("Hide the panda mascot. Bring him back in Settings ▸ Appearance.")
                }
        }
    }
}

/// The little "w" smile under the panda's nose.
private struct MascotSmile: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let mid = rect.midX
        path.move(to: CGPoint(x: mid, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.midY + 1),
                          control: CGPoint(x: rect.minX + rect.width * 0.18, y: rect.maxY))
        path.move(to: CGPoint(x: mid, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.midY + 1),
                          control: CGPoint(x: rect.maxX - rect.width * 0.18, y: rect.maxY))
        return path
    }
}
