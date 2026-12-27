# Local review in Soundink V0.17.0

[Chinese review draft](Local-Proofreading.md)

## Setup

On the deployment Mac, use uv and Python 3.12 on Apple silicon. Run `./script/install_refiner.sh /path/to/snapshot` with the Aye10032/Qwen3-ASR-Refiner-0.6B snapshot. Without a path the script uses the hf CLI to fetch the pinned revision. Setup may download dependencies. It checks the weight and tokenizer hashes. The model and runtime live in `~/Library/Application Support/Soundink/Refiner`. The ZIP contains the helper only. Review uses local MLX with offline loading. The separate legacy CLI command `soundcanvas correct` still uses Codex.

## Feature map

| Entry | Behavior and verification |
| --- | --- |
| Settings → Personal glossary | Check readiness, search, add, edit, disable, delete and import or export a JSON array. Each entry has a term and optional aliases, context, avoid and enabled fields. Import skips identical rows and rejects conflicting batches. Export omits correction history. |
| Selected text → Add to glossary | Select up to 80 characters on one line in the rich or source editor. Supply the preferred spelling or protect the selection as written. Existing terms reopen for editing. Any matching exclusion overrides a required context match in the same processing segment. |
| Finish a recording | With automatic review enabled by default, save first and check only text after the latest recording reference. A failure or cancellation leaves the transcript available. Switching notes or editing invalidates pending results. |
| Note toolbar → Local review | Review eligible Chinese text throughout the note. Inspect each original and suggestion, select passages and apply. Nothing is selected initially. A changed draft or disk version prevents stale writes. Use History to restore. |
| Personal glossary → Corrections | By default the last 100 accepted passage pairs are stored in the local glossary.json. Search, delete, clear, disable future logging or review a draft term before saving. Clearing records leaves note revisions intact. Ordinary typing does not train the model. |

## PROOF-01 · First occurrence on 2026-12-27

An isolated diff for 工作术 → 工作树 yielded 术 → 树. Stripping common text discarded the word boundary. Keep context in the editable draft and require explicit saving. Apply aliases before generation. Reject model changes to recognized terms, numbers, Latin words or tracked negations, repeated output, truncation and large length changes. Fall back to the glossary result or the original. These checks cannot guarantee meaning. The helper skips recognized Markdown structures, including fenced code, links, tables and headings, and splits long lines into segments of up to 300 characters.

Run `python3 -B Tests/refiner_test.py` for guard cases. Run the refiner quality group with SOUNDINK_TEST_REFINER set to the absolute helper path on the deployment Mac. LocalProofTests covers the draft, real inference, exact offsets, conflict rejection, revision and retention. ReadingTests covers the selection and settings bridge. Use synthetic notes for verification.
