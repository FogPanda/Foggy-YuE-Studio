import SwiftUI
import AppKit

/// Pure geometry for the floating mascot: where he sits in a container and how large he is.
///
/// The stored position is a fraction of the *usable* travel range, so the same saved placement
/// keeps Foggy inside the window at every window size. A negative or missing fraction means
/// "use the default spot", which keeps first launch predictable.
enum FoggyLayout {
    static let defaultSize: Double = 96
    static let smallSize: Double = 64
    static let largeSize: Double = 192
    static let minimumSize: Double = 44
    static let maximumSize: Double = 320

    /// Top-right of the main window, just below the Songs heading.
    static let defaultCenterX: Double = 0.98
    static let defaultCenterY: Double = 0.07
    static let unsetCenter: Double = -1

    static func clampSize(_ size: Double) -> Double {
        guard size.isFinite else { return defaultSize }
        return min(max(size, minimumSize), maximumSize)
    }

    private static func fraction(_ value: Double, fallback: Double) -> Double {
        guard value.isFinite, value >= 0 else { return fallback }
        return min(value, 1)
    }

    /// The center point for a stored normalized position, clamped so Foggy stays inside the
    /// container whenever the container is large enough to hold him.
    static func center(x: Double, y: Double, size: Double, in container: CGSize) -> CGPoint {
        guard container.width > 0, container.height > 0 else { return .zero }
        let side = CGFloat(clampSize(size))
        let nx = CGFloat(fraction(x, fallback: defaultCenterX))
        let ny = CGFloat(fraction(y, fallback: defaultCenterY))
        let travelX = max(0, container.width - side)
        let travelY = max(0, container.height - side)
        let x = side <= container.width ? side / 2 + nx * travelX : container.width / 2
        let y = side <= container.height ? side / 2 + ny * travelY : container.height / 2
        return CGPoint(x: x, y: y)
    }

    /// Convert a dragged center point back to the stored fraction of usable travel.
    static func normalizedCenter(for center: CGPoint, size: Double, in container: CGSize) -> CGPoint? {
        guard container.width > 0, container.height > 0 else { return nil }
        let side = CGFloat(clampSize(size))
        let travelX = max(0, container.width - side)
        let travelY = max(0, container.height - side)
        let x = travelX > 0 ? min(max((center.x - side / 2) / travelX, 0), 1) : 0.5
        let y = travelY > 0 ? min(max((center.y - side / 2) / travelY, 0), 1) : 0.5
        return CGPoint(x: x, y: y)
    }
}

/// The movable, resizable Foggy in the main window.
///
/// Drag the panda to move him; drag the round corner handle or pinch to resize. Position and size
/// are saved in UserDefaults and restored on the next launch. Right-click for size presets, a
/// reset and Hide Foggy. The same visibility preference as the other mascot appearances is used.
struct MovableFoggyOverlay: View {
    @AppStorage(FoggyPreferences.visibleKey) private var visible = true
    @AppStorage(FoggyPreferences.sizeKey) private var storedSize = FoggyLayout.defaultSize
    @AppStorage(FoggyPreferences.centerXKey) private var centerX = FoggyLayout.unsetCenter
    @AppStorage(FoggyPreferences.centerYKey) private var centerY = FoggyLayout.unsetCenter

    @State private var moveStart: CGPoint?
    @State private var resizeStartSize: Double?
    @State private var resizeTopLeft: CGPoint?
    @State private var pinchStartSize: Double?
    @State private var hovering = false

    private let coordinateSpace = "foggy-window"

    var body: some View {
        GeometryReader { geometry in
            if visible {
                let size = FoggyLayout.clampSize(storedSize)
                let center = FoggyLayout.center(x: centerX, y: centerY, size: size, in: geometry.size)
                ZStack(alignment: .bottomTrailing) {
                    MascotView(size: size)
                        .frame(width: size, height: size)
                        .contentShape(Rectangle())
                        .gesture(moveGesture(size: size, container: geometry.size))
                        .simultaneousGesture(magnifyGesture(size: size, container: geometry.size))
                    if hovering || resizeStartSize != nil {
                        resizeHandle(size: size, container: geometry.size)
                            .transition(.opacity)
                    }
                }
                .frame(width: size, height: size)
                .onHover { hovering = $0 }
                .animation(.easeInOut(duration: 0.12), value: hovering)
                .contextMenu {
                    Button("Reset position and size") { resetPlacement() }
                        .help("Put Foggy back at the top-right of the main window at his default size.")
                    Divider()
                    Button("Small") { storedSize = FoggyLayout.smallSize }
                        .help("Make Foggy smaller without dragging the corner handle.")
                    Button("Medium") { storedSize = FoggyLayout.defaultSize }
                        .help("Use the default Foggy size.")
                    Button("Large") { storedSize = FoggyLayout.largeSize }
                        .help("Make Foggy larger without dragging the corner handle.")
                    Divider()
                    Button("Hide Foggy") { visible = false }
                        .help("Hide the panda mascot. Bring him back in Settings ▸ Appearance.")
                }
                .help("Drag Foggy to move him. Point at him to reveal the corner resize handle, or pinch to resize. Right-click for size presets and Reset.")
                .accessibilityLabel("Foggy the panda mascot")
                .accessibilityHint("Drag to move. Drag the corner handle to resize.")
                .position(center)
            }
        }
        .coordinateSpace(name: coordinateSpace)
        .allowsHitTesting(visible)
    }

    private func moveGesture(size: Double, container: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named(coordinateSpace))
            .onChanged { value in
                if moveStart == nil {
                    moveStart = FoggyLayout.center(x: centerX, y: centerY, size: size, in: container)
                }
                guard let start = moveStart else { return }
                let point = CGPoint(x: start.x + value.translation.width,
                                    y: start.y + value.translation.height)
                guard let normalized = FoggyLayout.normalizedCenter(for: point, size: size, in: container) else { return }
                centerX = Double(normalized.x)
                centerY = Double(normalized.y)
            }
            .onEnded { _ in moveStart = nil }
    }

    private func magnifyGesture(size: Double, container: CGSize) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                if pinchStartSize == nil { pinchStartSize = size }
                guard let start = pinchStartSize else { return }
                let newSize = FoggyLayout.clampSize(start * Double(value.magnification))
                let oldCenter = FoggyLayout.center(x: centerX, y: centerY, size: size, in: container)
                guard let normalized = FoggyLayout.normalizedCenter(for: oldCenter, size: newSize, in: container) else { return }
                storedSize = newSize
                centerX = Double(normalized.x)
                centerY = Double(normalized.y)
            }
            .onEnded { _ in pinchStartSize = nil }
    }

    private func resizeHandle(size: Double, container: CGSize) -> some View {
        ZStack {
            Circle()
                .fill(Color.accentColor)
                .overlay(Circle().stroke(Color.white.opacity(0.65), lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: 22, height: 22)
        .padding(4)
        .contentShape(Rectangle())
        .gesture(resizeGesture(size: size, container: container))
        .help("Drag to resize Foggy")
        .accessibilityLabel("Resize Foggy")
        .accessibilityHint("Drag diagonally to make the panda larger or smaller.")
    }

    private func resizeGesture(size: Double, container: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpace))
            .onChanged { value in
                if resizeStartSize == nil {
                    let center = FoggyLayout.center(x: centerX, y: centerY, size: size, in: container)
                    resizeStartSize = size
                    resizeTopLeft = CGPoint(x: center.x - size / 2, y: center.y - size / 2)
                }
                guard let startSize = resizeStartSize, let topLeft = resizeTopLeft else { return }
                let delta = (value.translation.width + value.translation.height) / 2
                let newSize = FoggyLayout.clampSize(startSize + Double(delta))
                let desiredCenter = CGPoint(x: topLeft.x + newSize / 2,
                                            y: topLeft.y + newSize / 2)
                guard let normalized = FoggyLayout.normalizedCenter(for: desiredCenter, size: newSize, in: container) else { return }
                storedSize = newSize
                centerX = Double(normalized.x)
                centerY = Double(normalized.y)
            }
            .onEnded { _ in
                resizeStartSize = nil
                resizeTopLeft = nil
            }
    }

    private func resetPlacement() {
        storedSize = FoggyLayout.defaultSize
        centerX = FoggyLayout.defaultCenterX
        centerY = FoggyLayout.defaultCenterY
    }
}
