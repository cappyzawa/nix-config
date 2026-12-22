import sys
from html.parser import HTMLParser
from pathlib import Path


class DiagramCheck(HTMLParser):
    def __init__(self):
        super().__init__()
        self.article = 0
        self.figure = 0
        self.in_svg = False
        self.has_shape = False
        self.errors = []

    def handle_starttag(self, tag, attrs):
        if tag == "article":
            self.article += 1
            self.figure = 0
        elif tag == "figure":
            self.figure += 1
            self.has_shape = False
        elif tag == "svg":
            self.in_svg = True
        elif self.in_svg and tag in {
            "path", "rect", "line", "circle", "ellipse", "polyline", "polygon"
        }:
            self.has_shape = True

    def handle_endtag(self, tag):
        if tag == "svg":
            self.in_svg = False
        elif tag == "figure" and not self.has_shape:
            self.errors.append(f"記事{self.article}の図{self.figure}にSVGの図形がありません")
        elif tag == "article" and not self.figure:
            self.errors.append(f"記事{self.article}に図がありません")


if __name__ == "__main__":
    check = DiagramCheck()
    check.feed(Path(sys.argv[1]).read_text(encoding="utf-8"))
    check.close()
    if check.errors:
        sys.exit("\n".join(check.errors))
    print(f"検査した記事数: {check.article}")
