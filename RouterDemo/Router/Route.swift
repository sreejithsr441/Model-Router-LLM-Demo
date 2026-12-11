import Foundation

/// Where a prompt should be answered. Ordered from cheapest to most capable.
public enum Route: Int, CaseIterable, Comparable, Sendable, Codable, CustomStringConvertible {
    case onDevice = 0
    case pcc = 1
    case frontier = 2

    public static func < (lhs: Route, rhs: Route) -> Bool { lhs.rawValue < rhs.rawValue }

    public var description: String {
        switch self {
        case .onDevice: return "on_device"
        case .pcc: return "pcc"
        case .frontier: return "frontier"
        }
    }

    init?(label: String) {
        guard let r = Route.allCases.first(where: { $0.description == label }) else { return nil }
        self = r
    }
}

/// How much reasoning to ask Private Cloud Compute for, when the route is `.pcc`.
public enum ReasoningHint: String, Sendable, Codable {
    case none, light, moderate, deep
}

/// The router's answer, with enough detail to log, debug and show in UI.
public struct RouteDecision: Sendable, CustomStringConvertible {
    public enum Source: String, Sendable { case rule, model, fallback }

    /// The tier to use.
    public let route: Route
    /// What the model wanted before rules and availability were applied (nil if a rule decided alone).
    public let preferredRoute: Route?
    /// Model probabilities for [onDevice, pcc, frontier], if the model ran.
    public let probabilities: [Double]?
    public let source: Source
    public let reason: String
    /// Other usable tiers, in the order to try them if `route` fails (network error, quota, ...).
    public let fallbacks: [Route]
    public let reasoning: ReasoningHint
    /// Whether sensitive data was detected (so frontier was excluded).
    public let containsSensitiveData: Bool
    public let estimatedTokens: Int
    public let latency: TimeInterval

    public var description: String {
        let p = probabilities.map { $0.map { String(format: "%.2f", $0) }.joined(separator: "/") } ?? "-"
        return "\(route) [\(source.rawValue)] p=\(p) reason=\(reason) fallbacks=\(fallbacks)"
    }
}
