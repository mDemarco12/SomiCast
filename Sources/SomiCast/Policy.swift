import Foundation
import CoreGraphics

enum Quality: String, CaseIterable {
    case power = "Low Power", balanced = "Balanced", high = "High Quality", fast = "Low Latency"
    var width: Int { self == .high ? 3840 : self == .power || self == .fast ? 1280 : 1920 }
    var fps: Int32 { self == .fast ? 60 : 30 }
}

struct Destination: Identifiable, Hashable {
    let id: UInt32
    let name: String
    let primary: Bool
    let mirrored: Bool
    let active: Bool
    var eligible: Bool { active && !primary && !mirrored && id != 0 }
}

enum SourceID: Hashable {
    func hash(into hasher: inout Hasher) {
        switch self {
        case .window(let id, let pid): hasher.combine(id); hasher.combine(pid)
        case .display(let id, let rect): hasher.combine(id); hasher.combine(rect?.debugDescription)
        }
    }
    case window(UInt32, Int32)
    case display(UInt32, CGRect?)
    func safe(for target: UInt32?) -> Bool {
        switch self {
        case .window: return true
        case .display(let id, let rect):
            return id != target && (rect.map { $0.width >= 2 && $0.height >= 2 } ?? true)
        }
    }
}

struct FrameGate {
    private(set) var generation = 0
    private(set) var enabled = false
    mutating func invalidate() { generation += 1; enabled = false }
    mutating func begin() -> Int { invalidate(); enabled = true; return generation }
    func accepts(_ token: Int) -> Bool { enabled && generation == token }
}

enum Region {
    static func selection(from start: CGPoint, to end: CGPoint, scale: CGFloat, size: CGSize) -> CGRect? {
        guard scale > 0 else { return nil }
        let bounds = CGRect(origin: .zero, size: size)
        let rect = CGRect(x: min(start.x, end.x) / scale, y: min(start.y, end.y) / scale,
                          width: abs(end.x - start.x) / scale, height: abs(end.y - start.y) / scale)
            .intersection(bounds)
        guard !rect.isNull else { return nil }
        return rect
    }
}
