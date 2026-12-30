import Foundation

@MainActor
protocol ActionEngineProtocol: AnyObject {
    func execute(_ request: ActionRequest) throws
}

/// Phase 1 foundation stub. Delegates approved actions to MacActionProvider in Phases 2 and 3.
@MainActor
final class ActionEngine: ActionEngineProtocol {
    private let actionProvider: MacActionProviderProtocol

    init(actionProvider: MacActionProviderProtocol) {
        self.actionProvider = actionProvider
    }

    func execute(_ request: ActionRequest) throws {
        try actionProvider.perform(request.action)
    }
}
