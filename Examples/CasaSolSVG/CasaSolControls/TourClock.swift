import Foundation
import SwiftSVG

/// Share the authored transitions with the manual demo. Only this host links
/// the roof to the end of Home and omits the intermediate invitation.
struct TourScene {
    let document: SVGDocument
    let growth: TimeInterval
    let lift: TimeInterval

    static let bundled: TourScene? = {
        guard let url = Bundle.main.url(forResource: "CasaSol", withExtension: "svg"),
              let data = try? Data(contentsOf: url),
              let document = SVGParser().parse(data) else { return nil }
        return TourScene(document: document)
    }()

    init?(document: SVGDocument) {
        let casa = CasaSolControls()
        var document = document
        document.animations.removeAll { element in
            guard case .set(let track) = element else { return false }
            return casa.overrides[track.id] == casa.showInvite
        }
        let gates = document.animations.enumerated().compactMap { index, element -> (Int, SVGSetData)? in
            guard case .set(let track) = element else { return nil }
            return (index, track)
        }
        guard let (_, grow) = gates.first(where: { casa.overrides[$0.1.id] == casa.growVilla }),
              let (index, roof) = gates.first(where: { casa.overrides[$0.1.id] == casa.roofLift }),
              case .clock(_, let growth) = grow.timing.dur,
              case .clock(_, let lift) = roof.timing.dur else { return nil }

        document.animations[index] = .set(SVGSetData(
            id: roof.id, target: roof.target, attributeName: roof.attributeName, toValue: roof.toValue,
            timing: SVGAnimationTimingData(begin: [.unresolved("\(grow.id).end")], dur: roof.timing.dur)
        ))
        self.document = document
        self.growth = growth
        self.lift = lift
    }
}

/// Keep each run on the SVG's absolute clock. Room taps and the SVG's
/// restart action need distinct timestamps even when the clock is stopped.
struct TourClock {
    private var start: TimeInterval = 0
    private var position: TimeInterval = 0
    private var end: TimeInterval = 0
    private var runningSince: Date?
    private var resumeAfterScrub = false
    private(set) var canReview = false

    var duration: TimeInterval { end - start }
    var isPlaying: Bool { runningSince != nil }
    var needsTimelineUpdates: Bool { isPlaying || resumeAfterScrub }

    func elapsed(at time: TimeInterval) -> TimeInterval { time - start }

    func time(at date: Date) -> TimeInterval {
        guard let runningSince else { return position }
        return min(end, position + max(0, date.timeIntervalSince(runningSince)))
    }

    func atEnd(_ time: TimeInterval) -> Bool { time >= end }

    mutating func begin(at time: TimeInterval, scene: TourScene, reduceMotion: Bool) {
        start = time
        end = time + scene.growth + scene.lift
        position = reduceMotion ? end : start
        runningSince = reduceMotion ? nil : .now
        canReview = reduceMotion
    }

    mutating func settle() {
        position = end
        runningSince = nil
        canReview = true
    }

    mutating func recordSelection(at time: TimeInterval) {
        position = time.nextUp
        end = position
        if !canReview { start = position } // Direct Rooms skips the tour.
    }

    mutating func restart(at time: TimeInterval) {
        self = TourClock()
        recordSelection(at: time)
    }

    mutating func toggle() {
        if isPlaying {
            position = time(at: .now)
            runningSince = nil
        } else {
            if atEnd(position) { position = start }
            runningSince = .now
        }
    }

    mutating func scrubbing(_ active: Bool) {
        if active, isPlaying {
            resumeAfterScrub = true
            toggle()
        } else if !active, resumeAfterScrub {
            resumeAfterScrub = false
            if !atEnd(position) { runningSince = .now }
        }
    }

    mutating func seek(to elapsed: TimeInterval) {
        position = elapsed >= duration ? end : start + max(0, elapsed)
        if isPlaying { runningSince = .now }
    }
}
