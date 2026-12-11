import Foundation

/// Decides where a prompt should go: hard rules first, then the on-device classifier.
///
///     let router = try await PromptRouter(classifier: RouterClassifier())
///     let decision = router.decide("Plan a 5-day trip to Tokyo", context: RoutingContext())
///
public final class PromptRouter: Sendable {
    public let classifier: RouterClassifier?
    public let policy: RouterPolicy
    public let detector: SensitiveDataDetector

    /// - Parameter classifier: pass nil to run rules only (e.g. while the model downloads).
    public init(classifier: RouterClassifier?, policy: RouterPolicy = RouterPolicy(),
                detector: SensitiveDataDetector = SensitiveDataDetector()) {
        self.classifier = classifier
        self.policy = policy
        self.detector = detector
    }

    public func decide(_ prompt: String, context: RoutingContext) -> RouteDecision {
        let start = Date()
        let tokens = Self.estimateTokens(prompt) + context.existingContextTokens
        let sensitive = policy.keepSensitiveDataOffFrontier && !detector.detect(in: prompt).isEmpty

        func done(_ route: Route, preferred: Route? = nil, probs: [Double]? = nil,
                  source: RouteDecision.Source, reason: String, allowed: [Route]) -> RouteDecision {
            // Fallback order: next tiers up first (better quality), then down.
            let up = allowed.filter { $0 > route }.sorted()
            let down = allowed.filter { $0 < route }.sorted(by: >)
            return RouteDecision(route: route, preferredRoute: preferred, probabilities: probs, source: source,
                                 reason: reason, fallbacks: up + down,
                                 reasoning: Self.reasoningHint(route: route, preferred: preferred, probs: probs),
                                 containsSensitiveData: sensitive, estimatedTokens: tokens,
                                 latency: Date().timeIntervalSince(start))
        }

        // 1. Which tiers are usable right now?
        var allowed: [Route] = []
        var why: [String] = []
        if context.onDeviceAvailable {
            if tokens <= policy.onDeviceTokenBudget { allowed.append(.onDevice) } else { why.append("too long for on-device") }
        } else { why.append("on-device unavailable") }
        if context.isOnline && context.pccAvailable && !context.pccQuotaReached {
            if tokens <= policy.pccTokenBudget { allowed.append(.pcc) } else { why.append("too long for PCC") }
        } else if !context.isOnline { why.append("offline") }
        else if context.pccQuotaReached { why.append("PCC quota reached") }
        if context.isOnline && context.frontierEnabled {
            if sensitive { why.append("sensitive data kept off frontier") } else { allowed.append(.frontier) }
        }

        // 2. Hard rules.
        if let forced = context.forcedRoute {
            if allowed.contains(forced) {
                return done(forced, source: .rule, reason: "forced by app", allowed: allowed)
            }
            why.append("forced \(forced) unavailable")
        }
        if allowed.isEmpty {
            // Nothing fits; on-device is the only thing that never needs a network. The app should
            // trim or summarise the context, or tell the user.
            return done(.onDevice, source: .fallback, reason: "no tier available (" + why.joined(separator: ", ") + ")",
                        allowed: [])
        }
        if allowed.count == 1 {
            return done(allowed[0], source: .rule, reason: why.isEmpty ? "only tier available" : why.joined(separator: ", "),
                        allowed: allowed)
        }
        // Questions about current events, prices, scores or weather need a frontier model with live data.
        let liveCue: String? = context.needsLiveKnowledge ? "flagged by the app"
            : (policy.detectLiveKnowledge ? LiveKnowledgeDetector().match(in: prompt) : nil)
        if let cue = liveCue {
            if allowed.contains(.frontier) {
                return done(.frontier, source: .rule, reason: "needs up-to-date information (\(cue))", allowed: allowed)
            }
            why.append("needs up-to-date information (\(cue)), but frontier isn't allowed")
        }

        // 3. The model decides among what's left.
        guard let classifier, let probs = try? classifier.probabilities(for: prompt) else {
            // No model: prefer PCC (privacy-preserving and capable), else the cheapest allowed tier.
            let pick = allowed.contains(.pcc) ? Route.pcc : allowed[0]
            return done(pick, source: .fallback, reason: "classifier unavailable", allowed: allowed)
        }
        let t = policy.thresholds ?? classifier.config.thresholds
        var preferred: Route = probs[2] >= t.tFrontier ? .frontier
            : (probs[1] + probs[2] >= t.tCloud ? .pcc : .onDevice)
        if let maxP = probs.max(), maxP < policy.escalateWhenConfidenceBelow, preferred < .frontier {
            preferred = Route(rawValue: preferred.rawValue + 1)!
        }

        // Cheapest allowed tier at least as strong as preferred; else the strongest allowed.
        let route = allowed.filter { $0 >= preferred }.min() ?? allowed.max()!
        var reason = "model prefers \(preferred)"
        if route != preferred { reason += "; using \(route) (" + (why.isEmpty ? "availability" : why.joined(separator: ", ")) + ")" }
        return done(route, preferred: preferred, probs: probs, source: .model, reason: reason, allowed: allowed)
    }

    /// Rough token count for budgeting: about 4 characters per token for English, and about one per
    /// character for CJK text. On iOS 26.4+ you can use the Foundation Models token-counting APIs instead.
    public static func estimateTokens(_ text: String) -> Int {
        var cjk = 0, other = 0
        for s in text.unicodeScalars {
            if (0x3040...0x30FF).contains(s.value) || (0x4E00...0x9FFF).contains(s.value) || (0xAC00...0xD7AF).contains(s.value) {
                cjk += 1
            } else {
                other += 1
            }
        }
        return cjk + Int((Double(other) / 3.5).rounded(.up))
    }

    static func reasoningHint(route: Route, preferred: Route?, probs: [Double]?) -> ReasoningHint {
        guard route == .pcc else { return .none }
        // Frontier-level task that has to stay on PCC (privacy, consent): think harder.
        if preferred == .frontier { return .deep }
        guard let p = probs else { return .moderate }
        if p[2] > 0.25 { return .deep }
        if p[1] > 0.6 { return .moderate }
        return .light
    }
}
