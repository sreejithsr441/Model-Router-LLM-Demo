import Foundation
import CoreML

/// Settings for the optional Right/Wrong feedback (same Google Sheet script as the web demo).
/// Leave `url` empty to hide the buttons.
enum FeedbackConfig {
    static let url = ""
    static let key = "change-me-to-a-long-random-word"
}

struct ChatMessage: Identifiable {
    enum Kind {
        case user(String)
        case result(RouteDecision, prompt: String)
        case error(String)
    }
    enum Feedback: Equatable {
        case none, choosing, sending, saved(String), failed
    }
    let id = UUID()
    let kind: Kind
    var feedback: Feedback = .none
}

/// Loads the bundled Core ML router and keeps the conversation.
@MainActor
final class RouterEngine: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var ready = false
    @Published var status = "Loading the router model…"
    @Published var benchmark: String?
    @Published var computeUnits: MLComputeUnits = .cpuAndNeuralEngine

    // Device context the rules use. Change them in Settings to see tiers being removed.
    @Published var isOnline = true
    @Published var pccAvailable = true
    @Published var frontierEnabled = true

    private var classifier: RouterClassifier?
    private var router: PromptRouter?
    private let session = String(UUID().uuidString.prefix(8))

    var feedbackEnabled: Bool { !FeedbackConfig.url.isEmpty }

    func load() async {
        ready = false
        status = "Loading the router model…"
        let start = Date()
        do {
            // Model/PromptRouterInt8.mlpackage, Model/router_config.json and Model/vocab.txt are in the app bundle.
            let c = try await RouterClassifier(bundle: .main, modelName: "PromptRouterInt8", computeUnits: computeUnits)
            classifier = c
            router = PromptRouter(classifier: c)
            status = String(format: "Model loaded in %.0f ms on %@. Everything runs %@.",
                            Date().timeIntervalSince(start) * 1000, unitsName(computeUnits), deviceLabel)
            ready = true
        } catch {
            status = "Couldn't load the model (\(error)). Run scripts/download_model.sh, then build again."
        }
    }

    func send(_ text: String) {
        let prompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        messages.append(ChatMessage(kind: .user(prompt)))
        guard let router else {
            messages.append(ChatMessage(kind: .error("The model isn't loaded yet.")))
            return
        }
        let context = RoutingContext(isOnline: isOnline, pccAvailable: pccAvailable, frontierEnabled: frontierEnabled)
        let decision = router.decide(prompt, context: context)
        messages.append(ChatMessage(kind: .result(decision, prompt: prompt)))
    }

    func clear() { messages.removeAll() }

    // MARK: Feedback

    func startCorrection(_ id: UUID) {
        if let i = messages.firstIndex(where: { $0.id == id }) { messages[i].feedback = .choosing }
    }

    func rate(_ id: UUID, correct: Route) async {
        guard let i = messages.firstIndex(where: { $0.id == id }),
              case .result(let decision, prompt: let prompt) = messages[i].kind,
              let url = URL(string: FeedbackConfig.url) else { return }
        messages[i].feedback = .sending
        let verdict = correct == decision.route ? "right" : "wrong"
        let payload: [String: Any] = [
            "key": FeedbackConfig.key,
            "tester": UserDefaults.standard.string(forKey: "tester") ?? "",
            "prompt": prompt,
            "predicted": decision.route.description,
            "verdict": verdict,
            "correct_tier": correct.description,
            "probs": decision.probabilities ?? [],
            "note": "",
            "model": "ios-demo",
            "thresholds": "",
            "session": session,
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("text/plain;charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        var ok = false
        if let response = try? await URLSession.shared.data(for: request),
           let json = try? JSONSerialization.jsonObject(with: response.0) as? [String: Any] {
            ok = (json["ok"] as? Bool) ?? false
        }
        guard let j = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[j].feedback = ok ? .saved(verdict == "right" ? "Saved: right. Thanks!" : "Saved: should be \(displayName(correct)). Thanks!") : .failed
    }

    // MARK: Benchmark

    /// Times the classifier alone (tokenizer + Core ML), which is what runs for every prompt.
    func runBenchmark() async {
        guard let classifier else { return }
        benchmark = "Running…"
        let prompts = examplePrompts
        let times: [Double] = await Task.detached(priority: .userInitiated) {
            for p in prompts { _ = try? classifier.probabilities(for: p) }   // warm-up
            var t: [Double] = []
            for i in 0..<100 {
                let s = CFAbsoluteTimeGetCurrent()
                _ = try? classifier.probabilities(for: prompts[i % prompts.count])
                t.append((CFAbsoluteTimeGetCurrent() - s) * 1000)
            }
            return t.sorted()
        }.value
        benchmark = String(format: "Median %.1f ms · p90 %.1f ms · fastest %.1f ms\n100 runs on %@",
                           times[times.count / 2], times[Int(Double(times.count) * 0.9)], times.first ?? 0,
                           unitsName(computeUnits))
    }

    func unitsName(_ u: MLComputeUnits) -> String {
        switch u {
        case .cpuOnly: return "CPU only"
        case .cpuAndGPU: return "CPU + GPU"
        case .cpuAndNeuralEngine: return "CPU + Neural Engine"
        case .all: return "all compute units"
        @unknown default: return "other"
        }
    }
}

let examplePrompts = [
    "Fix the grammar: me and him goes to the store yesterday",
    "Plan a 4-day Kerala trip for a family of four with a rough budget",
    "Find the race condition in this Go worker pool and redesign it with proper cancellation",
    "Write a 300-word cover letter for a junior data analyst role",
    "What happened in the stock market today and why?",
    "My card is 4111 1111 1111 1111, is this charge legit?",
]

func displayName(_ r: Route) -> String {
    switch r {
    case .onDevice: return "On-device"
    case .pcc: return "Private Cloud Compute"
    case .frontier: return "Frontier model"
    }
}

/// Where timings come from: the Simulator runs on the Mac's CPU, so its numbers aren't phone numbers.
#if targetEnvironment(simulator)
let deviceLabel = "in the Simulator (your Mac's CPU)"
#else
let deviceLabel = "on this iPhone"
#endif

func shortName(_ r: Route) -> String {
    switch r {
    case .onDevice: return "On-device"
    case .pcc: return "PCC"
    case .frontier: return "Frontier"
    }
}
