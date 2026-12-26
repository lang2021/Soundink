import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys

app = sys.argv[1]
root = Path(os.environ["SOUNDCANVAS_DIR"])
entry = root / "mixed"

def run(*args, fails=False, **env):
    result = subprocess.run([app, *args], env=os.environ | env, capture_output=True, text=True)
    if bool(result.returncode) != fails:
        raise RuntimeError(f"{args}: {result.stderr}")
    return result.stdout

with (entry / "audio.wav").open("rb") as file:
    fcntl.flock(file, fcntl.LOCK_EX)
    assert json.loads(run("list")) == []
    run("transcribe", "mixed", fails=True)

run("transcribe", "mixed", fails=True, SOUNDCANVAS_MODEL="/missing")
assert (entry / "audio.wav").exists()
assert not (entry / "original.md").exists()
run("transcribe", "mixed")
assert json.loads(run("list"))[0]["status"] == "transcribed"
raw = run("read", "mixed", "--raw")
assert raw.startswith("# 2026年12月26日 星期六 14:00:00\n\n")
assert "hello, how are you" in raw.lower() and "工作" in raw and "你在" in raw
assert all(word not in raw for word in ("点赞", "订阅", "明镜", "你好", "怎么样"))
run("correct", "mixed", fails=True, SOUNDCANVAS_CODEX="/usr/bin/false")
run("transcribe", "mixed", fails=True)
run("read", "../mixed", fails=True)
assert raw == run("read", "mixed")
(entry / "corrected.md").write_text("校对稿\n")
assert run("read", "mixed") == "校对稿\n"
assert run("read", "mixed", "--raw") == raw
print("CLI regression checks passed")
