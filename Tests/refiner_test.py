import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Refiner"))
from refine import Glossary, paragraphs, process

WORDS = [dict(term="River 姐", aliases=["Rover姐"], context=["网名"], avoid=["地名"]),
         dict(term="工作树", aliases=["工作术"], context=["Git"], avoid=["时间管理"])]


class RefinerTests(unittest.TestCase):
    def test_context_and_avoid(self):
        g = Glossary(WORDS)
        self.assertEqual(g.prepare("网名叫Rover姐"), "网名叫River 姐")
        for source in ["地名或网名叫Rover姐", "时间管理工作术和Git", "工作术", "Rover姐", "myGit工作术"]:
            self.assertEqual(g.prepare(source), source)
        self.assertEqual(Glossary([]).prepare("Git工作术"), "Git工作术")

    def test_reject_and_revert(self):
        for output in ["River。姐姐", "", "特别"*208, "网名叫River 姐 200", "网名不是River 姐", "网名叫River 姐\n下一段"]:
            r = process(dict(text="网名叫Rover姐", start=0, words=WORDS), lambda _: (output, True))
            self.assertEqual(r["blocked"], 1)
            self.assertEqual(r["items"][0]["suggestion"], "网名叫River 姐")
        self.assertEqual(Glossary([]).check("预算120", "预算1200", True), "number")
        self.assertEqual(Glossary([]).check("文本", "文本", False), "loop")
        self.assertEqual(Glossary([]).check("不是我", "是我", True), "negative")

    def test_unmatched_alias_stays_protected(self):
        self.assertEqual(Glossary(WORDS).check("高效工作术", "高效工作树", True), "term")
        self.assertEqual(Glossary(WORDS).check("方案A", "方案B", True), "latin")

    def test_unpunctuated_speech(self):
        text = "词" * 269 + "工作术" + "语音" * 180
        chunks = list(paragraphs(text, 0, Glossary(WORDS)))
        self.assertEqual("".join(value for _,value in chunks), text)
        self.assertIn("工作术", chunks[1][1])
        self.assertTrue(all(len(value) <= 300 for _,value in chunks))

    def test_skip_and_offsets(self):
        doc = "---\n名称: 记录\n---\n# 标题\n![录音](audio.wav)\n```\n代码\n```\n| 表格 |\n**粗体**\n中文网址https://a.test\n2026年1月1日 星期四 10:01:01\n  语音正文\r\n"
        self.assertEqual(list(paragraphs(doc,0)), [(doc.index("语音"), "语音正文")])
        self.assertEqual(list(paragraphs(doc,len(doc))), [])
        self.assertEqual(list(paragraphs("旧段落\n新录音文本",4)), [(4,"新录音文本")])


if __name__ == "__main__":
    unittest.main()
