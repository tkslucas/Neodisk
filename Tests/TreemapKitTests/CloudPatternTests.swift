// Cloud-only cells rasterize under the cloud pattern; the SIMD body and scalar tail must agree (no seam).

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing
@testable import TreemapKit

@Suite struct CloudPatternTests {
    private static func render(x: CGFloat = 0, width: Int, height: Int = 52, dataless: Bool) -> [[UInt8]] {
        let bounds = CGRect(x: 0, y: 0, width: x + CGFloat(width), height: CGFloat(height))
        let cell = TreemapCell(
            nodeID: "n", rect: CGRect(x: x, y: 0, width: CGFloat(width), height: CGFloat(height)),
            rgb: SIMD3(0.5, 0.5, 0.5), surface: CushionSurface(), isDirectory: false, isDataless: dataless
        )
        let out = CushionTreemapRenderer.rasterizeRGBA(cells: [cell], bounds: bounds, scale: 1)!
        return (0..<out.height).map { y in (0..<out.width).map { out.pixels[(y * out.width + $0) * 4] } }
    }

    @Test func plainCellRendersFlat() {
        #expect(Set(Self.render(width: 53, dataless: false).joined()).count == 1)
    }

    @Test func cloudsLightenADimmedFill() {
        let plain = Self.render(width: 53, dataless: false)[0][0]
        let clouds = Self.render(width: 53, dataless: true)
        #expect(clouds[6][11] > plain + 10)
        #expect(clouds[6][0] < plain)
        // Odd rows shift by half a column.
        #expect(clouds[19][22] == clouds[6][11])
        #expect(clouds[19][11] == clouds[6][0])
    }

    /// Cells starting at each offset put every column in both the eight-wide body and the tail.
    @Test func patternIsFixedToTheViewWithNoSeam() {
        let whole = Self.render(width: 64, dataless: true)
        for start in 1..<24 {
            let part = Self.render(x: CGFloat(start), width: 64 - start, dataless: true)
            for y in 0..<52 { #expect(part[y][start...] == whole[y][start...], "start \(start), row \(y)") }
        }
    }

    @Test(arguments: [0.1, 0.25, 1, 1.5, 2, 3.3]) func lanesMatchSinglePixels(scale: Double) {
        let pattern = CloudPattern(scale: scale)
        for y in 0..<pattern.height * 2 {
            for x in 0..<pattern.width * 2 {
                let lanes = pattern.coverage8(x: x, y: y)
                for lane in 0..<8 { #expect(lanes[lane] == pattern.coverage(x: x + lane, y: y)) }
            }
        }
    }

    /// The sunburst's path and the treemaps' raster put clouds in the same places.
    @Test func centersSitOnFullCoverage() {
        let pattern = CloudPattern(scale: 2)
        let rect = CGRect(x: 30, y: 40, width: 90, height: 70)
        let centers = CloudPattern.centers(in: rect)
        #expect(centers.count > 15)
        for center in centers { #expect(pattern.coverage(x: Int(center.x * 2), y: Int(center.y * 2)) == 1) }
        #expect(CloudPattern.centers(in: .zero).isEmpty)
    }
}
