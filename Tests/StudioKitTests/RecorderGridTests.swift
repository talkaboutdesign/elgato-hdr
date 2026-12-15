import XCTest
@testable import StudioKit

/// The recorder's frame-grid rule, fed arrival times the way `appendVideo` feeds it (issue #26).
final class RecorderGridTests: XCTestCase {
    /// Returns frames kept, frames discarded as duplicates, empty slots, and the furthest any kept frame was placed from
    /// its arrival (in frames), for `frames` arrivals at 60 fps.
    func run(phase: Double, jitterMs: Double, ppm: Double = 0, dropEvery: Int = 0, frames: Int = 3600) -> (kept: Int, dups: Int, gaps: Int, maxShift: Double) {
        var rng = SplitMix(seed: 7)
        var last: Int64 = -1, kept = 0, dups = 0, gaps = 0, maxShift = 0.0
        for k in 0..<frames {
            let jitter: Double = (rng.uniform() * 2 - 1) * jitterMs / 1000 * 60
            if dropEvery > 0 && k > 0 && k % dropEvery == 0 { continue }
            let ideal: Double = max(0, Double(k) * (1 + ppm * 1e-6) + phase + jitter)
            let index = Recorder.gridIndex(ideal: ideal, last: last)
            if index <= last { dups += 1; continue }
            if last >= 0 && index > last + 1 { gaps += Int(index - last - 1) }
            last = index; kept += 1; maxShift = max(maxShift, abs(Double(index) - ideal))
        }
        return (kept, dups, gaps, maxShift)
    }

    func testArrivalsAtTheHalfFramePointLoseNothing() {
        // Plain rounding lost about a quarter of these frames.
        for jitterMs in [0.2, 1.0, 3.0] {
            let r = run(phase: 0.5, jitterMs: jitterMs)
            XCTAssertEqual(r.kept, 3600, "jitter \(jitterMs) ms"); XCTAssertEqual(r.dups, 0); XCTAssertEqual(r.gaps, 0)
        }
    }

    func testClockDriftThroughTheHalfFramePointLosesNothing() {
        // 100 ppm over 10 minutes moves the arrival phase by 3.6 frames: through the half-frame point several times.
        // The kept frames then span more slots than there are frames, so a slot is skipped each time a whole frame of
        // drift has built up (3 or 4 here); no frame is discarded.
        for ppm in [100.0, -100.0] {
            let r = run(phase: 0.4, jitterMs: 1, ppm: ppm, frames: 36000)
            XCTAssertEqual(r.kept + r.dups, 36000, "ppm \(ppm)")
            XCTAssertLessThanOrEqual(r.dups + r.gaps, 4, "ppm \(ppm): \(r)")
        }
    }

    func testADroppedFrameKeepsItsHole() {
        for phase in [0.0, 0.25] {
            let r = run(phase: phase, jitterMs: 1, dropEvery: 300)
            XCTAssertEqual(r.kept, 3600 - 11, "phase \(phase)"); XCTAssertEqual(r.dups, 0); XCTAssertEqual(r.gaps, 11, "phase \(phase)")
        }
    }

    func testNoFrameIsPlacedFarFromItsArrival() {
        // At the half-frame point a hole is as close to one slot as to the next, so its place is not exact; what holds
        // for every phase is that nothing is discarded and no frame lands more than 0.75 frame from when it arrived.
        for phase in [0.0, 0.25, 0.4, 0.5, 0.6, 0.75] {
            let r = run(phase: phase, jitterMs: 1, ppm: 100, dropEvery: 300)
            XCTAssertEqual(r.kept, 3600 - 11, "phase \(phase)"); XCTAssertEqual(r.dups, 0, "phase \(phase)")
            XCTAssertLessThan(r.maxShift, 0.75, "phase \(phase)")
            XCTAssertLessThanOrEqual(abs(r.gaps - 11), 1, "phase \(phase): \(r)")
        }
    }

    func testFirstFrameAndLongStallsRoundToTheNearestSlot() {
        XCTAssertEqual(Recorder.gridIndex(ideal: 7.4, last: -1), 7)
        XCTAssertEqual(Recorder.gridIndex(ideal: 20.6, last: 3), 21)
    }
}
