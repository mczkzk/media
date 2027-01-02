import simd

/// Spreads photos over a screen as if by chance, but without a hole in the middle and with few lying over others.
/// Lengths are in halves of the screen's height, from its middle.
public enum Scatter {
    /// The writing stands below.
    public static let bottom: Float = -0.84, top: Float = 0.96

    /// Makes the photos together as large as the screen has room for. `weights` say how large each is beside the others, by area.
    public static func sizes(ratios: [Float], weights: [Float], aspect: Float) -> [SIMD2<Float>] {
        let room = aspect * 2 * (top - bottom) * 0.6, sum = max(0.01, weights.reduce(0, +))
        return zip(ratios, weights).map { ratio, weight in
            // One of a few would otherwise fill the screen and be the center again.
            let area = min(room * weight / sum, 1.3), height = min((area / ratio).squareRoot(), 1.15, aspect * 1.1 / ratio)
            return [height * ratio, height]
        }
    }

    public static func overlap(_ a: SIMD2<Float>, _ sizeA: SIMD2<Float>, _ b: SIMD2<Float>, _ sizeB: SIMD2<Float>) -> Float {
        let both = (sizeA + sizeB) / 2 - abs(a - b)
        return max(0, both.x) * max(0, both.y)
    }

    /// How far the emptiest point is from the nearest photo.
    public static func hole(_ middles: [SIMD2<Float>], _ sizes: [SIMD2<Float>], aspect: Float) -> Float {
        var largest: Float = 0
        for column in 0..<24 {
            for row in 0..<10 {
                let point = SIMD2((Float(column) + 0.5) / 12 * aspect - aspect, bottom + (Float(row) + 0.5) / 10 * (top - bottom))
                var nearest = Float.infinity
                for (middle, size) in zip(middles, sizes) { nearest = min(nearest, simd_length(max(abs(point - middle) - size / 2, 0))) }
                largest = max(largest, nearest)
            }
        }
        return largest
    }

    /// The middle of each photo. Of many scattered ways, pushed apart until little overlaps, the most even one.
    public static func middles(of sizes: [SIMD2<Float>], aspect: Float, using random: inout some RandomNumberGenerator) -> [SIMD2<Float>] {
        func inside(_ place: SIMD2<Float>, _ size: SIMD2<Float>) -> SIMD2<Float> {
            let side = max(0, aspect - size.x / 2 - 0.04), low = bottom + size.y / 2, high = max(low, top - size.y / 2)
            return [min(side, max(-side, place.x)), min(high, max(low, place.y))]
        }
        var best: (places: [SIMD2<Float>], cost: Float) = ([], .infinity)
        for _ in 0..<60 {
            var places = sizes.map { inside([.random(in: -aspect...aspect, using: &random), .random(in: bottom...top, using: &random)], $0) }
            for _ in 0..<80 {
                for a in places.indices {
                    for b in places.indices where b > a {
                        let away = places[a] - places[b], both = (sizes[a] + sizes[b]) / 2 + 0.07 - abs(away)
                        guard both.x > 0, both.y > 0 else { continue }
                        // Along the shorter way out.
                        let push: SIMD2<Float> = both.x < both.y ? [away.x < 0 ? -both.x : both.x, 0] : [0, away.y < 0 ? -both.y : both.y]
                        places[a] = inside(places[a] + push * 0.3, sizes[a])
                        places[b] = inside(places[b] - push * 0.3, sizes[b])
                    }
                }
            }
            var cost = hole(places, sizes, aspect: aspect)
            for a in places.indices { for b in places.indices where b > a { cost += 6 * overlap(places[a], sizes[a], places[b], sizes[b]) } }
            if cost < best.cost { best = (places, cost) }
        }
        return best.places
    }
}
