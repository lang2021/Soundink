#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
root="$HOME/Library/Application Support/Soundink/Refiner"
mkdir -p "$root"
if [[ -z "${1:-}" ]]; then
    hf download Aye10032/Qwen3-ASR-Refiner-0.6B --revision 3b4a6024ed676f7acb1aa078754b312c3a116b8e --local-dir "$root/model"
else
    mkdir -p "$root/model"
    for file in model.safetensors tokenizer.json tokenizer_config.json config.json generation_config.json chat_template.jinja README.md; do
        if [[ ! -f "$root/model/$file" ]]; then cp -c "$1/$file" "$root/model/$file" || cp "$1/$file" "$root/model/$file"; fi
    done
fi
(cd "$root/model" && shasum -a 256 -c <<'HASH'
c9fe1de53ccfad9c640287ddab58cdd0daaeee66367f79a37aa83aaa29fabf1c  model.safetensors
be75606093db2094d7cd20f3c2f385c212750648bd6ea4fb2bf507a6a4c55506  tokenizer.json
HASH
)
if [[ ! -x "$root/runtime/bin/python" ]]; then uv venv --python 3.12 "$root/runtime"; fi
uv pip install --python "$root/runtime/bin/python" -r Refiner/requirements.txt
"$root/runtime/bin/python" -I -c "import mlx_lm"
