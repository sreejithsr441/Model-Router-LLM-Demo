import Foundation

/// Mirrors `router_config.json` published with the model on Hugging Face.
public struct RouterModelConfig: Codable, Sendable {
    public struct Thresholds: Codable, Sendable {
        public var tCloud: Double
        public var tFrontier: Double
        enum CodingKeys: String, CodingKey { case tCloud = "t_cloud", tFrontier = "t_frontier" }
        public init(tCloud: Double, tFrontier: Double) { self.tCloud = tCloud; self.tFrontier = tFrontier }
    }

    public var labels: [String]
    public var maxLength: Int
    public var thresholds: Thresholds
    /// Pairs of [name, exclusive upper word limit]; the last limit is null.
    public var lengthBuckets: [[LengthBucketValue]]

    enum CodingKeys: String, CodingKey {
        case labels, thresholds
        case maxLength = "max_length"
        case lengthBuckets = "length_buckets"
    }

    public static func load(from url: URL) throws -> RouterModelConfig {
        try JSONDecoder().decode(RouterModelConfig.self, from: Data(contentsOf: url))
    }

    /// The same length hint the model saw in training: "len {bucket} | {prompt}".
    public func modelInput(for prompt: String) -> String {
        "len \(lengthBucket(for: prompt)) | \(prompt)"
    }

    public func lengthBucket(for prompt: String) -> String {
        // Python's str.split(): split on any whitespace run, ignore leading/trailing whitespace.
        let words = prompt.split(whereSeparator: { $0.isWhitespace }).count
        for pair in lengthBuckets {
            guard pair.count == 2, case .name(let name) = pair[0] else { continue }
            switch pair[1] {
            case .limit(let limit): if words < limit { return name }
            case .null: return name
            case .name: continue
            }
        }
        return "xxl"
    }
}

/// A JSON value inside `length_buckets`: a bucket name, a word limit, or null.
public enum LengthBucketValue: Codable, Sendable {
    case name(String)
    case limit(Int)
    case null

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let i = try? c.decode(Int.self) { self = .limit(i) }
        else { self = .name(try c.decode(String.self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .name(let s): try c.encode(s)
        case .limit(let i): try c.encode(i)
        case .null: try c.encodeNil()
        }
    }
}

/// App-level routing policy. These are product decisions, not model outputs.
public struct RouterPolicy: Sendable {
    /// Max prompt+history tokens to send on-device. The on-device model has 4,096 tokens shared
    /// between input and output, so leave room for the answer.
    public var onDeviceTokenBudget: Int = 3_000
    /// Max tokens for PCC (32K context, minus room for reasoning and output).
    public var pccTokenBudget: Int = 26_000
    /// Never send prompts with detected personal or financial data to a frontier provider.
    public var keepSensitiveDataOffFrontier: Bool = true
    /// Optional override of the model's thresholds (lower = escalate more often).
    public var thresholds: RouterModelConfig.Thresholds? = nil
    /// Send questions that need current information (news, prices, scores, weather) to frontier when allowed.
    public var detectLiveKnowledge: Bool = true
    /// When the model is unsure (max probability below this), go one tier up.
    public var escalateWhenConfidenceBelow: Double = 0.0

    public init() {}
}

/// What the app knows right now. Build it per request (cheap), or use `RoutingContext.detect`.
public struct RoutingContext: Sendable {
    public var isOnline: Bool
    public var onDeviceAvailable: Bool
    public var pccAvailable: Bool
    public var pccQuotaReached: Bool
    /// The user has opted in to third-party cloud models and the app has a provider configured.
    public var frontierEnabled: Bool
    /// Tokens already in the conversation (history, instructions, tool schemas) that will be sent too.
    public var existingContextTokens: Int
    /// The feature needs fresh web or world knowledge (e.g. news). Only frontier providers do that.
    public var needsLiveKnowledge: Bool
    /// Force a tier (e.g. user picked "Use best model").
    public var forcedRoute: Route?

    public init(isOnline: Bool = true, onDeviceAvailable: Bool = true, pccAvailable: Bool = true,
                pccQuotaReached: Bool = false, frontierEnabled: Bool = true, existingContextTokens: Int = 0,
                needsLiveKnowledge: Bool = false, forcedRoute: Route? = nil) {
        self.isOnline = isOnline
        self.onDeviceAvailable = onDeviceAvailable
        self.pccAvailable = pccAvailable
        self.pccQuotaReached = pccQuotaReached
        self.frontierEnabled = frontierEnabled
        self.existingContextTokens = existingContextTokens
        self.needsLiveKnowledge = needsLiveKnowledge
        self.forcedRoute = forcedRoute
    }
}
