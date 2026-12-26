#!/bin/bash
set -euo pipefail
model="${SOUNDCANVAS_VAD:-$HOME/.cache/whisper-cpp/ggml-silero-v6.2.0.bin}"
digest=2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987
if [[ ! -f "$model" ]]; then
    mkdir -p "$(dirname "$model")"
    temporary="$(mktemp "$model.XXXXXX")"
    trap 'rm -f "$temporary"' EXIT
    curl -fsSL --retry 2 https://huggingface.co/ggml-org/whisper-vad/resolve/9ffd54a1e1ee413ddf265af9913beaf518d1639b/ggml-silero-v6.2.0.bin -o "$temporary"
    echo "$digest  $temporary" | shasum -a 256 -c -
    mv "$temporary" "$model"
fi
echo "$digest  $model" | shasum -a 256 -c -
