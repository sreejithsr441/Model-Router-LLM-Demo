#!/usr/bin/env bash
# Downloads the int8 Core ML router model, its config and vocabulary from Hugging Face
# into RouterDemo/Model (part of the app). Usage: ./scripts/download_model.sh [hf-user/repo]
set -euo pipefail

REPO="${1:-sreejithsriosllm/prompt-router-minilm}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/RouterDemo/Model"
BASE="${HF_ENDPOINT:-https://huggingface.co}/$REPO/resolve/main"
PKG="PromptRouterInt8.mlpackage"

echo "Downloading $REPO into $DEST"
mkdir -p "$DEST/$PKG/Data/com.apple.CoreML/weights"

for f in router_config.json vocab.txt; do
  curl -fL --progress-bar "$BASE/$f" -o "$DEST/$f"
done
for f in Manifest.json Data/com.apple.CoreML/model.mlmodel Data/com.apple.CoreML/weights/weight.bin; do
  curl -fL --progress-bar "$BASE/coreml/$PKG/$f" -o "$DEST/$PKG/$f"
done

echo "Done:"
du -sh "$DEST/$PKG" "$DEST/router_config.json" "$DEST/vocab.txt"
