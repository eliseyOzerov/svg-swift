import CoreGraphics

/// Device-pixel centers to paint coordinates. Combine transforms once,
/// then evaluate both coordinates at raster precision with a fused multiply-add.
struct SVGRasterProjection {
	typealias Vector = SIMD2<Float>
	private let x, y, offset: Vector

	init(inverting m: CGAffineTransform) {
		if m.b == 0 && m.c == 0 {
			let sx = 1 / Float(m.a), sy = 1 / Float(m.d)
			x = Vector(sx, 0)
			y = Vector(0, sy)
			offset = Vector(-Float(m.tx) * sx, -Float(m.ty) * sy)
		} else {
			let inverse = CGAffineTransform(a: CGFloat(Float(m.a)), b: CGFloat(Float(m.b)),
				c: CGFloat(Float(m.c)), d: CGFloat(Float(m.d)),
				tx: CGFloat(Float(m.tx)), ty: CGFloat(Float(m.ty))).inverted()
			x = Vector(Float(inverse.a), Float(inverse.b))
			y = Vector(Float(inverse.c), Float(inverse.d))
			offset = Vector(Float(inverse.tx), Float(inverse.ty))
		}
	}

	private init(x: Vector, y: Vector, offset: Vector) {
		self.x = x
		self.y = y
		self.offset = offset
	}

	func followed(byX a: Vector, y b: Vector, offset origin: Vector) -> Self {
		if a.y == 0, b.x == 0, x.y == 0, y.x == 0 {
			return Self(x: a * x.x, y: b * y.y, offset: origin.addingProduct(Vector(a.x, b.y), offset))
		}
		// Form each dot product before adding the translation. A fused
		// translation here can move a diagonal gradient by a color level.
		func map(_ p: Vector) -> Vector {
			Vector(SIMD2<Double>(a) * Double(p.x) + SIMD2<Double>(b) * Double(p.y))
		}
		return Self(x: map(x), y: map(y), offset: map(offset) + origin)
	}

	func callAsFunction(_ point: CGPoint) -> Vector {
		offset.addingProduct(y, Vector(repeating: Float(point.y)))
			.addingProduct(x, Vector(repeating: Float(point.x)))
	}
}
