# Prompt Router: iOS demo

An iPhone app that decides where a prompt should go before anything is sent: Apple's **on-device** model,
Apple **Private Cloud Compute (PCC)**, or a **frontier** model such as Claude or Gemini.

The decision is made on the phone by a small classifier, the
[prompt router model](https://huggingface.co/sreejithsriosllm/prompt-router-minilm)
(22.7M parameters, int8 Core ML, about 23 MB), plus a few simple rules. Nothing leaves the device to make
the decision.

The app works like the [web demo](https://huggingface.co/spaces/sreejithsriosllm/prompt-router-demo):
type a message or tap an example, and it shows the chosen tier, the score for each tier, the reason, and how
long the decision took. It **only routes**; it doesn't generate answers.

## Screenshots

<p align="center">
  <img width="1206" height="2622" alt="Screenshot iPhone 17 Pro 10-12-2026 at 11 30 48 AM" src="https://github.com/user-attachments/assets/cc086603-25eb-46ba-b688-17414e33b974" />
  &nbsp;
  <img width="1179" height="2556" alt="Image" src="https://github.com/user-attachments/assets/f1ac456a-ddd5-4bb8-8623-0ec717603a01" />
  &nbsp;
  <img width="1206" height="2622" alt="Screenshot iPhone 17 Pro 10-12-2026 at 11 30 48 AM" src="https://github.com/user-attachments/assets/88ba84a1-440e-4630-b7dc-5ed6b4a6dbc1" />

</p>

## How it decides

1. **Rules remove tiers that can't be used**
   - No network: only on-device is left.
   - Prompt plus context over 3,000 tokens: no on-device. Over 26,000 tokens: no PCC either.
   - PCC quota used up: no PCC. Third-party models turned off: no frontier.
   - The prompt contains an email address, phone number, card number (Luhn-checked), IBAN, SSN or a secret:
     no frontier, so that data stays with Apple.
2. **One rule picks a tier.** Questions that need up-to-date information (news, stock prices, weather,
   scores, "what happened today") go to frontier if it's allowed, because only a frontier model with web
   access can answer them. Everyday uses of "today" ("Plan my day today") and prompts that bring their own
   text ("Summarise this article: …") are left alone.
3. **The classifier scores the rest.** It gives a probability for each tier, and two thresholds turn those
   into a decision.
4. **The router picks the cheapest available model** that is at least as capable as the chosen tier, with
   the other eligible models as fallbacks.

## Speed

Measured with the app's built-in benchmark on an **iPhone 16 (iOS 27.7.1)**: tokenizer plus Core ML model,
100 decisions on CPU + Neural Engine.

| Median | p90 | Fastest | Model load |
|---|---|---|---|
| 2.1 ms | 3.5 ms | 1.1 ms | 4.7 s (first time) |

The first decision after launch is slower (about 0.1 s) while the Neural Engine warms up. This is one
phone in one session, so expect older iPhones to be slower. The Simulator uses your Mac's CPU, so its
timings don't reflect a phone.

## Run it

**You need:** a Mac with Xcode 16 or later, and an iPhone on iOS 17+ or the Simulator.

1. **Get the model** (once, about 23 MB). From the repo folder:

   ```bash
   ./scripts/download_model.sh
   ```

   This puts `PromptRouterInt8.mlpackage`, `router_config.json` and `vocab.txt` into `RouterDemo/Model/`.
   If you commit them, the project builds without this step from then on.

2. **Open** `RouterDemo.xcodeproj` in Xcode.

3. Select the **RouterDemo** target → **Signing & Capabilities** → choose your **Team**. A free Apple ID
   works for your own phone. If Xcode complains about the bundle identifier, change
   `com.example.PromptRouterDemo` to something unique.

4. Pick your iPhone or a simulator and press **Run** (⌘R). The first time on a phone, turn on
   **Developer Mode** (Settings → Privacy & Security) and trust your certificate
   (Settings → General → VPN & Device Management).

## Things to try

- **Chat:** type anything, or tap an example chip.
- **Up-to-date rule:** ask "What happened in the stock market today and why?". It goes to frontier,
  and the card gives the reason: *needs up-to-date information*.
- **Privacy rule:** include a card number or email address in a prompt. Frontier is removed, and the card
  shows *Personal data found, so frontier is excluded*.
- **Device context:** tap the **sliders icon** (top right) and switch off *Online*, *PCC available* or
  *Frontier models allowed*, then send a prompt again.
- **Benchmark:** in the same screen, run 100 decisions and compare *CPU + Neural Engine*, *CPU only*
  and *All units*. Use a real iPhone for meaningful numbers.
- **Feedback (optional):** to show Right/Wrong buttons like the web demo, set `FeedbackConfig.url` and
  `FeedbackConfig.key` in `RouterEngine.swift` to the same Google Apps Script values as the web demo.
  Rated prompts are saved, so don't type anything confidential, personal or from a customer.

## Project layout

```
RouterDemo.xcodeproj
RouterDemo/
  RouterDemoApp.swift              app entry point
  ContentView.swift                chat screen and result cards
  SettingsView.swift               device context toggles, benchmark, tester name
  RouterEngine.swift               loads the model, runs the router, sends feedback
  Router/
    RouterClassifier.swift         loads the Core ML model and runs it
    WordPieceTokenizer.swift       BERT tokenizer (matches Hugging Face's on 6,786 test strings)
    PromptRouter.swift             rules + classifier + routing decision
    RouterConfig.swift             policy, thresholds and device context
    Route.swift                    tiers and route results
    SensitiveDataDetector.swift    email, phone, card (Luhn), IBAN, SSN, secrets
    LiveKnowledgeDetector.swift    the up-to-date-information rule
    FoundationModelsRouting.swift  answering with Apple's models (iOS 27 SDK only; skipped otherwise)
  Model/                           PromptRouterInt8.mlpackage, router_config.json, vocab.txt
scripts/download_model.sh          fetches the model from Hugging Face
```

The project uses Xcode's synchronized folders, so any file you add under `RouterDemo/` is picked up
automatically. Xcode compiles the `.mlpackage` into the app.

## Use your own model

```bash
./scripts/download_model.sh your-hf-username/your-router-repo
```

## Limitations

- **What the scores mean:** the classifier learned how *difficult* prompts look to an open LLM
  (Qwen3-4B), not how well each tier actually answers them. Treat its decisions as a demo, not a
  production policy.
- **Language:** English only.
- **Rules:** the privacy and up-to-date rules are pattern-based. They catch card numbers and "today's gold
  rate", but not personal details written in plain words, and some news phrasings will slip past.
- **Testing:** so far the app has been tested on one iPhone 16 and in the Simulator. The Foundation Models
  layer that actually sends prompts to each tier hasn't been tested yet.

## Related

- Model card: [sreejithsriosllm/prompt-router-minilm](https://huggingface.co/sreejithsriosllm/prompt-router-minilm)
- Web demo: [prompt-router-demo](https://huggingface.co/spaces/sreejithsriosllm/prompt-router-demo)
- Labelled dataset: [sreejithsriosllm/prompt-router-labels](https://huggingface.co/datasets/sreejithsriosllm/prompt-router-labels)

## Licence

The model is Apache 2.0, based on
[sentence-transformers/all-MiniLM-L6-v2](https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2)
(Apache 2.0). Add a licence of your choice for this code before publishing.
