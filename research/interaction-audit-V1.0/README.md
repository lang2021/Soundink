# Manuscript interaction probes V1.0

The [official audit report](../../docs/Interaction-Audit-V1.0.en.md) defines scope, baseline, findings, evidence validity and replay instructions. The XCTest harness records observations. check_results.py fails the replay when defect observations differ from their expected values.

Run ./research/interaction-audit-V1.0/run.sh from the repository root. It temporarily installs the XCTest source, builds frontend resources and runs the isolated clipboard probes. Normal clipboard representations are restored afterward. Results are written under .build/interaction-audit. The baseline returns status 1 for confirmed defects.

keyboard.swift, rightclick.swift and source-repeat.swift accept a preview process ID and an absolute output JSON path. They require an accessible, distinct preview application with the synthetic keyboard.md fixture in an isolated notes directory. They activate that preview and send targeted native events. Run them sequentially with other clipboard tests. The archived snapshots contain synthetic data.

These are local audit tools. Promote individual defect assertions into regular tests as repairs are implemented. The report identifies blocked probes and pending scenarios.

V0.18.13 promotes the four findings into ClipboardTests in the normal UI gate. The current replay returns status 0 for those findings. The original evidence snapshots retain the failing baseline. after-V0.18.13 snapshots record repair verification. keyboard-repair.swift adds native URL-input clipboard and undo checks to the native preview script.
