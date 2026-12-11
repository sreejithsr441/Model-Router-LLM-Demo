import SwiftUI
import CoreML

/// Device context for the rules, and an on-device speed test.
struct SettingsView: View {
    @ObservedObject var engine: RouterEngine
    @AppStorage("tester") private var tester = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Online", isOn: $engine.isOnline)
                    Toggle("PCC available", isOn: $engine.pccAvailable)
                    Toggle("Frontier models allowed", isOn: $engine.frontierEnabled)
                } header: {
                    Text("Device context")
                } footer: {
                    Text("The rules use these before the classifier decides. Turn one off and send a prompt again to see that tier removed.")
                }

                Section {
                    Picker("Compute units", selection: $engine.computeUnits) {
                        Text("CPU + Neural Engine").tag(MLComputeUnits.cpuAndNeuralEngine)
                        Text("CPU only").tag(MLComputeUnits.cpuOnly)
                        Text("All units").tag(MLComputeUnits.all)
                    }
                    .onChange(of: engine.computeUnits) { Task { await engine.load() } }
                    Button("Run benchmark (100 decisions)") { Task { await engine.runBenchmark() } }
                        .disabled(!engine.ready)
                    if let b = engine.benchmark {
                        Text(b).font(.callout.monospacedDigit())
                    }
                } header: {
                    Text("Speed on this device")
                } footer: {
                    Text("Times the tokenizer and Core ML model together. Measure on a real iPhone, not the simulator.")
                }

                if engine.feedbackEnabled {
                    Section {
                        TextField("Your name (optional)", text: $tester)
                    } header: {
                        Text("Feedback")
                    } footer: {
                        Text("Rated prompts are saved for training. Please don't type confidential or customer data.")
                    }
                }

                Section {
                    Text(engine.status).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
