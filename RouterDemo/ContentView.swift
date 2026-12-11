import SwiftUI

/// Chat-style demo, like the web version: type a prompt, see where the router sends it.
struct ContentView: View {
    @StateObject private var engine = RouterEngine()
    @State private var draft = ""
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            IntroCard(status: engine.status, ready: engine.ready)
                            ForEach(engine.messages) { message in
                                MessageRow(message: message, engine: engine)
                                    .id(message.id)
                            }
                        }
                        .padding()
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: engine.messages.count) {
                        if let last = engine.messages.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(examplePrompts, id: \.self) { example in
                            Button {
                                engine.send(example)
                            } label: {
                                Text(example)
                                    .font(.footnote)
                                    .lineLimit(1)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Capsule().strokeBorder(Color.secondary.opacity(0.35)))
                            }
                            .buttonStyle(.plain)
                            .disabled(!engine.ready)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }

                HStack(alignment: .bottom, spacing: 8) {
                    TextField("Ask anything…", text: $draft, axis: .vertical)
                        .lineLimit(1...5)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 20).fill(Color(.secondarySystemBackground)))
                        .onSubmit(submit)
                    Button(action: submit) {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 34))
                    }
                    .disabled(!engine.ready || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
            .navigationTitle("Prompt Router")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear") { engine.clear() }.disabled(engine.messages.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView(engine: engine) }
            .task { await engine.load() }
        }
    }

    private func submit() {
        guard engine.ready else { return }
        engine.send(draft)
        draft = ""
    }
}

struct IntroCard: View {
    let status: String
    let ready: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Type a message and the on-device router decides where it should go: on-device, Apple Private Cloud Compute, or a frontier model. This demo shows routing decisions only; it doesn't generate answers.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                if !ready { ProgressView().controlSize(.small) }
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.bottom, 4)
    }
}

struct MessageRow: View {
    let message: ChatMessage
    @ObservedObject var engine: RouterEngine

    var body: some View {
        switch message.kind {
        case .user(let text):
            HStack {
                Spacer(minLength: 48)
                Text(text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .foregroundStyle(Color(.systemBackground))
                    .background(RoundedRectangle(cornerRadius: 18).fill(Color.primary))
            }
        case .result(let decision, prompt: _):
            ResultCard(message: message, decision: decision, engine: engine)
        case .error(let text):
            Text(text).font(.footnote).foregroundStyle(.red)
        }
    }
}

struct ResultCard: View {
    let message: ChatMessage
    let decision: RouteDecision
    @ObservedObject var engine: RouterEngine

    private func color(_ r: Route) -> Color {
        switch r {
        case .onDevice: return .green
        case .pcc: return .indigo
        case .frontier: return .orange
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("→ \(displayName(decision.route))")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color(decision.route))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(color(decision.route).opacity(0.15)))

            if let p = decision.probabilities, p.count == 3 {
                ForEach(Route.allCases, id: \.self) { r in
                    HStack(spacing: 8) {
                        Text(shortName(r)).font(.caption).frame(width: 70, alignment: .leading)
                        ProgressView(value: p[r.rawValue]).tint(color(r))
                        Text(String(format: "%.0f%%", p[r.rawValue] * 100))
                            .font(.caption.monospacedDigit())
                            .frame(width: 38, alignment: .trailing)
                    }
                }
            }

            Text(decision.reason).font(.caption).foregroundStyle(.secondary)
            if decision.containsSensitiveData {
                Label("Personal data found, so frontier is excluded", systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Text(String(format: "Decided in %.1f ms %@ · ~%ld tokens", decision.latency * 1000, deviceLabel, decision.estimatedTokens))
                .font(.caption2)
                .foregroundStyle(.secondary)

            if engine.feedbackEnabled {
                Divider()
                feedback
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(.secondarySystemBackground)))
        .padding(.trailing, 32)
    }

    @ViewBuilder private var feedback: some View {
        switch message.feedback {
        case .none:
            HStack {
                Text("Was this the right tier?").font(.caption)
                Spacer()
                Button("✓ Right") { Task { await engine.rate(message.id, correct: decision.route) } }
                Button("✗ Wrong") { engine.startCorrection(message.id) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        case .choosing:
            HStack {
                Text("It should go to:").font(.caption)
                Spacer()
                ForEach(Route.allCases.filter { $0 != decision.route }, id: \.self) { r in
                    Button(shortName(r)) { Task { await engine.rate(message.id, correct: r) } }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        case .sending:
            ProgressView().controlSize(.small)
        case .saved(let text):
            Text(text).font(.caption).foregroundStyle(.green)
        case .failed:
            Text("Couldn't save. Check your connection and try again.").font(.caption).foregroundStyle(.red)
        }
    }
}
