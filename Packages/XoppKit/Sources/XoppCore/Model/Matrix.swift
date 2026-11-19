/// Affine matrix in Xournal++ order: xx yx xy yy x y (`format/model.ts`).
public struct Matrix: Hashable, Sendable {
    public var xx: Double
    public var yx: Double
    public var xy: Double
    public var yy: Double
    public var x: Double
    public var y: Double

    public init(xx: Double, yx: Double, xy: Double, yy: Double, x: Double, y: Double) {
        self.xx = xx
        self.yx = yx
        self.xy = xy
        self.yy = yy
        self.x = x
        self.y = y
    }

    public static let identity = Matrix(xx: 1, yx: 0, xy: 0, yy: 1, x: 0, y: 0)

    public static func translation(x: Double, y: Double) -> Matrix {
        Matrix(xx: 1, yx: 0, xy: 0, yy: 1, x: x, y: y)
    }
}
