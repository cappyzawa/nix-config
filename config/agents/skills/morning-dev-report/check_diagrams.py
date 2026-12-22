import re
import sys
from html.parser import HTMLParser
from pathlib import Path

TEMPLATE = Path(__file__).with_name("template.html")


class ReportCheck(HTMLParser):
    def __init__(self):
        super().__init__()
        self.article = 0
        self.figure = 0
        self.in_svg = False
        self.has_shape = False
        self.in_footer = False
        self.has_footer_text = False
        self.errors = []

    def handle_starttag(self, tag, attrs):
        if tag == "article":
            self.article += 1
            self.figure = 0
        elif tag == "figure":
            self.figure += 1
            self.has_shape = False
        elif tag == "footer":
            self.in_footer = True
        elif tag == "svg":
            self.in_svg = True
        elif self.in_svg and tag in {
            "path", "rect", "line", "circle", "ellipse", "polyline", "polygon"
        }:
            self.has_shape = True

    def handle_data(self, data):
        if self.in_footer and data.strip():
            self.has_footer_text = True

    def handle_endtag(self, tag):
        if tag == "svg":
            self.in_svg = False
        elif tag == "footer":
            self.in_footer = False
        elif tag == "figure" and not self.has_shape:
            self.errors.append(f"記事{self.article}の図{self.figure}にSVGの図形がありません")
        elif tag == "article" and not self.figure:
            self.errors.append(f"記事{self.article}に図がありません")


def unfilled_placeholders(report, template):
    placeholders = dict.fromkeys(re.findall(r"\{\{.+?\}\}", template))
    return [p for p in placeholders if p in report]


if __name__ == "__main__":
    report = Path(sys.argv[1]).read_text(encoding="utf-8")
    check = ReportCheck()
    check.feed(report)
    check.close()
    errors = check.errors + [
        f"{p} が置き換えられていません"
        for p in unfilled_placeholders(report, TEMPLATE.read_text(encoding="utf-8"))
    ]
    if not check.has_footer_text:
        errors.append("調査欄（footer）がないか、空です")
    if errors:
        sys.exit("\n".join(errors))
    print(f"検査した記事数: {check.article}")
