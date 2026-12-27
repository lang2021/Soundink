"""Offline Soundink helper. One JSON request on stdin, no file or network output."""
import json
import os
import re
import sys
from pathlib import Path

os.environ.update(HF_HUB_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1", DO_NOT_TRACK="1")


def literal(text):
    start = r"(?<![A-Za-z0-9_])" if re.match("[A-Za-z0-9_]", text) else ""
    end = r"(?![A-Za-z0-9_])" if re.search("[A-Za-z0-9_]$", text) else ""
    return start + re.escape(text).replace(r"\ ", r"[ \t]+") + end


def norm(text):
    return " ".join(text.casefold().split())


def pattern(terms):
    if not terms:
        return re.compile("(?!)")
    return re.compile("|".join(literal(t) for t in sorted(terms, key=len, reverse=True)), re.I)


class Glossary:
    def __init__(self, words):
        self.rows = {norm(x): row for row in words for x in row["aliases"] if x}
        self.terms = [w["term"] for w in words]
        self.matcher = pattern(list(self.rows) + self.terms)
        self.protected = self.matcher

    def prepare(self, text):
        def replace(match):
            item = self.rows.get(norm(match[0]))
            if not item:
                return match[0]
            def found(key):
                return any(re.search(literal(word), text, re.I) for word in item.get(key, []))
            if found("avoid") or item.get("context") and not found("context"):
                return match[0]
            return item["term"]
        return self.matcher.sub(replace, text)

    def check(self, text, result, stopped):
        if not result or not stopped or re.search(r"(.{1,12}?)\1{7,}", re.sub(r"\s", "", result)):
            return "loop"
        if self.protected.findall(text) != self.protected.findall(result):
            return "term"
        for regex, flag in [(r"\d+(?:[.:/-]\d+)*", "number"), (r"[A-Za-z]+", "latin"),
                            (r"不|没|未|别|否|无|非|禁止|不能|不要", "negative")]:
            if re.findall(regex, text) != re.findall(regex, result):
                return flag
        if unsafe(result) or len(result) < len(text)*0.55 or len(result) > len(text)*1.6+10:
            return "structure"
        return ""


def unsafe(line):
    return (not line.strip() or line.startswith(("    ", "\t")) or
            bool(re.search(r"^\s*(?:[#>+*-]|\d+[.)、]\s|---)|[\r\n\x60~<>|*_$#\[\]{}\\]|://|@|/|==", line)))


def paragraphs(text, start, glossary=None):
    # Keep all line endings and offsets. Exclude Markdown structures and metadata.
    fence = None
    front = text.startswith(("---\n", "---\r\n"))
    offset = 0
    for n, raw in enumerate(text.splitlines(keepends=True)):
        line = raw.rstrip("\n\r")
        pos = offset
        offset += len(raw)
        if front:
            if n and line.strip() in ("---", "..."):
                front = False
            continue
        marker = re.match(r"^\s*(`{3,}|~{3,})", line)
        if marker:
            if not fence:
                fence = marker[1]
            elif marker[1].startswith(fence) and not line[marker.end():].strip():
                fence = None
            continue
        if fence or pos < start or unsafe(line) or not re.search(r"[\u3400-\u9fff]", line):
            continue
        if re.match(r"^\s*\d{4}年\d+月\d+日.*\d+:\d+", line):
            continue
        value = line.strip()
        pos += len(line) - len(line.lstrip())
        while value:
            cut = len(value)
            if cut > 300:
                cut = max((j+1 for j,c in enumerate(value[:300]) if c in "。！？；，" and j >= 80), default=0)
                if not cut:
                    # Raw speech may have no punctuation. Prefer a clause boundary.
                    cuts = [m.start() for m in re.finditer("然后|所以|但是|不过|其实|因为|接下来|另外", value[:300])]
                    cut = max((i for i in cuts if i >= 160), default=270)
                if glossary:
                    for match in glossary.matcher.finditer(value[:380]):
                        if match.start() < cut < match.end():
                            cut = match.start()
                while cut and re.match(r"[A-Za-z0-9]", value[cut-1]) and re.match(r"[A-Za-z0-9]", value[cut]):
                    cut -= 1
                if not cut:
                    break
            yield pos, value[:cut]
            pos += cut
            value = value[cut:]


def engine(path):
    from mlx_lm import load, stream_generate
    from mlx_lm.sample_utils import make_sampler
    model, tok = load(str(path))
    tok.add_eos_token(151643)

    def generate(line):
        messages = [{"role":"system","content":"将中文口语转写改写为正式、自然的书面语。保持原意，不添加原文没有的信息，只输出改写后的文本。"},
                    {"role":"user","content":line}]
        prompt = tok.apply_chat_template(messages, tokenize=False, add_generation_prompt=True, enable_thinking=False)
        tokens = []
        for part in stream_generate(model, tok, prompt, max_tokens=256, sampler=make_sampler(temp=0)):
            tokens.append(part.text)
        return "".join(tokens).strip(), part.finish_reason == "stop"
    return generate


def process(data, generate):
    glossary = Glossary(data["words"])
    results = []
    blocked = 0
    for pos, source in paragraphs(data["text"], data["start"], glossary):
        text = glossary.prepare(source)
        if unsafe(text):
            blocked += 1
            continue
        attempt, stop = generate(text)
        reason = glossary.check(text, attempt, stop)
        if reason:
            blocked += 1
        output = text if reason else attempt
        if output != source:
            results.append(dict(offset=pos, original=source, suggestion=output, reason=reason))
    return dict(items=results, blocked=blocked)


if __name__ == "__main__":
    request = json.load(sys.stdin)
    generate = engine(Path(sys.argv[1]))
    print(json.dumps(process(request, generate), ensure_ascii=False))
