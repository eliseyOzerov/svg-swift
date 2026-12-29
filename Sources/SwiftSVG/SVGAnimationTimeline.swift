import Foundation

/// Evaluates parsed SVG animation elements at a fixed document time.
struct SVGAnimationTimeline {
	private struct Active {
		let effect: SVGAnimationEffect
		let window: SVGAnimationWindow
	}

	private var time: TimeInterval
	private let paintOverrides: SVGPaintOverrides
	private var effectsByTargetID: [String: [Active]] = [:]

	init(document: SVGDocument, time: TimeInterval?, plan: SVGAnimationPlan? = nil,
		 paintOverrides: SVGPaintOverrides = .init()) {
		self.time = max(0, time ?? 0)
		self.paintOverrides = paintOverrides
		guard time != nil, !document.animations.isEmpty else { return }
		let schedule = plan ?? SVGAnimationPlan(document)
		for (index, animation) in document.animations.enumerated() {
			let target = schedule.tracks[index].targetID
			guard !target.isEmpty, let window = schedule.windows[index].last(where: { $0.firstSample <= self.time }),
				  let effect = SVGAnimationEffect(animation, document: document) else { continue }
			effectsByTargetID[target, default: []].append(.init(effect: effect, window: window))
		}
	}

	func applying(to element: SVGElement) -> SVGElement {
		let sampled = sample(element)
		return paintOverrides.isEmpty ? sampled : paintOverrides.applying(to: sampled)
	}

	private func sample(_ element: SVGElement) -> SVGElement {
		guard let effects = effectsByTargetID[element.animationTargetID], !effects.isEmpty else { return element }
		return effects.reduce(element) { partial, active in
			active.effect.applying(to: partial, time: time, window: active.window)
		}
	}
}

/// A renderer-supported animation effect with a resolved target.
private enum SVGAnimationEffect {
	case animate(SVGAnimateData)
	case animateTransform(SVGAnimateTransformData)
	case set(SVGSetData)
	case motion(SVGAnimateMotionData, SVGMeasuredPath)
	case discard(SVGDiscardData)

	init?(_ animation: SVGAnimationElement, document: SVGDocument) {
		switch animation {
		case .animate(let data):
			self = .animate(data)
		case .animateTransform(let data):
			self = .animateTransform(data)
		case .set(let data):
			self = .set(data)
		case .animateMotion(let data):
			guard let path = SVGAnimationSampler.motionPath(data, document: document) else { return nil }
			self = .motion(data, path)
		case .discard(let data):
			self = .discard(data)
		}
	}

	func applying(to element: SVGElement, time: TimeInterval, window: SVGAnimationWindow) -> SVGElement {
		if case .discard = self { return element.modifyingAttributes { $0.display = .none } }
		guard let interval = SVGAnimationInterval(window: window, time: time) else { return element }
		switch self {
		case .animate(let data):
			guard let attributeName = data.attributeName else { return element }
			if attributeName == "d" {
				guard case .path(var path) = element, let morph = data.pathMorph else { return element }
				path.sampledPath = morph.sample(progress: interval.progress, control: data.valueControl)
				return .path(path)
			}
			let current = element.animationAttributeValue(named: attributeName)
			guard var sample = SVGAnimationSampler.sample(data, currentValue: current, progress: interval.progress) else { return element }
			if case .number(let value) = sample {
				// "to" interpolates from the underlying value and "by" adds
				// a displacement, so neither should add the base twice.
				let explicitStart = data.fromValue != nil || data.valueControl.values != nil
				var adjusted = value
				if explicitStart && data.addition.additive == .sum { adjusted += current?.number ?? 0 }
				if data.addition.accumulate == .sum && interval.repeats > 0 && (explicitStart || data.byValue != nil),
				   case .number(let end) = SVGAnimationSampler.sample(data, currentValue: current, progress: 1) {
					let base = explicitStart ? 0 : (current?.number ?? 0)
					adjusted += (end - base) * interval.repeats
				}
				guard adjusted.isFinite else { return element }
				sample = .number(adjusted)
			}
			return element.settingAnimationAttribute(attributeName, to: sample, additive: data.addition.additive)
		case .animateTransform(let data):
			guard let transform = SVGAnimationSampler.transformSample(data, progress: interval.progress) else {
				return element
			}
			return element.settingAnimationAttribute("transform", to: .transform(transform), additive: data.addition.additive)
		case .set(let data):
			guard let name = data.attributeName, let to = data.toValue else { return element }
			let value = SVGAnimationParser.number(to).map(SVGAnimationSample.number) ?? .string(to)
			return element.settingAnimationAttribute(name, to: value, additive: .replace)
		case .motion(let data, let path):
			guard let motion = SVGAnimationSampler.motion(data, path: path, interval: interval) else { return element }
			return element.modifyingAttributes { $0.transform = $0.transform.concatenating(motion) }
		case .discard: return element
		}
	}
}

/// Sample a clock-based interval. A new repeat starts at progress zero,
/// while a frozen integral end keeps the preceding repeat at progress one.
private struct SVGAnimationInterval {
	let progress: Double
	let repeats: Double

	init?(window selected: SVGAnimationWindow, time: TimeInterval) {
		guard time.isFinite else { return nil }
		let duration = selected.duration, span = selected.span
		let limit = min(selected.end - selected.start, span)
		let frozen = time >= selected.end || time - selected.start >= span
		if frozen && !selected.freezes { return nil }
		let elapsed = frozen ? limit : time - selected.start
		guard elapsed.isFinite, elapsed >= 0 else { return nil }
		let cycles = elapsed / duration
		guard cycles.isFinite else { return nil }
		let completed = floor(cycles)
		if frozen && completed > 0 && cycles == completed {
			repeats = completed - 1
			progress = 1
		} else {
			repeats = completed
			progress = cycles - completed
		}
	}
}


/// Interpolates raw SVG animation value attributes into renderer samples.
private enum SVGAnimationSampler {
	static func motionPath(_ data: SVGAnimateMotionData, document: SVGDocument) -> SVGMeasuredPath? {
		let path: Path
		if let href = data.mpath?.href {
			guard let target = document.pathForReference(href) else { return nil }
			path = target
		} else if let commands = data.path {
			path = SVGPathDataParser.parse(commands)
		} else {
			func point(_ text: String) -> Point? {
				guard let pair = SVGListParser.parse(text, itemParser: SVGNumberParser.parse), pair.count == 2 else { return nil }
				return Point(pair[0], pair[1])
			}
			if let list = data.valueControl.values {
				let points = list.compactMap(point)
				guard points.count == list.count else { return nil }
				path = .polyline(points)
			} else {
				let start = data.fromValue.flatMap(point) ?? Point(0, 0)
				if let end = data.toValue.flatMap(point) { path = .line(from: start, to: end) }
				else if let by = data.byValue.flatMap(point) { path = .line(from: start, to: start + by) }
				else { return nil }
			}
		}
		// Motion and text layout use the same path measurement in
		// Chromium. A finer length table shifts the animated position
		// even though it estimates the mathematical length more closely.
		return SVGMeasuredPath(path.cgPath, tolerance: 0.5)
	}

	static func motion(_ data: SVGAnimateMotionData, path: SVGMeasuredPath, interval: SVGAnimationInterval) -> Transform? {
		var fraction = interval.progress
		if let raw = data.keyPoints, data.valueControl.calcMode != .paced, data.valueControl.calcMode != nil {
			let parts = raw.split(separator: ";", omittingEmptySubsequences: false)
			let points = parts.compactMap { SVGNumberParser.parse(String($0)) }
			guard points.count == parts.count, points.count > 1, points.allSatisfy({ (0...1).contains($0) }),
				  data.valueControl.keyTimes.validValues(expectedCount: points.count) != nil,
				  case .number(let value) = numericSample(points, progress: fraction, valueControl: data.valueControl) else { return nil }
			fraction = value
		}
		let sample = path.sample(distance: fraction * path.length)
		var point = sample.point
		if data.addition.accumulate == .sum {
			point = point + path.sample(distance: path.length).point * interval.repeats
		}
		guard point.x.isFinite && point.y.isFinite else { return nil }
		let angle: Double
		switch data.rotate {
		case "auto": angle = sample.angle
		case "auto-reverse": angle = sample.angle + .pi
		default: angle = (data.rotate.flatMap(SVGNumberParser.parse) ?? 0) * .pi / 180
		}
		return Transform.identity.translatedBy(x: point.x, y: point.y).rotated(by: angle)
	}

	static func sample(_ animation: SVGAnimateData, currentValue: SVGAnimationAttributeValue?, progress: Double) -> SVGAnimationSample? {
		let values = valueList(values: animation.valueControl.values, from: animation.fromValue, to: animation.toValue, by: animation.byValue, currentValue: currentValue)
		guard !values.isEmpty else { return nil }
		if animation.attributeName?.isPaintAnimationAttribute == true, let sample = paintSample(values, progress: progress, valueControl: animation.valueControl) {
			return sample
		}
		if let numbers = numericValues(values), let sample = numericSample(numbers, progress: progress, valueControl: animation.valueControl) {
			return sample
		}
		return .string(discreteValue(values, progress: progress, valueControl: animation.valueControl))
	}

	static func transformSample(_ animation: SVGAnimateTransformData, progress: Double) -> Transform? {
		let values = valueList(values: animation.valueControl.values, from: animation.fromValue, to: animation.toValue, by: animation.byValue, currentValue: nil)
		let numberLists = values.map { SVGAnimationParser.numberList($0) }
		guard numberLists.count >= 2, numberLists.allSatisfy({ !$0.isEmpty }) else { return nil }
		let segment = SVGAnimationSegment(progress: progress, valueCount: numberLists.count, valueControl: animation.valueControl)
		let lhs = numberLists[segment.lowerIndex]
		let rhs = numberLists[segment.upperIndex]
		let count = min(lhs.count, rhs.count)
		guard count > 0 else { return nil }
		let interpolatedValues = (0..<count).map { SVGAnimationMath.lerp(lhs[$0], rhs[$0], segment.localProgress) }
		return transform(type: animation.type, values: interpolatedValues)
	}

	private static func valueList(values: [String]?, from: String?, to: String?, by: String?, currentValue: SVGAnimationAttributeValue?) -> [String] {
		if let values, !values.isEmpty { return values }
		if let from, let to { return [from, to] }
		if let from, let by, let fromNumber = SVGAnimationParser.number(from), let byNumber = SVGAnimationParser.number(by) {
			return [from, "\(fromNumber + byNumber)"]
		}
		if let to, let currentValue {
			return [currentValue.rawValue, to]
		}
		if let by, let currentValue, let currentNumber = currentValue.number, let byNumber = SVGAnimationParser.number(by) {
			return [currentValue.rawValue, "\(currentNumber + byNumber)"]
		}
		return []
	}

	private static func numericValues(_ values: [String]) -> [Double]? {
		let numbers = values.compactMap(SVGAnimationParser.number)
		return numbers.count == values.count ? numbers : nil
	}

	private static func numericSample(_ values: [Double], progress: Double, valueControl: SVGAnimationValueControlData) -> SVGAnimationSample? {
		guard values.count >= 2 else { return values.first.map(SVGAnimationSample.number) }
		if valueControl.calcMode == .paced {
			let lengths = zip(values, values.dropFirst()).map { abs($1 - $0) }
			var distance = progress * lengths.reduce(0, +)
			for (i, length) in lengths.enumerated() {
				if length > 0, distance <= length {
					return .number(SVGAnimationMath.lerp(values[i], values[i + 1], distance / length))
				}
				distance -= length
			}
			return values.last.map(SVGAnimationSample.number)
		}
		if valueControl.calcMode == .discrete {
			return .number(values[SVGAnimationSegment.discreteIndex(progress: progress, valueCount: values.count, valueControl: valueControl)])
		}
		let segment = SVGAnimationSegment(progress: progress, valueCount: values.count, valueControl: valueControl)
		return .number(SVGAnimationMath.lerp(values[segment.lowerIndex], values[segment.upperIndex], segment.localProgress))
	}

	private static func paintSample(_ values: [String], progress: Double, valueControl: SVGAnimationValueControlData) -> SVGAnimationSample? {
		guard values.count >= 2 else {
			return values.first.flatMap(SVGAnimationParser.paint).map(SVGAnimationSample.paint)
		}
		let paints = values.compactMap(SVGAnimationParser.paint)
		guard paints.count == values.count else { return nil }
		if valueControl.calcMode == .discrete {
			return .paint(paints[SVGAnimationSegment.discreteIndex(progress: progress, valueCount: paints.count, valueControl: valueControl)])
		}
		let segment = SVGAnimationSegment(progress: progress, valueCount: paints.count, valueControl: valueControl)
		if case .color(let lhs) = paints[segment.lowerIndex], case .color(let rhs) = paints[segment.upperIndex] {
			return .paint(.color(SVGAnimationMath.lerp(lhs, rhs, segment.localProgress)))
		}
		return .paint(paints[SVGAnimationSegment.discreteIndex(progress: progress, valueCount: paints.count, valueControl: valueControl)])
	}

	private static func discreteValue(_ values: [String], progress: Double, valueControl: SVGAnimationValueControlData) -> String {
		values[SVGAnimationSegment.discreteIndex(progress: progress, valueCount: values.count, valueControl: valueControl)]
	}

	private static func transform(type: String, values: [Double]) -> Transform? {
		switch type.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
		case "translate":
			guard let x = values.first else { return nil }
			return .identity.translatedBy(x: x, y: values.count > 1 ? values[1] : 0)
		case "scale":
			guard let x = values.first else { return nil }
			return .identity.scaledBy(x: x, y: values.count > 1 ? values[1] : x)
		case "rotate":
			guard let angle = values.first else { return nil }
			if values.count >= 3 {
				return .identity.rotated(by: angle * .pi / 180, center: Point(values[1], values[2]))
			}
			return .identity.rotated(by: angle * .pi / 180)
		case "skewx":
			guard let angle = values.first else { return nil }
			return .identity.skewedX(by: angle * .pi / 180)
		case "skewy":
			guard let angle = values.first else { return nil }
			return .identity.skewedY(by: angle * .pi / 180)
		default:
			return nil
		}
	}
}

/// A sampled value ready to apply to an SVG element.
private enum SVGAnimationSample {
	case number(Double)
	case string(String)
	case paint(SVGPaint)
	case transform(Transform)
}

/// An element's current attribute value expressed for animation sampling.
private struct SVGAnimationAttributeValue {
	var rawValue: String
	var number: Double?
	var paint: SVGPaint?
}

private extension SVGPathMorph {
	func sample(progress: Double, control: SVGAnimationValueControlData) -> Path {
		let segment = SVGAnimationSegment(progress: progress, valueCount: frames.count, valueControl: control)
		let start = frames[segment.lowerIndex], end = frames[segment.upperIndex]
		let t = max(0, min(1, segment.localProgress))
		var commands = [PathCommand]()
		commands.reserveCapacity(start.count + (closed ? 1 : 0))
		for i in start.indices {
			let p = start[i] * (1 - t) + end[i] * t
			commands.append(i == 0 ? .move(to: p) : .line(to: p))
		}
		if closed { commands.append(.close) }
		return Path(commands: commands)
	}
}

/// A normalized interpolation segment between two animation values.
private struct SVGAnimationSegment {
	var lowerIndex: Int
	var upperIndex: Int
	var localProgress: Double

	init(progress: Double, valueCount: Int, valueControl: SVGAnimationValueControlData) {
		let keyTimes = valueControl.keyTimes.validValues(expectedCount: valueCount)
		if let keyTimes {
			let clampedProgress = max(0, min(1, progress))
			let lower = keyTimes.indices.dropLast().last { keyTimes[$0] <= clampedProgress } ?? 0
			let upper = min(lower + 1, valueCount - 1)
			let span = keyTimes[upper] - keyTimes[lower]
			let local = span > 0 ? (clampedProgress - keyTimes[lower]) / span : 0
			lowerIndex = lower
			upperIndex = upper
			localProgress = SVGAnimationSegment.easedProgress(local, segmentIndex: lower, valueControl: valueControl)
		} else {
			let scaled = max(0, min(1, progress)) * Double(valueCount - 1)
			let lower = min(Int(floor(scaled)), valueCount - 2)
			lowerIndex = lower
			upperIndex = lower + 1
			localProgress = SVGAnimationSegment.easedProgress(scaled - Double(lower), segmentIndex: lower, valueControl: valueControl)
		}
	}

	static func discreteIndex(progress: Double, valueCount: Int, valueControl: SVGAnimationValueControlData) -> Int {
		guard valueCount > 1 else { return 0 }
		if let keyTimes = valueControl.keyTimes.validValues(expectedCount: valueCount) {
			let clampedProgress = max(0, min(1, progress))
			return min(keyTimes.indices.last { keyTimes[$0] <= clampedProgress } ?? 0, valueCount - 1)
		}
		return min(Int(max(0, min(0.999999, progress)) * Double(valueCount)), valueCount - 1)
	}

	private static func easedProgress(_ progress: Double, segmentIndex: Int, valueControl: SVGAnimationValueControlData) -> Double {
		// Avoid a residual offset at a shared vertex when two splines meet.
		guard progress > 0, progress < 1, valueControl.calcMode == .spline,
			  let splines = valueControl.keySplines.validValues, splines.indices.contains(segmentIndex) else {
			return max(0, min(1, progress))
		}
		return SVGAnimationMath.cubicBezierY(forX: max(0, min(1, progress)), spline: splines[segmentIndex])
	}
}

/// Lightweight parsing helpers used by the animation evaluator.
private enum SVGAnimationParser {
	static func number(_ value: String) -> Double? {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmed.hasSuffix("%") {
			return Double(trimmed.dropLast().trimmingCharacters(in: .whitespacesAndNewlines)).map { $0 / 100 }
		}
		return Double(trimmed)
	}

	static func numberList(_ value: String) -> [Double] {
		value
			.replacingOccurrences(of: ",", with: " ")
			.split(whereSeparator: \.isWhitespace)
			.compactMap { Double($0) }
	}

	static func paint(_ value: String) -> SVGPaint? {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmed == "none" { return SVGPaint.none }
		if trimmed == "currentColor" { return .currentColor }
		if trimmed.hasPrefix("url("), trimmed.hasSuffix(")") {
			let id = trimmed.dropFirst(4).dropLast().trimmingCharacters(in: .whitespacesAndNewlines)
			return .url(String(id))
		}
		return SVGParser.cssColor(trimmed).map(SVGPaint.color)
	}
}

/// Math helpers for scalar, color, and spline interpolation.
private enum SVGAnimationMath {
	static func lerp(_ lhs: Double, _ rhs: Double, _ progress: Double) -> Double {
		lhs + (rhs - lhs) * max(0, min(1, progress))
	}

	static func lerp(_ lhs: Color, _ rhs: Color, _ progress: Double) -> Color {
		Color(
			lerp(lhs.red, rhs.red, progress),
			lerp(lhs.green, rhs.green, progress),
			lerp(lhs.blue, rhs.blue, progress),
			lerp(lhs.alpha, rhs.alpha, progress)
		)
	}

	static func cubicBezierY(forX x: Double, spline: SVGAnimationKeySpline) -> Double {
		var low = 0.0
		var high = 1.0
		var t = x
		for _ in 0..<32 {
			t = (low + high) / 2
			let sampleX = cubicBezier(t, 0, spline.x1, spline.x2, 1)
			if abs(sampleX - x) < 1e-12 { break }
			if sampleX < x {
				low = t
			} else {
				high = t
			}
		}
		return cubicBezier(t, 0, spline.y1, spline.y2, 1)
	}

	private static func cubicBezier(_ t: Double, _ p0: Double, _ p1: Double, _ p2: Double, _ p3: Double) -> Double {
		let inverse = 1 - t
		return inverse * inverse * inverse * p0
			+ 3 * inverse * inverse * t * p1
			+ 3 * inverse * t * t * p2
			+ t * t * t * p3
	}
}

private extension SVGElement {
	var animationTargetID: String {
		switch self {
		case .path(let data): data.id
		case .rect(let data): data.id
		case .circle(let data): data.id
		case .ellipse(let data): data.id
		case .line(let data): data.id
		case .polygon(let data): data.id
		case .polyline(let data): data.id
		case .group(let data): data.id
		case .switch(let data): data.id
		case .link(let data): data.id
		case .svg(let data): data.id
		case .unknown(let data): data.id
		case .use(let data): data.id
		case .image(let data): data.id
		case .foreignObject(let data): data.id
		case .text(let data): data.id
		}
	}

	func animationAttributeValue(named name: String) -> SVGAnimationAttributeValue? {
		let name = name.animationAttributeName
		if let number = animationNumericAttribute(named: name) {
			return SVGAnimationAttributeValue(rawValue: "\(number)", number: number, paint: nil)
		}
		if let attributes = animationPaintAttributes {
			switch name {
			case "opacity":
				return SVGAnimationAttributeValue(rawValue: "\(attributes.opacity)", number: attributes.opacity, paint: nil)
			case "fill-opacity":
				return SVGAnimationAttributeValue(rawValue: "\(attributes.fillOpacity)", number: attributes.fillOpacity, paint: nil)
			case "stroke-opacity":
				return SVGAnimationAttributeValue(rawValue: "\(attributes.strokeOpacity)", number: attributes.strokeOpacity, paint: nil)
			case "stroke-width":
				return SVGAnimationAttributeValue(rawValue: "\(attributes.strokeWidth)", number: attributes.strokeWidth, paint: nil)
			case "fill":
				return SVGAnimationAttributeValue(rawValue: attributes.fill.animationRawValue, number: nil, paint: attributes.fill)
			case "stroke":
				return SVGAnimationAttributeValue(rawValue: attributes.stroke.animationRawValue, number: nil, paint: attributes.stroke)
			default:
				return nil
			}
		}
		return nil
	}

	func settingAnimationAttribute(_ name: String, to sample: SVGAnimationSample, additive: SVGAnimationAdditive) -> SVGElement {
		let name = name.animationAttributeName
		if let numericElement = settingAnimationNumericAttribute(name, to: sample) {
			return numericElement
		}
		return settingAnimationPresentationAttribute(name, to: sample, additive: additive)
	}

	private var animationPaintAttributes: SVGPaintAttributes? {
		switch self {
		case .path(let data): data.attributes
		case .rect(let data): data.attributes
		case .circle(let data): data.attributes
		case .ellipse(let data): data.attributes
		case .line(let data): data.attributes
		case .polygon(let data): data.attributes
		case .polyline(let data): data.attributes
		case .group(let data): data.attributes
		case .switch(let data): data.attributes
		case .link(let data): data.attributes
		case .svg(let data): data.attributes
		case .unknown(let data): data.attributes
		case .use(let data): data.attributes
		case .image(let data): data.attributes
		case .foreignObject(let data): data.attributes
		case .text(let data): data.attributes
		}
	}

	private func animationNumericAttribute(named name: String) -> Double? {
		switch self {
		case .rect(let data):
			switch name {
			case "x": data.x
			case "y": data.y
			case "width": data.width
			case "height": data.height
			case "rx": data.rx
			case "ry": data.ry
			default: nil
			}
		case .circle(let data):
			switch name {
			case "cx": data.cx
			case "cy": data.cy
			case "r": data.r
			default: nil
			}
		case .ellipse(let data):
			switch name {
			case "cx": data.cx
			case "cy": data.cy
			case "rx": data.rx
			case "ry": data.ry
			default: nil
			}
		case .line(let data):
			switch name {
			case "x1": data.x1
			case "y1": data.y1
			case "x2": data.x2
			case "y2": data.y2
			default: nil
			}
		case .svg(let data):
			switch name {
			case "x": data.x
			case "y": data.y
			case "width": data.width
			case "height": data.height
			default: nil
			}
		case .use(let data):
			switch name {
			case "x": data.x
			case "y": data.y
			case "width": data.width
			case "height": data.height
			default: nil
			}
		case .image(let data):
			switch name {
			case "x": data.x
			case "y": data.y
			case "width": data.width
			case "height": data.height
			default: nil
			}
		case .foreignObject(let data):
			switch name {
			case "x": data.x
			case "y": data.y
			case "width": data.width
			case "height": data.height
			default: nil
			}
		case .text(let data):
			switch name {
			case "x": data.x
			case "y": data.y
			case "font-size": data.fontSize
			default: nil
			}
		case .path, .polygon, .polyline, .group, .switch, .link, .unknown:
			nil
		}
	}

	private func settingAnimationNumericAttribute(_ name: String, to sample: SVGAnimationSample) -> SVGElement? {
		guard case .number(let value) = sample, value.isFinite, animationNumericAttribute(named: name) != nil else { return nil }
		switch self {
		case .rect(let data):
			return .rect(SVGRectData(id: data.id, x: name == "x" ? value : data.x, y: name == "y" ? value : data.y, width: name == "width" ? value : data.width, height: name == "height" ? value : data.height, rx: name == "rx" ? value : data.rx, ry: name == "ry" ? value : data.ry, attributes: data.attributes, rxIsAuto: data.rxIsAuto, ryIsAuto: data.ryIsAuto, language: data.language, unknownAttributes: data.unknownAttributes))
		case .circle(let data):
			return .circle(SVGCircleData(id: data.id, cx: name == "cx" ? value : data.cx, cy: name == "cy" ? value : data.cy, r: name == "r" ? value : data.r, attributes: data.attributes, language: data.language, unknownAttributes: data.unknownAttributes))
		case .ellipse(let data):
			return .ellipse(SVGEllipseData(id: data.id, cx: name == "cx" ? value : data.cx, cy: name == "cy" ? value : data.cy, rx: name == "rx" ? value : data.rx, ry: name == "ry" ? value : data.ry, attributes: data.attributes, rxIsAuto: data.rxIsAuto, ryIsAuto: data.ryIsAuto, language: data.language, unknownAttributes: data.unknownAttributes))
		case .line(let data):
			return .line(SVGLineData(id: data.id, x1: name == "x1" ? value : data.x1, y1: name == "y1" ? value : data.y1, x2: name == "x2" ? value : data.x2, y2: name == "y2" ? value : data.y2, attributes: data.attributes, language: data.language, unknownAttributes: data.unknownAttributes))
		case .svg(let data):
			return .svg(SVGViewportData(id: data.id, x: name == "x" ? value : data.x, y: name == "y" ? value : data.y, width: name == "width" ? value : data.width, height: name == "height" ? value : data.height, viewBox: data.viewBox, preserveAspectRatio: data.preserveAspectRatio, attributes: data.attributes, children: data.children, language: data.language, unknownAttributes: data.unknownAttributes))
		case .use(let data):
			return .use(SVGUseData(id: data.id, href: data.href, x: name == "x" ? value : data.x, y: name == "y" ? value : data.y, width: name == "width" ? value : data.width, height: name == "height" ? value : data.height, attributes: data.attributes, language: data.language, unknownAttributes: data.unknownAttributes))
		case .image(let data):
			return .image(SVGImageData(id: data.id, x: name == "x" ? value : data.x, y: name == "y" ? value : data.y, width: name == "width" ? value : data.width, height: name == "height" ? value : data.height, href: data.href, attributes: data.attributes, language: data.language, unknownAttributes: data.unknownAttributes, preserveAspectRatio: data.preserveAspectRatio))
		case .foreignObject(let data):
			return .foreignObject(data.replacing(x: name == "x" ? value : nil, y: name == "y" ? value : nil,
				width: name == "width" ? value : nil, height: name == "height" ? value : nil))
		case .text(let data):
			return .text(SVGTextData(id: data.id, x: name == "x" ? value : data.x, y: name == "y" ? value : data.y, xValues: data.xValues, yValues: data.yValues, dxValues: data.dxValues, dyValues: data.dyValues, rotateValues: data.rotateValues, fontSize: name == "font-size" ? value : data.fontSize, fontFamily: data.fontFamily, fontWeight: data.fontWeight, textAnchor: data.textAnchor, dominantBaseline: data.dominantBaseline, whiteSpace: data.whiteSpace, attributes: data.attributes, spans: data.spans, language: data.language, unknownAttributes: data.unknownAttributes))
		case .path, .polygon, .polyline, .group, .switch, .link, .unknown:
			return nil
		}
	}

	private func settingAnimationPresentationAttribute(_ name: String, to sample: SVGAnimationSample, additive: SVGAnimationAdditive) -> SVGElement {
		guard var attributes = animationPaintAttributes else { return self }
		attributes.setAnimationPresentationAttribute(name, to: sample, additive: additive)
		return settingAnimationPaintAttributes(attributes)
	}

	private func settingAnimationPaintAttributes(_ attributes: SVGPaintAttributes) -> SVGElement {
		switch self {
		case .path(var data):
			data.attributes = attributes
			return .path(data)
		case .rect(let data):
			return .rect(SVGRectData(id: data.id, x: data.x, y: data.y, width: data.width, height: data.height, rx: data.rx, ry: data.ry, attributes: attributes, rxIsAuto: data.rxIsAuto, ryIsAuto: data.ryIsAuto, language: data.language, unknownAttributes: data.unknownAttributes))
		case .circle(let data):
			return .circle(SVGCircleData(id: data.id, cx: data.cx, cy: data.cy, r: data.r, attributes: attributes, language: data.language, unknownAttributes: data.unknownAttributes))
		case .ellipse(let data):
			return .ellipse(SVGEllipseData(id: data.id, cx: data.cx, cy: data.cy, rx: data.rx, ry: data.ry, attributes: attributes, rxIsAuto: data.rxIsAuto, ryIsAuto: data.ryIsAuto, language: data.language, unknownAttributes: data.unknownAttributes))
		case .line(let data):
			return .line(SVGLineData(id: data.id, x1: data.x1, y1: data.y1, x2: data.x2, y2: data.y2, attributes: attributes, language: data.language, unknownAttributes: data.unknownAttributes))
		case .polygon(let data):
			return .polygon(SVGPolygonData(id: data.id, points: data.points, attributes: attributes, language: data.language, unknownAttributes: data.unknownAttributes))
		case .polyline(let data):
			return .polyline(SVGPolylineData(id: data.id, points: data.points, attributes: attributes, language: data.language, unknownAttributes: data.unknownAttributes))
		case .group(let data):
			return .group(SVGGroupData(id: data.id, attributes: attributes, children: data.children, language: data.language, unknownAttributes: data.unknownAttributes))
		case .switch(let data):
			return .switch(SVGSwitchData(id: data.id, attributes: attributes, children: data.children, language: data.language, unknownAttributes: data.unknownAttributes))
		case .link(let data):
			return .link(SVGLinkData(id: data.id, href: data.href, target: data.target, download: data.download, ping: data.ping, rel: data.rel, hreflang: data.hreflang, type: data.type, referrerPolicy: data.referrerPolicy, xlinkTitle: data.xlinkTitle, attributes: attributes, children: data.children, language: data.language, unknownAttributes: data.unknownAttributes))
		case .svg(let data):
			return .svg(SVGViewportData(id: data.id, x: data.x, y: data.y, width: data.width, height: data.height, viewBox: data.viewBox, preserveAspectRatio: data.preserveAspectRatio, attributes: attributes, children: data.children, language: data.language, unknownAttributes: data.unknownAttributes))
		case .unknown(let data):
			return .unknown(SVGUnknownElementData(id: data.id, name: data.name, namespaceURI: data.namespaceURI, attributes: attributes, children: data.children, language: data.language, unknownAttributes: data.unknownAttributes))
		case .use(let data):
			return .use(SVGUseData(id: data.id, href: data.href, x: data.x, y: data.y, width: data.width, height: data.height, attributes: attributes, language: data.language, unknownAttributes: data.unknownAttributes))
		case .image(let data):
			return .image(SVGImageData(id: data.id, x: data.x, y: data.y, width: data.width, height: data.height, href: data.href, attributes: attributes, language: data.language, unknownAttributes: data.unknownAttributes, preserveAspectRatio: data.preserveAspectRatio))
		case .foreignObject(let data):
			return .foreignObject(data.replacing(attributes: attributes))
		case .text(let data):
			return .text(SVGTextData(id: data.id, x: data.x, y: data.y, xValues: data.xValues, yValues: data.yValues, dxValues: data.dxValues, dyValues: data.dyValues, rotateValues: data.rotateValues, fontSize: data.fontSize, fontFamily: data.fontFamily, fontWeight: data.fontWeight, textAnchor: data.textAnchor, dominantBaseline: data.dominantBaseline, whiteSpace: data.whiteSpace, attributes: attributes, spans: data.spans, language: data.language, unknownAttributes: data.unknownAttributes))
		}
	}
}

private extension SVGPaintAttributes {
	mutating func setAnimationPresentationAttribute(_ name: String, to sample: SVGAnimationSample, additive: SVGAnimationAdditive) {
		switch name {
		case "opacity":
			if case .number(let value) = sample { opacity = max(0, min(1, value)) }
		case "fill-opacity":
			if case .number(let value) = sample { fillOpacity = max(0, min(1, value)) }
		case "stroke-opacity":
			if case .number(let value) = sample { strokeOpacity = max(0, min(1, value)) }
		case "stroke-width":
			if case .number(let value) = sample { strokeWidth = max(0, value) }
		case "fill":
			if let paint = sample.paintValue { fill = paint }
		case "stroke":
			if let paint = sample.paintValue { stroke = paint }
		case "display":
			if case .string(let value) = sample { display = value.trimmingCharacters(in: .whitespacesAndNewlines) == "none" ? .none : .inline }
		case "visibility":
			if case .string(let value) = sample { visibility = SVGVisibility.animationValue(value) ?? visibility }
		case "transform":
			if case .transform(let value) = sample {
				transform = additive == .sum ? transform.concatenating(value) : value
			}
		default:
			break
		}
	}
}

private extension SVGAnimationSample {
	var paintValue: SVGPaint? {
		switch self {
		case .paint(let paint):
			return paint
		case .string(let value):
			return SVGAnimationParser.paint(value)
		case .number, .transform:
			return nil
		}
	}
}

extension SVGAnimationTarget {
	var animationTargetID: String? {
		switch self {
		case .parent(let id):
			return id
		case .href(let href):
			return href.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
		}
	}
}

extension SVGAnimationTimeValue {
	var clockSeconds: TimeInterval? {
		if case .clock(_, let seconds) = self {
			return seconds
		}
		return nil
	}
}

private extension SVGAnimationKeyTimes? {
	func validValues(expectedCount: Int) -> [Double]? {
		guard case .values(let values) = self, values.count == expectedCount, values.first == 0, values.last == 1 else { return nil }
		return values
	}
}

private extension SVGAnimationKeySplines? {
	var validValues: [SVGAnimationKeySpline]? {
		if case .values(let splines) = self {
			return splines
		}
		return nil
	}
}

private extension SVGPaint {
	var animationRawValue: String {
		switch self {
		case .none:
			return "none"
		case .color(let color):
			return "\(color.red) \(color.green) \(color.blue) \(color.alpha)"
		case .currentColor:
			return "currentColor"
		case .url(let id):
			return "url(\(id))"
		case .urlWithFallback(let id, _):
			return "url(\(id))"
		case .contextFill:
			return "context-fill"
		case .contextStroke:
			return "context-stroke"
		}
	}
}

private extension SVGVisibility {
	static func animationValue(_ value: String) -> SVGVisibility? {
		switch value.trimmingCharacters(in: .whitespacesAndNewlines) {
		case "visible":
			return .visible
		case "hidden":
			return .hidden
		case "collapse":
			return .collapse
		default:
			return nil
		}
	}
}

private extension String {
	var animationAttributeName: String {
		trimmingCharacters(in: .whitespacesAndNewlines)
			.replacingOccurrences(of: "_", with: "-")
			.lowercased()
	}

	var isPaintAnimationAttribute: Bool {
		let name = animationAttributeName
		return name == "fill" || name == "stroke"
	}
}
