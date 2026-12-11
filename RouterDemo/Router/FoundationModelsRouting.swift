// Needs the iOS 27 SDK (Xcode 27): PrivateCloudComputeLanguageModel and the LanguageModel protocol.
// With an older toolchain this file is skipped and the router core still works.
#if canImport(FoundationModels) && compiler(>=6.3)
import Foundation
import FoundationModels

@available(iOS 27.0, macOS 27.0, visionOS 27.0, *)
public extension RoutingContext {
    /// Fills availability from the Foundation Models framework. `isOnline` comes from your own
    /// network monitor (e.g. `NWPathMonitor`); `frontierEnabled` from your settings/consent screen.
    static func detect(isOnline: Bool, frontierEnabled: Bool, existingContextTokens: Int = 0) -> RoutingContext {
        let pcc = PrivateCloudComputeLanguageModel()
        let pccAvailable: Bool
        if case .available = pcc.availability { pccAvailable = true } else { pccAvailable = false }
        let onDeviceAvailable: Bool
        if case .available = SystemLanguageModel.default.availability { onDeviceAvailable = true } else { onDeviceAvailable = false }
        return RoutingContext(isOnline: isOnline,
                              onDeviceAvailable: onDeviceAvailable,
                              pccAvailable: pccAvailable,
                              pccQuotaReached: pcc.quotaUsage.isLimitReached,
                              frontierEnabled: frontierEnabled,
                              existingContextTokens: existingContextTokens)
    }
}

/// Routes a prompt, answers it with the chosen model, and falls back to the next usable tier if
/// that model fails (offline, PCC quota reached, provider error).
@available(iOS 27.0, macOS 27.0, visionOS 27.0, *)
public final class RoutedAssistant {
    public let router: PromptRouter
    /// Your frontier provider: any model conforming to Foundation Models' `LanguageModel` protocol
    /// (for example a Claude or Gemini provider). Nil disables the frontier tier.
    public let frontierModel: (any LanguageModel)?
    public let instructions: String?
    public var onDecision: ((RouteDecision) -> Void)?

    public init(router: PromptRouter, frontierModel: (any LanguageModel)?, instructions: String? = nil) {
        self.router = router
        self.frontierModel = frontierModel
        self.instructions = instructions
    }

    public struct Answer {
        public let text: String
        public let route: Route
        public let decision: RouteDecision
    }

    public func respond(to prompt: String, context: RoutingContext) async throws -> Answer {
        var ctx = context
        ctx.frontierEnabled = ctx.frontierEnabled && frontierModel != nil
        let decision = router.decide(prompt, context: ctx)
        onDecision?(decision)

        var lastError: Error?
        for route in [decision.route] + decision.fallbacks {
            do {
                let session = makeSession(for: route)
                let response: LanguageModelSession.Response<String>
                if route == .pcc, let level = Self.reasoningLevel(decision.reasoning) {
                    response = try await session.respond(to: prompt, contextOptions: ContextOptions(reasoningLevel: level))
                } else {
                    response = try await session.respond(to: prompt)
                }
                return Answer(text: response.content, route: route, decision: decision)
            } catch {
                lastError = error   // e.g. PrivateCloudComputeLanguageModel.Error.quotaLimitReached, network
                continue
            }
        }
        throw lastError ?? RouterError.modelOutputMissing
    }

    /// One place that maps a route to a model. Keep a session per conversation in your app if you
    /// need multi-turn memory; this creates a fresh one per call.
    public func makeSession(for route: Route) -> LanguageModelSession {
        switch route {
        case .onDevice:
            return LanguageModelSession(model: SystemLanguageModel.default, instructions: instructions)
        case .pcc:
            return LanguageModelSession(model: PrivateCloudComputeLanguageModel(), instructions: instructions)
        case .frontier:
            if let frontierModel {
                return LanguageModelSession(model: frontierModel, instructions: instructions)
            }
            return LanguageModelSession(model: PrivateCloudComputeLanguageModel(), instructions: instructions)
        }
    }

    static func reasoningLevel(_ hint: ReasoningHint) -> ContextOptions.ReasoningLevel? {
        switch hint {
        case .none: return nil
        case .light: return .light
        case .moderate: return .moderate
        case .deep: return .deep
        }
    }
}
#endif
