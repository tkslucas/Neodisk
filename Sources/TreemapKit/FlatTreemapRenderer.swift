// Flat nested-box style. Cells overlap (ancestors under descendants), so draw order matters and the
// pass is serial; corners anti-alias against what was drawn underneath.

#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(Foundation)
import Foundation
#endif

public enum FlatTreemapRenderer {
    /// The fill mixed toward black, so the grid reads in every color mode without a new color channel.
    private nonisolated static let borderShade: Float = 0.70
    /// Feathers the border's outer and inner rings like an anti-aliased stroke; a hard solid band reads
    /// darker and sharper than intended.
    private nonisolated static let borderEdgeFeather: Double = 0.6
    /// Border thickness in view points (scaled to device pixels).
    private nonisolated static let borderWidth: CGFloat = 1
    /// Gap and corner radius scale down with the tile, capped here: a constant radius turns small tiles
    /// into pills, and a constant gap eats them.
    private nonisolated static let maxDisplayInset: CGFloat = 0.75
    private nonisolated static let displayInsetFraction: CGFloat = 0.12
    private nonisolated static let maxCornerRadius: CGFloat = 5
    private nonisolated static let cornerRadiusFraction: CGFloat = 0.1
    /// The cushion's cloud pattern over a slightly dimmed fill. Flat fills have no shading to lift, so the clouds
    /// mix toward white.
    private nonisolated static let cloudBackdrop: Float = 0.92
    private nonisolated static let cloudOpacity: Float = 0.3

    public nonisolated static func rasterizeRGBA(
        cells: [TreemapCell],
        bounds: CGRect,
        scale: CGFloat,
        background: SIMD3<Float>? = TreemapRasterTarget.backgroundRGB
    ) -> (pixels: [UInt8], width: Int, height: Int)? {
        TreemapRasterTarget.rasterizeRGBA(
            bounds: bounds, scale: scale,
            background: TreemapRasterTarget.pattern(for: background)
        ) { base, width, height, bytesPerRow in
            renderCells(
                cells,
                origin: bounds.origin,
                scale: scale,
                into: base,
                width: width,
                height: height,
                bytesPerRow: bytesPerRow
            )
        }
    }

    #if canImport(CoreGraphics)
    /// Renders `cells` at `scale` into a CGImage (see TreemapRasterTarget for
    /// the buffer contract).
    public nonisolated static func render(
        cells: [TreemapCell],
        bounds: CGRect,
        scale: CGFloat,
        background: SIMD3<Float>? = TreemapRasterTarget.backgroundRGB
    ) -> CGImage? {
        TreemapRasterTarget.render(
            bounds: bounds, scale: scale,
            background: TreemapRasterTarget.pattern(for: background)
        ) { base, width, height, bytesPerRow in
            renderCells(
                cells,
                origin: bounds.origin,
                scale: scale,
                into: base,
                width: width,
                height: height,
                bytesPerRow: bytesPerRow
            )
        }
    }
    #endif

    /// Each row band walks cells in scene order (parents before descendants), so overdraw resolves the
    /// same as one serial pass while bands run concurrently.
    private nonisolated static func renderCells(
        _ cells: [TreemapCell],
        origin: CGPoint,
        scale: CGFloat,
        into base: UnsafeMutablePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) {
        nonisolated(unsafe) let base = base
        let clouds = cells.contains(where: \.isDataless) ? CloudPattern(scale: Double(scale)) : nil
        TreemapRasterTarget.forEachRowBand(height: height) { rows in
            for cell in cells {
                rasterize(
                    cell: cell,
                    origin: origin,
                    scale: scale,
                    clouds: cell.isDataless ? clouds : nil,
                    rows: rows,
                    into: base,
                    width: width,
                    height: height,
                    bytesPerRow: bytesPerRow
                )
            }
        }
    }

    private nonisolated static func pack(_ rgb: SIMD3<Float>) -> UInt32 {
        let r = UInt32(min(255, max(0, rgb.x * 255)))
        let g = UInt32(min(255, max(0, rgb.y * 255)))
        let b = UInt32(min(255, max(0, rgb.z * 255)))
        return r | (g << 8) | (b << 16) | (255 << 24)
    }

    /// Fills a horizontal pixel run with one RGBA word.
    private nonisolated static func fillRun(
        _ base: UnsafeMutablePointer<UInt8>,
        byteOffset: Int,
        pixelCount: Int,
        word: UInt32
    ) {
        guard pixelCount > 0 else { return }
        #if canImport(Darwin)
        var pattern = word
        memset_pattern4(base + byteOffset, &pattern, pixelCount * 4)
        #else
        let raw = UnsafeMutableRawPointer(base + byteOffset)
        for index in 0..<pixelCount {
            raw.storeBytes(of: word, toByteOffset: index * 4, as: UInt32.self)
        }
        #endif
    }

    /// Mixes corner pixels on the band's inner edge, where a hard cut leaves a visible staircase.
    private nonisolated static func mixWords(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        let fraction = Float(t)
        func channel(_ shift: UInt32) -> UInt32 {
            let from = Float((a >> shift) & 0xFF)
            let to = Float((b >> shift) & 0xFF)
            return UInt32((from + (to - from) * fraction).rounded()) << shift
        }
        return channel(0) | channel(8) | channel(16) | (255 << 24)
    }

    /// The buffer is premultiplied, so the lerp covers alpha too and corners over transparency don't fringe dark.
    private nonisolated static func blendPixel(
        _ base: UnsafeMutablePointer<UInt8>,
        byteOffset: Int,
        word: UInt32,
        coverage: Double
    ) {
        let c = Float(coverage)
        let keep = 1 - c
        base[byteOffset] = UInt8(Float(base[byteOffset]) * keep + Float(word & 0xFF) * c)
        base[byteOffset + 1] = UInt8(Float(base[byteOffset + 1]) * keep + Float((word >> 8) & 0xFF) * c)
        base[byteOffset + 2] = UInt8(Float(base[byteOffset + 2]) * keep + Float((word >> 16) & 0xFF) * c)
        base[byteOffset + 3] = UInt8(Float(base[byteOffset + 3]) * keep + 255 * c)
    }

    private nonisolated static func rasterize(
        cell: TreemapCell,
        origin: CGPoint,
        scale: CGFloat,
        clouds: CloudPattern?,
        rows: Range<Int>,
        into base: UnsafeMutablePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) {
        // Display rect: inset per side for the sibling gap, scaled with the
        // tile. Pixel rounding as in the cushion rasterizer.
        let inset = min(
            maxDisplayInset,
            min(cell.rect.width, cell.rect.height) * displayInsetFraction
        )
        let rect = cell.rect.insetBy(dx: inset, dy: inset)
        let scaleD = Double(scale)
        let originX = Double(origin.x)
        let originY = Double(origin.y)
        let x0 = max(0, Int(((Double(rect.minX) - originX) * scaleD).rounded()))
        let x1 = min(width, Int(((Double(rect.maxX) - originX) * scaleD).rounded()))
        let y0 = max(0, Int(((Double(rect.minY) - originY) * scaleD).rounded()))
        let y1 = min(height, Int(((Double(rect.maxY) - originY) * scaleD).rounded()))
        // Geometry (corners, border rings) uses the whole cell; only the rows drawn are clipped to the band.
        let firstRow = max(y0, rows.lowerBound)
        let endRow = min(y1, rows.upperBound)
        guard x1 > x0, y1 > y0, endRow > firstRow else { return }

        let fillWord = pack(cell.rgb)
        let borderWord = pack(cell.rgb * borderShade)
        // The fill at each step of cloud coverage.
        let cloudWords: [UInt32] = clouds == nil ? [] : (0...CloudPattern.levels).map { level in
            let opacity = cloudOpacity * Float(level) / Float(CloudPattern.levels)
            let backdrop = cell.rgb * cloudBackdrop
            return pack(backdrop + (SIMD3(repeating: 1) - backdrop) * opacity)
        }

        // Border thickness in device pixels, clipped so tiny cells stay
        // visible as pure border rather than vanishing.
        var border = max(1, Int((borderWidth * scale).rounded()))
        border = min(border, min((x1 - x0) / 2, (y1 - y0) / 2))
        let shortSide = min(x1 - x0, y1 - y0)
        let radiusCap = Int((Double(shortSide) * Double(cornerRadiusFraction)).rounded(.down))
        let radius = min(Int((maxCornerRadius * scale).rounded()), radiusCap)
        let radiusD = Double(radius)
        let bandInner = Double(radius - border)

        // The interior word at a pixel: plain fill, or the cloud pattern's shade there.
        func interiorWord(_ px: Int, _ py: Int) -> UInt32 {
            guard let clouds else { return fillWord }
            return cloudWords[clouds.level(x: px, y: py)]
        }

        // Ring 0 blends over what's beneath, the innermost ring mixes toward the fill, the rest stay solid.
        let innerBorderWord = mixWords(borderWord, fillWord, 0.5)
        func borderRun(row py: Int, from start: Int, to end: Int, ring: Int) {
            guard end > start else { return }
            let rowStart = py * bytesPerRow
            if ring == 0 {
                for px in start..<end {
                    blendPixel(
                        base, byteOffset: rowStart + px * 4,
                        word: borderWord, coverage: borderEdgeFeather
                    )
                }
            } else if ring == border - 1 {
                if clouds != nil {
                    for px in start..<end {
                        fillRun(
                            base, byteOffset: rowStart + px * 4, pixelCount: 1,
                            word: mixWords(borderWord, interiorWord(px, py), 0.5)
                        )
                    }
                } else {
                    fillRun(
                        base, byteOffset: rowStart + start * 4,
                        pixelCount: end - start, word: innerBorderWord
                    )
                }
            } else {
                fillRun(
                    base, byteOffset: rowStart + start * 4,
                    pixelCount: end - start, word: borderWord
                )
            }
        }

        // Columns closer to a vertical edge than the row is to its horizontal edge take their own outer ring.
        func borderRow(row py: Int, from start: Int, to end: Int, rowRing: Int) {
            guard end > start else { return }
            let midStart = min(max(start, x0 + rowRing), end)
            let midEnd = max(min(end, x1 - rowRing), midStart)
            for px in start..<midStart {
                borderRun(row: py, from: px, to: px + 1, ring: px - x0)
            }
            borderRun(row: py, from: midStart, to: midEnd, ring: rowRing)
            for px in midEnd..<end {
                borderRun(row: py, from: px, to: px + 1, ring: x1 - 1 - px)
            }
        }

        // Interior span fill for one row, in runs of equal cloud coverage.
        func fillInterior(row py: Int, from start: Int, to end: Int) {
            guard end > start else { return }
            let rowStart = py * bytesPerRow
            guard let clouds else {
                fillRun(base, byteOffset: rowStart + start * 4, pixelCount: end - start, word: fillWord)
                return
            }
            var px = start
            while px < end {
                let level = clouds.level(x: px, y: py)
                var runEnd = px + 1
                while runEnd < end, clouds.level(x: runEnd, y: py) == level { runEnd += 1 }
                fillRun(
                    base, byteOffset: rowStart + px * 4, pixelCount: runEnd - px, word: cloudWords[level]
                )
                px = runEnd
            }
        }

        for py in firstRow..<endRow {
            let rowStart = py * bytesPerRow
            let edgeDistY = min(py - y0, y1 - 1 - py)

            if edgeDistY >= radius {
                // No corner on this row: straight border rows/columns.
                if edgeDistY < border {
                    borderRow(row: py, from: x0, to: x1, rowRing: edgeDistY)
                    continue
                }
                for ring in 0..<border {
                    borderRun(row: py, from: x0 + ring, to: x0 + ring + 1, ring: ring)
                    borderRun(row: py, from: x1 - 1 - ring, to: x1 - ring, ring: ring)
                }
                fillInterior(row: py, from: x0 + border, to: x1 - border)
                continue
            }

            let pyCenter = Double(py) + 0.5
            let cornerY = edgeDistY == py - y0 ? Double(y0 + radius) : Double(y1 - radius)
            let dy = pyCenter - cornerY

            func writeCornerPixel(_ px: Int, dx: Double) {
                let distance = (dx * dx + dy * dy).squareRoot()
                let coverage = min(max(radiusD + 0.5 - distance, 0), 1)
                guard coverage > 0 else { return }
                // The mix window spans the band's whole innermost ring like the straight edges do; a narrower one
                // leaves a dark arc sliver only at the corners.
                let word: UInt32
                let interiorFraction = bandInner <= 0
                    ? 0
                    : min(max(bandInner + 1 - distance, 0), 1)
                if interiorFraction <= 0 {
                    word = borderWord
                } else if interiorFraction >= 1 {
                    word = interiorWord(px, py)
                } else {
                    word = mixWords(borderWord, interiorWord(px, py), interiorFraction)
                }
                var effectiveCoverage = coverage
                if interiorFraction < 1, distance > radiusD - 1 {
                    effectiveCoverage *= borderEdgeFeather
                }
                if effectiveCoverage >= 1 {
                    fillRun(base, byteOffset: rowStart + px * 4, pixelCount: 1, word: word)
                } else {
                    blendPixel(base, byteOffset: rowStart + px * 4, word: word, coverage: effectiveCoverage)
                }
            }

            // The radius never exceeds a tenth of the short side, so the two
            // zones cannot overlap; the min is a pure safety clamp.
            let zoneWidth = min(radius, (x1 - x0) / 2)
            for px in x0..<(x0 + zoneWidth) {
                writeCornerPixel(px, dx: Double(x0 + radius) - (Double(px) + 0.5))
            }
            for px in (x1 - zoneWidth)..<x1 {
                writeCornerPixel(px, dx: (Double(px) + 0.5) - Double(x1 - radius))
            }

            // Deeper rows are interior here: the side borders curved away into the corner zones.
            let mid0 = x0 + zoneWidth
            let mid1 = x1 - zoneWidth
            guard mid1 > mid0 else { continue }
            if edgeDistY < border {
                borderRow(row: py, from: mid0, to: mid1, rowRing: edgeDistY)
            } else {
                fillInterior(row: py, from: mid0, to: mid1)
            }
        }
    }
}
