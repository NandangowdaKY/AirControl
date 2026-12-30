import Foundation
import ApplicationServices

@MainActor
protocol MacActionProviderProtocol: AnyObject {
    var isAccessibilityTrusted: Bool { get }
    func perform(_ action: MacAction) throws
}

/// Phase 1 foundation stub. Real Core Graphics and Accessibility execution are added in Phases 2 and 3.
@MainActor
final class MacActionProvider: MacActionProviderProtocol {
    var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    func perform(_ action: MacAction) throws {
        // Intentionally no-op during Phase 1 foundation.
    }
}
