import Foundation
@testable import SwiftSVG
import Testing

struct SVGAnimationRuntimeTests {
	private func sample(_ effect: String, at time: Double = 0.5, definitions: String = "") throws -> SVGRectData {
		let source = """
			<svg viewBox="0 0 100 100">\(definitions)
			<rect x="10" y="30" width="20" height="20">\(effect)</rect></svg>
			"""
		let doc = try #require(SVGParser().parse(source))
		let element = try #require(doc.elements.first)
		guard case .rect(let rect) = SVGAnimationTimeline(document: doc, time: time).applying(to: element) else {
			throw AnimationFailure.missingRect
		}
		return rect
	}

	private func x(_ attributes: String, at time: Double = 0.5) throws -> Double {
		try sample("<animate attributeName=\"x\" from=\"10\" to=\"50\" dur=\"1s\" \(attributes)/>", at: time).x
	}

	@Test func timingHandlesEndBoundsAndRestartPolicies() throws {
		#expect(try x(#"end=".25s""#) == 10)
		#expect(try x(#"max=".25s""#) == 10)
		#expect(try x(#"end=".25s" min=".75s""#) == 30)
		#expect(try x(#"min="2s" max=".1s""#) == 30)
		#expect(try x(#"begin="0s;.5s" restart="always""#, at: 0.75) == 20)
		#expect(try x(#"begin="0s;.5s" restart="never""#, at: 0.75) == 40)
		#expect(try x(#"begin="0s;.5s;2s" restart="whenNotActive""#, at: 0.75) == 40)
		#expect(try x(#"begin="0s;.5s;2s" restart="whenNotActive""#, at: 2.25) == 20)
	}

	@Test func removalAndFreezeRespectTheExactBoundaryAndPartialRepeats() throws {
		#expect(try x("", at: 1) == 10)
		#expect(try x(#"fill="freeze""#, at: 1) == 50)
		#expect(try x(#"repeatCount="2" fill="freeze""#, at: 1) == 10)
		#expect(try x(#"repeatCount="2" fill="freeze""#, at: 2) == 50)
		#expect(try x(#"repeatDur="2s""#, at: 1.5) == 30)
		#expect(try x(#"repeatCount="1.25" fill="freeze""#, at: 2) == 20)
		#expect(try x(#"end=".5s" fill="freeze""#, at: 2) == 30)
	}

	@Test func numericAdditionAccumulatesThePreviousEndValue() throws {
		#expect(try x(#"additive="sum""#) == 40)
		#expect(try x(#"accumulate="sum" repeatCount="3""#, at: 1.5) == 80)
		#expect(try x(#"accumulate="sum" repeatCount="3" fill="freeze""#, at: 3) == 150)
		#expect(try sample(#"<animate attributeName="x" by="10" dur="1s" additive="sum"/>"#).x == 15)
		#expect(try sample(#"<animate attributeName="x" to="20" dur="1s" additive="sum"/>"#).x == 15)
		#expect(try sample(#"<set attributeName="x" to="80" dur="1s"/>"#).x == 80)
	}

	@Test func motionSamplesPathFractionsAndTransforms() throws {
		let half = try sample(#"<animateMotion path="M0 0H80" dur="1s"/>"#)
		#expect(half.attributes.transform.tx == 40)
		let short = try sample(#"<animateMotion path="M0 0H80" keyPoints="0;.5" keyTimes="0;1" calcMode="linear" dur="1s"/>"#)
		#expect(short.attributes.transform.tx == 20)
		let rotated = try sample(#"<animateMotion path="M0 0V80" rotate="auto" dur="1s"/>"#)
		#expect(rotated.attributes.transform.ty == 40)
		#expect(abs(rotated.attributes.transform.b - 1) < 1e-8)
		let fromTo = try sample(#"<animateMotion from="0,10" to="20,50" dur="1s"/>"#)
		#expect(fromTo.attributes.transform == .identity.translatedBy(x: 10, y: 30))
	}

	@Test func pathReferenceOverridesInlineMotion() throws {
		let rect = try sample(##"<animateMotion path="M0 0H40" dur="1s"><mpath href="#road"/></animateMotion>"##,
							  definitions: #"<defs><path id="road" d="M0 0H80"/></defs>"#)
		#expect(rect.attributes.transform.tx == 40)
		let curve = try sample(#"<animateMotion path="M0 0Q50 100 100 0" dur="1s"/>"#)
		#expect(abs(curve.attributes.transform.tx - 50) < 0.01)
		#expect(abs(curve.attributes.transform.ty - 50) < 0.01)
	}

	@Test func motionUsesTheBrowserAnimationDistanceForCurves() throws {
		// Captured with pauseAnimations, setCurrentTime(0.6) and
		// getCTM. The path DOM's distance query gives different points.
		let cases = [
			("M5 70 Q50 -12 95 70", 62.20596, 32.01649, 0.45905),
			("M5 5 Q15 86 83 63", 37.02348, 64.39253, 0.41704),
			("M4 20 C3 5 61 85 80 38", 49.32043, 49.93422, 0.41837),
			("M2 5 L20 48 Q47 45 68 90", 40.96337, 53.49520, 0.59200)
		]
		for (commands, x, y, angle) in cases {
			let rect = try sample(##"<animateMotion dur="1s" rotate="auto"><mpath href="#road"/></animateMotion>"##,
				at: 0.6, definitions: #"<defs><path id="road" d="\#(commands)"/></defs>"#)
			let position = rect.attributes.transform
			#expect(abs(position.tx - x) < 0.0001)
			#expect(abs(position.ty - y) < 0.0001)
			#expect(abs(atan2(position.b, position.a) - angle) < 0.0001)
		}
	}

	@Test func discardRemovesRenderedTargetAtItsBeginTime() throws {
		let discard = #"<discard begin="1s"/>"#
		#expect(try sample(discard).attributes.display == .inline)
		#expect(try sample(discard, at: 1).attributes.display == .none)
	}
}

private enum AnimationFailure: Error { case missingRect }
