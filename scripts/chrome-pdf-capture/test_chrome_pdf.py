"""Tests for chrome_pdf.py's record and check steps (no network, no AWS).

    python3 -m unittest discover -s scripts/chrome-pdf-capture -p 'test_*.py'
"""
from __future__ import annotations

import importlib.util
import shutil
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("chrome_pdf", HERE / "chrome_pdf.py")
chrome_pdf = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chrome_pdf)

ITEM = """---
published: true
category: "Press Coverage"
title: "Biden Administration Seeks Info On AI Algorithms"
sort_date: "2023-10-30"
article_url: "https://example.com/a"
---
"""


class Args:
    def __init__(self, **kw: object) -> None:
        self.__dict__.update(kw)


class RecordTest(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp())
        (self.tmp / "_media").mkdir()
        self.item = self.tmp / "_media" / "an-item.md"
        self.item.write_text(ITEM, encoding="utf-8")
        self.saved = chrome_pdf.MEDIA
        chrome_pdf.MEDIA = self.tmp / "_media"

    def tearDown(self) -> None:
        chrome_pdf.MEDIA = self.saved
        shutil.rmtree(self.tmp)

    def test_adds_exactly_the_two_keys(self) -> None:
        chrome_pdf.cmd_record(Args(slug="an-item", object="an-item-20261230.pdf"))
        data, body = chrome_pdf.front_matter(self.item)
        self.assertEqual(data["pdf_archive_file"], "an-item-20261230.pdf")
        self.assertIs(data["pdf_public"], False)
        self.assertEqual(body, "")
        self.assertEqual(len(data), 7)

    def test_refuses_a_second_time_and_a_foreign_name(self) -> None:
        with self.assertRaises(chrome_pdf.Refused):
            chrome_pdf.cmd_record(Args(slug="an-item", object="../other.pdf"))
        chrome_pdf.cmd_record(Args(slug="an-item", object="an-item.pdf"))
        with self.assertRaises(chrome_pdf.Refused):
            chrome_pdf.cmd_record(Args(slug="an-item", object="an-item.pdf"))

    def test_refuses_an_unknown_or_unsafe_slug(self) -> None:
        for slug in ("nope", "../_config", "An-Item"):
            with self.assertRaises(chrome_pdf.Refused):
                chrome_pdf.slug_arg(slug)


class CheckTest(unittest.TestCase):
    def test_refuses_a_file_that_is_not_a_pdf(self) -> None:
        tmp = Path(tempfile.mkdtemp())
        saved = chrome_pdf.WORK
        try:
            chrome_pdf.WORK = tmp
            (tmp / "2023-bioworld-ai-algorithms.pdf").write_bytes(b"<html>blocked</html>")
            with self.assertRaises(chrome_pdf.Refused):
                chrome_pdf.cmd_check(Args(slug="2023-bioworld-ai-algorithms"))
        finally:
            chrome_pdf.WORK = saved
            shutil.rmtree(tmp)


if __name__ == "__main__":
    unittest.main()
