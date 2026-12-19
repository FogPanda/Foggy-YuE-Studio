// Renders the Foggy icon concept previews from the app's SwiftUI mascot.
//
// Usage (normally called through assets/icon-ideas/render.sh):
//   swiftc -parse-as-library app/YuEStudio/Sources/YuEStudio/Mascot.swift \
//       assets/icon-ideas/RenderFoggyIcons.swift -o /tmp/render-foggy-icons
//   /tmp/render-foggy-icons assets/icon-ideas
//
// There are no bitmap inputs, AI image services, fonts or packages involved: every pixel comes
// from SwiftUI shapes, gradients and SF Symbols drawn by MascotView plus the three icon
// compositions below. Changing Mascot.swift and rerunning the script updates all previews.

import SwiftUI
import AppKit
import Foundation

/// Fixed accent for the preview files, so regenerating them does not inherit the Mac's current
/// system accent colour. This is SwiftUI's standard blue (#007AFF / rgb 0, 122, 255).
private let foggyPreviewAccent = Color(red: 0, green: 0.478, blue: 1)

/// The shared 1024x1024 macOS icon silhouette: a transparent canvas, a centred 860x860
/// continuous rounded rectangle (corner radius 195), a subtle top-left glass edge and a drop
/// shadow. Keeping the shape here makes all three concepts directly comparable as app icons.
struct IconCanvas<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            Color.clear
            content
                .frame(width: 860, height: 860)
                .accentColor(foggyPreviewAccent)
                .clipShape(RoundedRectangle(cornerRadius: 195, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 195, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.06)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing),
                                      lineWidth: 5)
                )
                .shadow(color: .black.opacity(0.30), radius: 20, y: 14)
        }
        .frame(width: 1024, height: 1024)
    }
}

private func star(_ size: CGFloat, _ opacity: Double) -> some View {
    Image(systemName: "sparkle")
        .font(.system(size: size, weight: .bold))
        .foregroundStyle(Color.white.opacity(opacity))
}

/// A — Midnight: little Foggy at centre stage on a navy/royal-blue night gradient with a moonlit
/// halo, glassy concentric rings, sparkles and quiet musical notes.
struct MidnightIcon: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.07, blue: 0.22),
                                    Color(red: 0.08, green: 0.16, blue: 0.45),
                                    Color(red: 0.10, green: 0.33, blue: 0.78)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle()
                .fill(RadialGradient(colors: [Color(red: 0.45, green: 0.72, blue: 1.0).opacity(0.75), .clear],
                                     center: .center, startRadius: 10, endRadius: 400))
                .frame(width: 800, height: 800).offset(y: -20)
            Circle().stroke(Color.white.opacity(0.10), lineWidth: 10)
                .frame(width: 640, height: 640).offset(y: -20)
            Circle().stroke(Color.white.opacity(0.07), lineWidth: 4)
                .frame(width: 730, height: 730).offset(y: -20)
            star(26, 0.85).offset(x: -290, y: -260)
            star(16, 0.65).offset(x: 285, y: -180)
            star(20, 0.75).offset(x: 300, y: 130)
            star(14, 0.55).offset(x: -305, y: 75)
            Image(systemName: "music.note")
                .font(.system(size: 78, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.16))
                .rotationEffect(.degrees(-12)).offset(x: -270, y: 160)
            Image(systemName: "music.note")
                .font(.system(size: 60, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.14))
                .rotationEffect(.degrees(14)).offset(x: 265, y: -225)
            MascotView(size: 790, animated: false).offset(y: 10)
        }
    }
}

/// B — Sunrise: a closer portrait over warm peach, coral and violet, with a bright halo, notes
/// and sparkles. The mascot is shifted slightly left so the raised mic stays inside the frame.
struct SunriseIcon: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 1.0, green: 0.77, blue: 0.38),
                                    Color(red: 1.0, green: 0.48, blue: 0.46),
                                    Color(red: 0.58, green: 0.30, blue: 0.74)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle()
                .fill(RadialGradient(colors: [Color.white.opacity(0.55), .clear],
                                     center: .center, startRadius: 10, endRadius: 380))
                .frame(width: 820, height: 820).offset(y: -60)
            Circle().stroke(Color.white.opacity(0.15), lineWidth: 9)
                .frame(width: 720, height: 720).offset(y: -50)
            Image(systemName: "music.note")
                .font(.system(size: 120, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.30))
                .rotationEffect(.degrees(-15)).offset(x: -295, y: -250)
            Image(systemName: "music.quarternote.3")
                .font(.system(size: 92, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.25))
                .offset(x: 285, y: 215)
            star(28, 0.85).offset(x: 275, y: -210)
            star(16, 0.7).offset(x: -300, y: 70)
            ZStack {
                MascotView(size: 1080, animated: false).offset(x: -35, y: -60)
            }
            .frame(width: 860, height: 860)
            .clipped()
        }
    }
}

/// C — Fog Bank: teal morning fog with Foggy peeking over a bank of puffy clouds; the mic and
/// paw sit above the cloud on the right so the pose is still readable.
struct FoggyCloudIcon: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.03, green: 0.20, blue: 0.27),
                                    Color(red: 0.04, green: 0.40, blue: 0.46),
                                    Color(red: 0.13, green: 0.63, blue: 0.66)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle()
                .fill(RadialGradient(colors: [Color(red: 0.55, green: 0.95, blue: 0.95).opacity(0.50), .clear],
                                     center: .center, startRadius: 10, endRadius: 390))
                .frame(width: 820, height: 820).offset(y: -70)
            star(22, 0.8).offset(x: -285, y: -245)
            star(16, 0.6).offset(x: 280, y: -180)
            star(18, 0.65).offset(x: 305, y: 35)
            Image(systemName: "music.note")
                .font(.system(size: 90, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.20))
                .rotationEffect(.degrees(14)).offset(x: 255, y: -260)
            Image(systemName: "music.note")
                .font(.system(size: 70, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.18))
                .scaleEffect(x: -1).offset(x: -275, y: -80)
            MascotView(size: 760, animated: false).offset(y: 18)
            // The cloud bank is drawn last, in front of Foggy's hoodie.
            ZStack {
                Ellipse().fill(Color(red: 0.88, green: 0.97, blue: 0.99))
                    .frame(width: 760, height: 230).offset(x: -40, y: 58)
                Circle().fill(Color(red: 0.94, green: 0.99, blue: 1.0))
                    .frame(width: 310, height: 310).offset(x: -210, y: -10)
                Circle().fill(Color(red: 0.91, green: 0.98, blue: 1.0))
                    .frame(width: 270, height: 270).offset(x: 95, y: -4)
                Circle().fill(Color(red: 0.85, green: 0.96, blue: 0.98))
                    .frame(width: 230, height: 230).offset(x: 275, y: 40)
                Ellipse().fill(Color.white.opacity(0.65))
                    .frame(width: 520, height: 80).offset(x: -10, y: -45)
            }
            .offset(y: 300)
        }
    }
}

@main
struct RenderFoggyIcons {
    @MainActor
    static func main() {
        let defaultOutput = FileManager.default.currentDirectoryPath + "/assets/icon-ideas"
        let outputDirectory = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : defaultOutput

        do {
            try FileManager.default.createDirectory(atPath: outputDirectory,
                                                    withIntermediateDirectories: true)
            let items: [(String, AnyView)] = [
                ("foggy-icon-a-midnight", AnyView(IconCanvas { MidnightIcon() })),
                ("foggy-icon-b-sunrise", AnyView(IconCanvas { SunriseIcon() })),
                ("foggy-icon-c-fogbank", AnyView(IconCanvas { FoggyCloudIcon() })),
            ]
            for (name, view) in items {
                let renderer = ImageRenderer(content: view)
                renderer.scale = 1 // points map 1:1 to pixels; the view is 1024x1024 at scale 1
                guard let cgImage = renderer.cgImage else {
                    fputs("error: ImageRenderer produced no image for \(name)\n", stderr)
                    exit(1)
                }
                let bitmap = NSBitmapImageRep(cgImage: cgImage)
                guard let data = bitmap.representation(using: .png, properties: [:]) else {
                    fputs("error: could not encode \(name).png\n", stderr)
                    exit(1)
                }
                let destination = URL(fileURLWithPath: outputDirectory)
                    .appendingPathComponent("\(name).png")
                try data.write(to: destination)
                print("wrote \(destination.path) (\(cgImage.width)x\(cgImage.height))")
            }
        } catch {
            fputs("error: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
