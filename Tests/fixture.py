from pathlib import Path
import math
import struct
import subprocess
import sys
import wave

root = Path(sys.argv[1])
root.mkdir(parents=True, exist_ok=True)


def speak(voice, text, name):
    aiff = root / (name + ".aiff")
    wav = root / (name + ".wav")
    subprocess.run(["say", "-v", voice, "-r", "150", "-o", aiff, text], check=True)
    subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1", aiff, wav], check=True)
    with wave.open(str(wav)) as f:
        return f.readframes(f.getnframes())


en = speak("Samantha", "Hello, how are you?", "english")
short = speak("Tingting", "你在干什么？", "short")
zh = speak("Tingting", '今天是星期六。我想记录一下今天的工作。上午完成了语音日记的测试，下午准备去散步。', 'chinese')
quiet = b"".join(struct.pack("<h", int(12 * math.sin(i * 0.134))) for i in range(16000))
with wave.open(str(root / "audio.wav"), "wb") as f:
    f.setparams((1, 2, 16000, 0, "NONE", ""))
    f.writeframes(en + quiet * 2 + short + quiet * 2 + zh + quiet * 4)
(root / "started").write_text('2026年12月26日 星期六 14:00:00')
