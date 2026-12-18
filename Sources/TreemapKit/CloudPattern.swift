// The cloud pattern cloud-only content wears. The treemaps sample it per pixel; the sunburst draws the same shape
// and spacing as a path.

#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(Foundation)
import Foundation  // CG geometry off Darwin
#endif

/// Fixed to the view, not to a cell, so it runs unbroken across neighbors. Odd rows shift by half a column.
public struct CloudPattern: Sendable {
    /// In view points.
    public nonisolated static let cloudWidth = 12.0
    public nonisolated static let columnSpacing = 22.0
    public nonisolated static let rowSpacing = 13.0

    /// The shape, in cloud widths around its center: round lobes over a flat base.
    public nonisolated static let lobes: [(x: Double, y: Double, radius: Double)] = [
        (-0.28, 0.1, 0.2), (-0.02, -0.06, 0.28), (0.29, 0.09, 0.21),
    ]
    public nonisolated static let base = CGRect(x: -0.28, y: 0.05, width: 0.57, height: 0.25)

    /// Coverage steps per pixel, so a flat fill needs only `levels + 1` colors.
    nonisolated static let levels = samplesPerSide * samplesPerSide
    private nonisolated static let samplesPerSide = 4
    /// Columns repeated past the period, so eight lanes load from any column without wrapping.
    private nonisolated static let lanePadding = 8

    /// One period in device pixels: a column wide, two rows tall.
    let width: Int
    let height: Int
    private let stride: Int
    /// 0...1, a multiple of `1 / levels`.
    private let coverage: [Double]

    nonisolated init(scale: Double) {
        let width = max(1, Int((Self.columnSpacing * scale).rounded()))
        let height = max(1, Int((2 * Self.rowSpacing * scale).rounded()))
        let stride = width + Self.lanePadding
        var coverage = [Double](repeating: 0, count: stride * height)
        // Sampling steps that divide the rounded period keep the tiles seamless at fractional scales.
        let stepX = Self.columnSpacing / Double(width * Self.samplesPerSide)
        let stepY = 2 * Self.rowSpacing / Double(height * Self.samplesPerSide)
        for sampleY in 0..<height * Self.samplesPerSide {
            let y = (Double(sampleY) + 0.5) * stepY
            for sampleX in 0..<width * Self.samplesPerSide
            where Self.isInsideCloud(x: (Double(sampleX) + 0.5) * stepX, y: y) {
                coverage[sampleY / Self.samplesPerSide * stride + sampleX / Self.samplesPerSide]
                    += 1 / Double(Self.levels)
            }
        }
        for row in 0..<height {
            for column in 0..<Self.lanePadding {
                coverage[row * stride + width + column] = coverage[row * stride + column % width]
            }
        }
        self.width = width
        self.height = height
        self.stride = stride
        self.coverage = coverage
    }

    nonisolated func coverage(x: Int, y: Int) -> Double {
        coverage[y % height * stride + x % width]
    }

    nonisolated func level(x: Int, y: Int) -> Int {
        Int(coverage(x: x, y: y) * Double(Self.levels))
    }

    /// `coverage(x:y:)` for eight pixels from `x` on. A period narrower than that (below 0.4x) wraps in the padding.
    nonisolated func coverage8(x: Int, y: Int) -> SIMD8<Double> {
        let start = y % height * stride + x % width
        return coverage.withUnsafeBytes {
            $0.loadUnaligned(fromByteOffset: start * MemoryLayout<Double>.stride, as: SIMD8<Double>.self)
        }
    }

    /// Cloud centers whose clouds can reach into `rect`.
    public nonisolated static func centers(in rect: CGRect) -> [CGPoint] {
        guard !rect.isEmpty else { return [] }
        let reach = rect.insetBy(dx: -cloudWidth / 2, dy: -cloudWidth / 2)
        var centers: [CGPoint] = []
        let firstRow = Int((Double(reach.minY) / rowSpacing - 0.5).rounded(.up))
        let lastRow = Int((Double(reach.maxY) / rowSpacing - 0.5).rounded(.down))
        guard firstRow <= lastRow else { return [] }
        for row in firstRow...lastRow {
            let shift = row & 1 == 0 ? 0.5 : 0
            let firstColumn = Int((Double(reach.minX) / columnSpacing - shift).rounded(.up))
            let lastColumn = Int((Double(reach.maxX) / columnSpacing - shift).rounded(.down))
            guard firstColumn <= lastColumn else { continue }
            for column in firstColumn...lastColumn {
                centers.append(CGPoint(
                    x: (Double(column) + shift) * columnSpacing, y: (Double(row) + 0.5) * rowSpacing
                ))
            }
        }
        return centers
    }

    private nonisolated static func isInsideCloud(x: Double, y: Double) -> Bool {
        let row = (y / rowSpacing).rounded(.down)
        let shift = Int(row) & 1 == 0 ? 0.5 : 0
        let column = (x / columnSpacing - shift).rounded()
        let dx = (x - (column + shift) * columnSpacing) / cloudWidth
        let dy = (y - (row + 0.5) * rowSpacing) / cloudWidth
        if base.contains(CGPoint(x: dx, y: dy)) { return true }
        return lobes.contains { lobe in
            (dx - lobe.x) * (dx - lobe.x) + (dy - lobe.y) * (dy - lobe.y) <= lobe.radius * lobe.radius
        }
    }
}
