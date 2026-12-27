#if canImport(XCTest) && !STANDALONE
import XCTest
@testable import SomiCast
#else
import CoreGraphics
class XCTestCase {}
func XCTAssertTrue(_ value: Bool, line: UInt = #line) { precondition(value, "Failure at line \(line)") }
func XCTAssertFalse(_ value: Bool, line: UInt = #line) { XCTAssertTrue(!value, line: line) }
func XCTAssertNil<T>(_ value: T?, line: UInt = #line) { XCTAssertTrue(value == nil, line: line) }
func XCTAssertEqual<T: Equatable>(_ lhs: T, _ rhs: T, line: UInt = #line) { XCTAssertTrue(lhs == rhs, line: line) }
@main
enum Runner {
    static func main() {
        let suite = PolicyTests()
        suite.testDestinationMustBeActiveSecondaryExtendedScreen()
        suite.testSourceCannotFeedBack()
        suite.testLateCallbacksAfterPauseAndSwitch()
        suite.testCropMapsReverseDragAndClips()
        suite.testPresetCaps()
        print("5 policy tests passed")
    }
}
#endif

final class PolicyTests: XCTestCase {
    func testDestinationMustBeActiveSecondaryExtendedScreen() {
        for primary in [true, false] {
            for mirror in [true, false] {
                for active in [true, false] {
                    let screen = Destination(id: 2, name: "TV", primary: primary, mirrored: mirror, active: active)
                    XCTAssertEqual(screen.eligible, active && !primary && !mirror)
                }
            }
        }
        XCTAssertFalse(Destination(id: 0, name: "", primary: false, mirrored: false, active: true).eligible)
    }

    func testSourceCannotFeedBack() {
        XCTAssertFalse(SourceID.display(12, nil).safe(for: 12))
        XCTAssertTrue(SourceID.display(12, nil).safe(for: nil))
        XCTAssertFalse(SourceID.display(12, CGRect(x: 0, y: 0, width: 10, height: 10)).safe(for: 12))
        XCTAssertFalse(SourceID.display(12, .zero).safe(for: 11))
        XCTAssertTrue(SourceID.window(12, 7).safe(for: 12))
    }

    func testLateCallbacksAfterPauseAndSwitch() {
        var gate = FrameGate()
        let first = gate.begin()
        XCTAssertTrue(gate.accepts(first))
        gate.invalidate()
        XCTAssertFalse(gate.accepts(first))
        let second = gate.begin()
        XCTAssertFalse(gate.accepts(first))
        XCTAssertTrue(gate.accepts(second))
        _ = gate.begin()
        XCTAssertFalse(gate.accepts(second))
    }

    func testCropMapsReverseDragAndClips() {
        let size = CGSize(width: 1000, height: 500)
        let result = Region.selection(from: CGPoint(x: 400, y: 180), to: CGPoint(x: -20, y: 50), scale: 0.5, size: size)
        XCTAssertEqual(result, CGRect(x: 0, y: 100, width: 800, height: 260))
        XCTAssertNil(Region.selection(from: .zero, to: .zero, scale: 0, size: size))
    }

    func testPresetCaps() {
        XCTAssertEqual(Quality.balanced.width, 1920)
        XCTAssertEqual(Quality.balanced.fps, 30)
        XCTAssertEqual(Quality.high.width, 3840)
        XCTAssertEqual(Quality.fast.fps, 60)
    }
}
