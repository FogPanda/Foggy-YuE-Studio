import SwiftUI

/// Rounds `value` to the nearest multiple of `step`, tidied to six decimals so
/// binary noise does not leak into the bound text fields.
func snap(_ value: Double, step: Double) -> Double {
    guard step > 0 else { return value }
    let snapped = (value / step).rounded() * step
    return (snapped * 1_000_000).rounded() / 1_000_000
}

/// A continuous slider binding that snaps to `step`.
///
/// Handing `step:` to `Slider` makes AppKit draw one tick mark per step. The token
/// sliders span 0…9000 with a step of 1, so scrolling the workstation repainted
/// thousands of tick marks through CoreUI and stalled the window. Rounding here keeps
/// the same snapped values while the slider stays free of tick marks.
func stepped(_ value: Binding<Double>, _ step: Double) -> Binding<Double> {
    guard step > 0 else { return value }
    return Binding(
        get: { value.wrappedValue },
        set: { raw in
            let tidy = snap(raw, step: step)
            if abs(tidy - value.wrappedValue) > step / 1_000 { value.wrappedValue = tidy }
        }
    )
}
