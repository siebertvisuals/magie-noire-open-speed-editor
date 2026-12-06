import LightroomKit

/// Interpolation d'une courbe des tonalités (spline cubique monotone) : sert à l'affichage
/// et à placer un nouveau point exactement sur la courbe.
public enum CurveMath {
    public static func value(_ pts: [CurvePoint], at x: Double) -> Double {
        guard pts.count >= 2 else { return x }
        if x <= pts[0].x { return pts[0].y }
        if x >= pts[pts.count - 1].x { return pts[pts.count - 1].y }
        let n = pts.count
        var d = [Double](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) {
            let dx = pts[i + 1].x - pts[i].x
            d[i] = dx > 0 ? (pts[i + 1].y - pts[i].y) / dx : 0
        }
        var m = [Double](repeating: 0, count: n)
        m[0] = d[0]; m[n - 1] = d[n - 2]
        if n > 2 {
            for i in 1..<(n - 1) { m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2 }
        }
        for i in 0..<(n - 1) {
            if d[i] == 0 { m[i] = 0; m[i + 1] = 0; continue }
            let a = m[i] / d[i], b = m[i + 1] / d[i]
            let h = (a * a + b * b).squareRoot()
            if h > 3 { m[i] = 3 * a / h * d[i]; m[i + 1] = 3 * b / h * d[i] }
        }
        guard let i = (0..<(n - 1)).first(where: { x <= pts[$0 + 1].x }) else { return pts[n - 1].y }
        let h = pts[i + 1].x - pts[i].x
        let t = (x - pts[i].x) / h
        let t2 = t * t, t3 = t2 * t
        let y = (2 * t3 - 3 * t2 + 1) * pts[i].y + (t3 - 2 * t2 + t) * h * m[i]
            + (-2 * t3 + 3 * t2) * pts[i + 1].y + (t3 - t2) * h * m[i + 1]
        return Swift.max(0, Swift.min(255, y))
    }

    public static let linear = [CurvePoint(0, 0), CurvePoint(255, 255)]
}
