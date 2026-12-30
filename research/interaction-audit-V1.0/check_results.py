"""Fail on observed interaction defects, keeping policy choices and blocked probes visible."""
import json
import sys
from pathlib import Path

rows = json.loads(Path(sys.argv[1]).read_text())
by_id = {row['id']: row for row in rows}
required = {
    'link-input.paste-preserves-body', 'table-whole.copy-tsv',
    'rapid-cut-paste-0ms', 'context-menu.copy',
}
if not required.issubset(by_id):
    raise SystemExit('Incomplete probe output')

policy = {'bold.copy-text', 'inline-code.copy-text'}
blocked = set()
if not by_id['context-menu.window-key']['pass']:
    blocked = {'context-menu.window-key', 'context-menu.copy'}
failures = []
for row in rows:
    if row['id'] in blocked:
        status = 'BLOCKED'
    elif row['id'] in policy and not row['pass']:
        status = 'POLICY'
    elif row['pass']:
        status = 'PASS'
    else:
        status = 'FAIL'
        failures.append(row['id'])
    print(f"{status} {row['id']}")
print(f'{len(rows)} observations, {len(failures)} defect mismatches')
raise SystemExit(bool(failures))
