# Prompt Router: iOS demo

An iPhone app that runs the [prompt router model](https://huggingface.co/sreejithsriosllm/prompt-router-minilm)
with Core ML, entirely on the device. It works like the
[web demo](https://huggingface.co/spaces/sreejithsriosllm/prompt-router-demo): type a message (or tap an
example), and the app shows where the router would send it (on-device, Private Cloud Compute, or a frontier
model), with the probability for each tier, the reason, and how long the decision took on the phone.

It routes only. It doesn't generate answers.

## Run it

1. **Get the model** (once, about 23 MB). From the repo folder:

   ```bash
   ./scripts/download_model.sh
   ```

   This puts `PromptRouterInt8.mlpackage`, `router_config.json` and `vocab.txt` into `RouterDemo/Model/`.
   Commit them, and the repo builds without this step from then on.

2. **Open** `RouterDemo.xcodeproj` in Xcode 16 or later.

3. Select the **RouterDemo** target → **Signing & Capabilities** → choose your **Team** (a free Apple ID works
   for your own phone). If Xcode complains about the bundle identifier, change `com.example.PromptRouterDemo` to
   something unique.

4. Pick your iPhone (iOS 17+) or a simulator, and press **Run** (⌘R). The first time on a phone, turn on
   **Developer Mode** (Settings → Privacy & Security) and trust your certificate (Settings → General → VPN &
   Device Management).

## What you can try

- **Chat:** type anything, or tap an example chip above the keyboard.
- **Rules in action:** tap the sliders icon and switch off *Online*, *PCC available* or *Frontier models allowed*,
  then send a prompt again. The rules remove those tiers before the classifier decides. A prompt containing a card
  number, email or phone number never goes to frontier.
- **Speed test:** in the same screen, run the benchmark (100 decisions) and compare *CPU + Neural Engine*,
  *CPU only* and *All units*. Use a real iPhone for meaningful numbers.
- **Feedback (optional):** to get the web demo's Right/Wrong buttons, set `FeedbackConfig.url` and
  `FeedbackConfig.key` in `RouterEngine.swift` to the same Google Apps Script values as the web demo.

## Project layout

```
RouterDemo.xcodeproj
RouterDemo/
  RouterDemoApp.swift        app entry point
  ContentView.swift          chat screen and result cards
  SettingsView.swift         device context toggles, benchmark, feedback name
  RouterEngine.swift         loads the model, runs the router, sends feedback
  Router/                    the router itself
    RouterClassifier.swift     loads the Core ML model and runs it
    WordPieceTokenizer.swift   BERT tokenizer (matches Hugging Face's on 6,786 test strings)
    PromptRouter.swift         eligibility rules + classifier + routing decision
    SensitiveDataDetector.swift  email, phone, card (Luhn), IBAN, SSN, secrets
    FoundationModelsRouting.swift  answering with Apple's models (iOS 27 SDK only; skipped otherwise)
  Model/                     PromptRouterInt8.mlpackage, router_config.json, vocab.txt
scripts/download_model.sh    fetches the model from Hugging Face
```

The project uses Xcode's synchronized folders, so any file you add under `RouterDemo/` is picked up
automatically. Xcode compiles the `.mlpackage` into the app.

## Use your own model

```bash
./scripts/download_model.sh your-hf-username/your-router-repo
```

## Status

First version, not yet built in CI. If Xcode reports an error, please open an issue with the message.

The router is phase one: it learned how *difficult* prompts look to an open LLM, not measured answer quality from
each tier, so treat its decisions as a demo rather than a production policy.

## Licence

The model is Apache 2.0, based on
[sentence-transformers/all-MiniLM-L6-v2](https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2) (Apache 2.0).
Add a licence of your choice for this code before publishing.
