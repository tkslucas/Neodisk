import SwiftUI

/// Stripes for the cloud-only part of the capacity bars, too thin for the maps' cloud pattern. Light and dark bands
/// over the bar's own color, so it reads in any palette (texture, not hue).
struct DatalessHatchOverlay: View {
    private static let bandWidth: CGFloat = 3

    var body: some View {
        Canvas { context, size in
            var light = Path()
            var dark = Path()
            // "/" lines along x + y = c, one band apart.
            for band in 0...Int((size.width + size.height) / Self.bandWidth) {
                let offset = CGFloat(band) * Self.bandWidth
                var line = Path()
                line.move(to: CGPoint(x: max(0, offset - size.height), y: min(offset, size.height)))
                line.addLine(to: CGPoint(x: min(offset, size.width), y: max(0, offset - size.width)))
                if band.isMultiple(of: 2) { light.addPath(line) } else { dark.addPath(line) }
            }
            context.stroke(light, with: .color(.white.opacity(0.13)), lineWidth: Self.bandWidth)
            context.stroke(dark, with: .color(.black.opacity(0.13)), lineWidth: Self.bandWidth)
        }
    }
}
