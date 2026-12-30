#!/usr/bin/env python3
"""Build the Matrix Book GitHub Pages site from MATRIX_BOOK.md.

Stdlib only, matching the repository's tool convention. The converter
covers the Markdown subset the repository books use: ATX headings,
paragraphs, fenced code blocks, pipe tables, flat lists, blockquotes,
horizontal rules, and inline code/bold/italic/links/images.

Link policy:

- local Markdown/other links  -> GitHub blob URLs on the default branch
- local images (svg/png/...)  -> copied into <out>/assets/... and
  referenced relatively, so the site is self-contained
- external links and pure #anchors are left untouched

Heading ids use the same slug algorithm as tools/verification/
check_links.py, so in-page anchors match the Markdown links.

Usage:
    python3 tools/publish/build_book.py --out build/site
"""

from __future__ import annotations

import argparse
import html
import re
import shutil
import sys
from pathlib import Path

REPO_DEFAULT = "ZiluTian/Matrix"
BRANCH_DEFAULT = "main"

IMAGE_SUFFIXES = {".svg", ".png", ".jpg", ".jpeg", ".gif", ".webp"}

FENCE = re.compile(r"^```[^\n]*$")
HEADING = re.compile(r"^(#{1,6})\s+(.+?)\s*#*\s*$")
RULE = re.compile(r"^\s*(-{3,}|\*{3,})\s*$")
LIST_ITEM = re.compile(r"^(\s*)([-*]|\d+[.)])\s+(.*)$")
TABLE_ROW = re.compile(r"^\s*\|.*\|\s*$")
TABLE_SEP = re.compile(r"^\s*\|[\s:|-]+\|\s*$")
CODE_SPAN = re.compile(r"`[^`\n]+`")
IMAGE = re.compile(r"!\[([^\]]*)\]\(\s*<?([^)\s>]+)>?(?:\s+[^)]*)?\s*\)")
LINK = re.compile(r"\[([^\]]+)\]\(\s*<?([^)\s>]+)>?(?:\s+[^)]*)?\s*\)")


def slug(text: str) -> str:
    """Same slug algorithm as tools/verification/check_links.py."""
    text = text.strip().lower()
    text = re.sub(r"[^\w\- ]", "", text)
    return text.replace(" ", "-")


class SiteBuilder:
    def __init__(self, root: Path, out: Path, repo: str, branch: str) -> None:
        self.root = root
        self.out = out
        self.blob_base = f"https://github.com/{repo}/blob/{branch}"
        self.copied: set[Path] = set()
        self.images = 0
        self.blob_links = 0

    # -- inline ---------------------------------------------------------

    def inline(self, text: str, source: Path) -> str:
        text = html.escape(text, quote=False)
        codes: list[str] = []

        def stash(match: re.Match) -> str:
            codes.append(match.group(0)[1:-1])
            return f"\x00{len(codes) - 1}\x00"

        text = CODE_SPAN.sub(stash, text)

        def image(match: re.Match) -> str:
            alt, target = match.group(1), match.group(2)
            return f"<img src=\"{self.rewrite_asset(target, source)}\" alt=\"{alt}\">"

        def link(match: re.Match) -> str:
            label, target = match.group(1), match.group(2)
            return f"<a href=\"{self.rewrite_link(target, source)}\">{label}</a>"

        text = IMAGE.sub(image, text)
        text = LINK.sub(link, text)
        text = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", text)
        text = re.sub(r"\*([^*\n]+)\*", r"<em>\1</em>", text)

        def restore(match: re.Match) -> str:
            return f"<code>{codes[int(match.group(1))]}</code>"

        return re.sub(r"\x00(\d+)\x00", restore, text)

    def rewrite_link(self, target: str, source: Path) -> str:
        if target.startswith(("http://", "https://", "mailto:", "tel:")):
            return target
        if target.startswith("#"):
            return target
        path, _, anchor = target.partition("#")
        if not path:
            return target
        resolved = (source.parent / path).resolve()
        try:
            relative = resolved.relative_to(self.root)
        except ValueError:
            return target  # outside the repository: leave untouched
        suffix = resolved.suffix.lower()
        if suffix in IMAGE_SUFFIXES:
            return self.asset_url(relative)
        self.blob_links += 1
        url = f"{self.blob_base}/{relative.as_posix()}"
        return f"{url}#{anchor}" if anchor else url

    def rewrite_asset(self, target: str, source: Path) -> str:
        if target.startswith(("http://", "https://", "data:")):
            return target
        path, _, _ = target.partition("#")
        resolved = (source.parent / path).resolve()
        try:
            relative = resolved.relative_to(self.root)
        except ValueError:
            return target
        return self.asset_url(relative)

    def asset_url(self, relative: Path) -> str:
        destination = self.out / "assets" / relative
        if not destination.exists():
            source = self.root / relative
            if not source.exists():
                raise SystemExit(f"image not found: {source}")
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, destination)
            self.copied.add(destination)
            self.images += 1
        return f"assets/{relative.as_posix()}"

    # -- blocks ----------------------------------------------------------

    def blocks(self, lines: list[str], source: Path) -> str:
        out: list[str] = []
        i = 0
        n = len(lines)
        while i < n:
            line = lines[i]
            if not line.strip():
                i += 1
                continue
            fence = FENCE.match(line)
            if fence:
                code: list[str] = []
                i += 1
                while i < n and not FENCE.match(lines[i]):
                    code.append(lines[i])
                    i += 1
                i += 1  # closing fence
                out.append("<pre><code>" + html.escape("\n".join(code)) + "</code></pre>")
                continue
            heading = HEADING.match(line)
            if heading:
                level = len(heading.group(1))
                text = heading.group(2)
                out.append(f'<h{level} id="{slug(text)}">{self.inline(text, source)}</h{level}>')
                i += 1
                continue
            if RULE.match(line):
                out.append("<hr>")
                i += 1
                continue
            if line.lstrip().startswith(">"):
                quote: list[str] = []
                while i < n and lines[i].lstrip().startswith(">"):
                    quote.append(lines[i].lstrip()[1:].lstrip())
                    i += 1
                body = " ".join(quote).strip()
                out.append(f"<blockquote><p>{self.inline(body, source)}</p></blockquote>")
                continue
            if TABLE_ROW.match(line) and i + 1 < n and TABLE_SEP.match(lines[i + 1]):
                rows = [line]
                i += 2
                while i < n and TABLE_ROW.match(lines[i]):
                    rows.append(lines[i])
                    i += 1
                out.append(self.table(rows, source))
                continue
            item = LIST_ITEM.match(line)
            if item and not item.group(1):
                ordered = item.group(2)[0].isdigit()
                tag = "ol" if ordered else "ul"
                items: list[str] = []
                while i < n:
                    current = LIST_ITEM.match(lines[i])
                    if not current or current.group(1):
                        break
                    items.append(f"<li>{self.inline(current.group(3), source)}</li>")
                    i += 1
                out.append(f"<{tag}>" + "".join(items) + f"</{tag}>")
                continue
            paragraph: list[str] = []
            while i < n and lines[i].strip() and not any(
                marker(lines[i]) for marker in (FENCE.match, HEADING.match, RULE.match,
                                                 LIST_ITEM.match, TABLE_ROW.match)
            ) and not lines[i].lstrip().startswith(">"):
                paragraph.append(lines[i].strip())
                i += 1
            out.append(f"<p>{self.inline(' '.join(paragraph), source)}</p>")
        return "\n".join(out)

    def table(self, rows: list[str], source: Path) -> str:
        def cells(row: str) -> list[str]:
            return [cell.strip() for cell in row.strip().strip("|").split("|")]

        header = cells(rows[0])
        out = ["<table>", "<thead><tr>"]
        out += [f"<th>{self.inline(cell, source)}</th>" for cell in header]
        out.append("</tr></thead><tbody>")
        for row in rows[1:]:
            out.append("<tr>")
            out += [f"<td>{self.inline(cell, source)}</td>" for cell in cells(row)]
            out.append("</tr>")
        out.append("</tbody></table>")
        return "".join(out)

    # -- pages -----------------------------------------------------------

    def build(self, book: Path) -> None:
        text = book.read_text(encoding="utf-8")
        body = self.blocks(text.splitlines(), book)
        shutil.copyfile(Path(__file__).with_name("author.html"), self.out / "author.html")
        body = body.replace("</h1>", '</h1><a rel="author" href="/Matrix/author.html" style="display:inline-flex;align-items:center;gap:10px;margin:8px 0 16px;font:600 15px/1.4 system-ui;letter-spacing:0;text-transform:none;color:inherit;text-decoration:none"><span aria-hidden="true" style="display:inline-grid;place-items:center;border:1.5px solid currentColor;border-radius:7px;width:27px;height:27px;font: bold 14px/1 monospace;letter-spacing:-1px;transform:rotate(-6deg)">ZT</span>Zilu Tian</a>', 1)
        title = "The Matrix Book — bring your own chip design to life"
        page = PAGE_TEMPLATE.format(
            title=html.escape(title),
            body=body,
            repo=self.blob_base.rsplit("/blob/", 1)[0],
            css=CSS,
        )
        (self.out / "matrix-book.html").write_text(page, encoding="utf-8")
        hub = HUB_TEMPLATE.format(
            title="Matrix — The Matrix Book",
            book_url="matrix-book.html",
            repo=self.blob_base.rsplit("/blob/", 1)[0],
            beginners=f"{self.blob_base}/BEGINNERS_GUIDE.md",
            status=f"{self.blob_base}/designs/STATUS.md",
            css=CSS,
        )
        (self.out / "index.html").write_text(hub, encoding="utf-8")


PAGE_TEMPLATE = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="description" content="The Matrix Book: how to bring your own chip design to life on a laptop, and prove it works with real workloads — from a thirteen-line counter to a language model.">
<meta name="author" content="Zilu Tian">
<title>{title}</title>
<style>{css}</style>
</head>
<body>
<header class="source"><div><a href="matrix-book.html">The Matrix Book</a><a class="book-repo" href="https://github.com/ZiluTian/Matrix">github / ZiluTian/Matrix</a></div></header>
<main>
{body}
<footer>
<p>Written by <a rel="author" href="author.html">Zilu Tian</a>.</p>
<p>Built from <a href="{repo}">MATRIX_BOOK.md</a> in the
<a href="{repo}">Matrix</a> repository by
<code>tools/publish/build_book.py</code>. Local links open the
repository on GitHub; images are copied into the site.</p>
</footer>
</main>
</body>
</html>
"""

HUB_TEMPLATE = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="description" content="The Matrix Book: how to bring your own chip design to life on a laptop, and prove it works with real workloads.">
<meta name="author" content="Zilu Tian">
<title>{title}</title>
<style>{css}</style>
</head>
<body>
<header class="source"><div><a href="matrix-book.html">The Matrix Book</a><a class="book-repo" href="https://github.com/ZiluTian/Matrix">github / ZiluTian/Matrix</a></div></header>
<main class="hub">
<h1>Matrix</h1>
<a rel="author" href="/Matrix/author.html" style="display:inline-flex;align-items:center;gap:10px;margin:8px 0 16px;font:600 15px/1.4 system-ui;letter-spacing:0;text-transform:none;color:inherit;text-decoration:none"><span aria-hidden="true" style="display:inline-grid;place-items:center;border:1.5px solid currentColor;border-radius:7px;width:27px;height:27px;font: bold 14px/1 monospace;letter-spacing:-1px;transform:rotate(-6deg)">ZT</span>Zilu Tian</a>
<p class="lead"><strong>The Matrix Book</strong> — chip design is not gated.
How to turn your own chip idea into real, benchmarked silicon logic on a
laptop, climbing from a thirteen-line counter to a language model running on
a tile you designed.</p>
<ul>
<li><a href="{book_url}">Read the book</a> (published from
<code>MATRIX_BOOK.md</code>)</li>
<li><a href="{repo}">Repository on GitHub</a></li>
<li><a href="{book_url}#background-chip-design-fundamentals">Background</a> — digital logic, verification, computer architecture, and physical design</li>
<li><a href="{book_url}#environment-and-tools">Set up Matrix</a> — toolchain and runnable labs</li>
<li><a href="{beginners}">Beginner's guide</a> — signals from RTL to layout</li>
<li><a href="{status}">Verification status</a> — the evidence ledger</li>
</ul>
</main>
</body>
</html>
"""

CSS = """
html { scroll-padding-top: 76px; }
.source { position: sticky; top: 0; z-index: 5; background: #f8fafc; border-bottom: 1px solid #cbd5e1; }
.source div { display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:4px 12px; max-width:920px; margin:auto; padding:12px 1.5rem; }
.source a { font-weight:600; color:#0f172a; }
.source .book-repo { font-size:14px; font-weight:400; color:#475569; }
@media(max-width:420px){.source div>a:first-child{display:none}}
@media print { .source {position:static} }

:root { color-scheme: light; }
body { margin: 0; background: #f8fafc; color: #0f172a;
  font: 16px/1.65 system-ui, -apple-system, "Segoe UI", sans-serif; }
main { max-width: 920px; margin: 0 auto; padding: 2.5rem 1.5rem 4rem; }
h1, h2, h3, h4 { line-height: 1.25; margin: 2.2rem 0 0.9rem; }
h1 { font-size: 2rem; border-bottom: 3px solid #2563eb; padding-bottom: 0.4rem; }
h2 { font-size: 1.45rem; border-bottom: 1px solid #cbd5e1; padding-bottom: 0.3rem; }
h3 { font-size: 1.15rem; }
p, li { overflow-wrap: break-word; }
a { color: #2563eb; text-decoration: none; }
a:hover { text-decoration: underline; }
code { background: #e2e8f0; border-radius: 4px; padding: 0.1em 0.35em;
  font-size: 0.9em; font-family: ui-monospace, "Cascadia Code", Consolas, monospace; }
pre { background: #0f172a; color: #e2e8f0; border-radius: 8px;
  padding: 0.9rem 1.1rem; overflow-x: auto; line-height: 1.5; }
pre code { background: none; padding: 0; color: inherit; font-size: 0.85em; }
table { border-collapse: collapse; width: 100%; margin: 1.2rem 0;
  font-size: 0.92em; background: #fff; }
th, td { border: 1px solid #cbd5e1; padding: 0.45rem 0.65rem; text-align: left;
  vertical-align: top; }
th { background: #e2e8f0; }
tbody tr:nth-child(even) { background: #f1f5f9; }
blockquote { margin: 1.2rem 0; padding: 0.7rem 1.1rem; background: #eff6ff;
  border-left: 4px solid #2563eb; border-radius: 0 8px 8px 0; }
img { display: block; max-width: 100%; height: auto; margin: 1.4rem auto;
  background: #fff; border: 1px solid #e2e8f0; border-radius: 8px; }
hr { border: none; border-top: 1px solid #cbd5e1; margin: 2.5rem 0; }
footer { margin-top: 3rem; padding-top: 1rem; border-top: 1px solid #cbd5e1;
  color: #475569; font-size: 0.88em; }
.hub { text-align: left; }
.hub .lead { font-size: 1.1rem; }
"""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--book", type=Path, default=Path("MATRIX_BOOK.md"))
    parser.add_argument("--out", type=Path, default=Path("build/site"))
    parser.add_argument("--repo", default=REPO_DEFAULT)
    parser.add_argument("--branch", default=BRANCH_DEFAULT)
    args = parser.parse_args()

    root = Path(__file__).resolve().parents[2]
    builder = SiteBuilder(root, args.out.resolve(), args.repo, args.branch)
    builder.build(args.book)
    print(f"built {args.out}: matrix-book.html, index.html, "
          f"{builder.images} images copied, {builder.blob_links} links to GitHub")
    return 0


if __name__ == "__main__":
    sys.exit(main())
