#!/usr/bin/env python3
"""Split "The Book: The Ultimate Guide to Rebuilding Civilization" spreads into
single page images (for assets/source/c235x330_book.aseprite) plus quote data
for the app.

Each PDF page is a two-page spread: PDF page N holds book pages 2N-2 (left)
and 2N-1 (right). Every half is cover-fitted and center-cropped to the target
size (the book page is slightly taller than 235x330, so a sliver of top and
bottom margin is lost).

Outputs:
  --render-dir   page PNGs (bNNN.png, --page-size) for every half in range;
                 build the sprite from them with build_book_sprite.lua
  --thumb-dir    small JPEG miniatures bundled with the app (bNNN.jpg)
  --json         quote data: chapter, title, intro quote and full page text;
                 "frame" is the page's frame index in the book sprite

Requires: pip install pymupdf pillow

Example:
  python scripts/extract_book_quote_pages.py book.pdf \
      --render-dir /tmp/book_pages --thumb-dir assets/images/book_pages \
      --json assets/data/book_quotes.json
"""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

import pymupdf
from PIL import Image

THUMB_W, THUMB_H = 160, 235

MIN_QUOTE_TEXT = 120  # halves with less body text (dividers, art) get no quote
MAX_QUOTE_CHARS = 360

# Numbered parts / bullets: "3. Engine control…", "• 1.5 kg pork bones…"
LIST_ITEM_RE = re.compile(r"^(\d+\.|[IVX]+\.|•)\s")
# Leading all-caps words before a sentence: "SURGICAL INSTRUMENTS Your main…"
HEADING_PREFIX_RE = re.compile(r"^((?:[A-Z0-9][A-Z0-9’'&,\-]*\s+){1,6})(?=[A-Z][a-z])")


def book_page(pdf_page: int, side: int) -> int:
    return 2 * pdf_page - 2 + side


def render_half(page: pymupdf.Page, side: int) -> Image.Image:
    """Render one half of the spread at ~1000px wide (for downscaling)."""
    r = page.rect
    mid = r.width / 2
    clip = pymupdf.Rect(side * mid, 0, (side + 1) * mid, r.height)
    zoom = 1000 / clip.width
    pix = page.get_pixmap(matrix=pymupdf.Matrix(zoom, zoom), clip=clip, alpha=False)
    return Image.frombytes("RGB", (pix.width, pix.height), pix.samples)


def cover(im: Image.Image, width: int, height: int) -> Image.Image:
    """Scale to cover width x height, then center-crop."""
    scale = max(width / im.width, height / im.height)
    w, h = round(im.width * scale), round(im.height * scale)
    im = im.resize((w, h), Image.LANCZOS)
    left, top = (w - width) // 2, (h - height) // 2
    return im.crop((left, top, left + width, top + height))


def _clean(text: str) -> str:
    return re.sub(r"\s+", " ", text).strip()


def _nice_case(text: str) -> str:
    """Small-caps headers come out as 'fungi' / 'TEA': make them 'Fungi' / 'Tea'."""
    return text.capitalize() if text.islower() or text.isupper() else text


def extract_half(page: pymupdf.Page, side: int) -> dict:
    r = page.rect
    mid = r.width / 2
    x0 = side * mid
    clip = pymupdf.Rect(x0, 0, x0 + mid, r.height)
    data = page.get_text("dict", clip=clip)

    title_spans, header_spans, drop_caps = [], [], []
    paragraphs: list[dict] = []

    def flush(cur: dict | None) -> None:
        if cur and cur["parts"]:
            cur["text"] = _clean(" ".join(cur.pop("parts")))
            if cur["text"]:
                cur["col"] = 0 if (cur["x"] - x0) < mid * 0.45 else 1
                paragraphs.append(cur)

    for block in data["blocks"]:
        if block.get("type") != 0:
            continue
        cur = None  # current paragraph; subheading lines split it
        for line in block["lines"]:
            parts, kinds, lx, ly = [], set(), None, None
            for s in line["spans"]:
                font, size, txt = s["font"], s["size"], s["text"]
                sx, sy = s["bbox"][0], s["bbox"][1]
                if not txt.strip():
                    if font == "Castellar" and size >= 16:
                        title_spans.append((sx, " "))
                    parts.append(txt)
                    continue
                if font.startswith("CastellarMTStd") and size > 30:
                    drop_caps.append((sx, sy, txt.strip()))
                elif font == "Castellar" and size >= 16:
                    title_spans.append((sx, txt))
                elif font.startswith("Castellar-SC"):
                    if sy < 100:  # running header: 13pt = title, 10pt = chapter
                        header_spans.append((sx, _clean(txt), size >= 12))
                elif font.startswith("ArnoPro"):
                    if lx is None:
                        lx, ly = sx, sy
                    parts.append(txt)
                    kinds.add("heading" if size >= 11 else "body")
                # MarkerFelt = diagram labels: skipped.
            if lx is None:
                continue
            kind = "heading" if kinds == {"heading"} else "body"
            if cur is None or cur["kind"] != kind:
                flush(cur)
                cur = {"x": lx, "y": ly, "kind": kind, "parts": [], "intro": False}
            cur["parts"].append("".join(parts))
        flush(cur)

    # Re-attach drop caps ("hile your…" + "W"): the paragraph beside the
    # letter that starts in lowercase.
    for dx, dy, letter in drop_caps:
        near = [
            p for p in paragraphs
            if p["kind"] == "body" and p["x"] > dx - 5 and abs(p["y"] - dy) < 60
        ]
        lower = [p for p in near if p["text"][:1].islower()]
        pool = lower or [p for p in near if abs(p["y"] - dy) < 25]
        if pool:
            target = min(pool, key=lambda p: (abs(p["y"] - dy), p["x"] - dx))
            target["text"] = letter + target["text"]
            target["intro"] = True

    paragraphs.sort(key=lambda p: (p["col"], p["y"]))

    # A paragraph whose first line shares a row with a bold heading lands in
    # its own block: glue lowercase continuations back onto the paragraph above.
    merged: list[dict] = []
    for p in paragraphs:
        prev = merged[-1] if merged else None
        if (
            prev is not None
            and p["kind"] == prev["kind"] == "body"
            and p["col"] == prev["col"]
            and p["text"][:1].islower()
        ):
            prev["text"] = f"{prev['text']} {p['text']}"
            prev["intro"] = prev["intro"] or p["intro"]
        else:
            merged.append(p)
    # Split inline headings off: "APPENDECTOMY The appendix is…".
    paragraphs = []
    for p in merged:
        m = HEADING_PREFIX_RE.match(p["text"]) if p["kind"] == "body" else None
        if m and len(m.group(1).strip()) >= 4:
            paragraphs.append({**p, "kind": "heading", "intro": False,
                               "text": m.group(1).strip()})
            paragraphs.append({**p, "text": p["text"][m.end(1):].strip()})
        else:
            paragraphs.append(p)

    header_titles = [t for _, t, big in sorted(header_spans) if big and t]
    title = header_titles[0] if header_titles else _clean(
        "".join(t for _, t in sorted(title_spans))
    )
    headers = [t for _, t, big in sorted(header_spans) if not big and t and not t.isdigit()]

    intro = next(
        (p["text"] for p in paragraphs if p["intro"] and len(p["text"]) >= 80), None
    )
    return {
        "title": title,
        "headers": headers,
        "paragraphs": [p["text"] for p in paragraphs],
        "intro": intro,
        # Prefer prose over numbered parts lists / ingredient bullets.
        "first_body": next(
            (
                p["text"] for p in sorted(
                    paragraphs, key=lambda p: bool(LIST_ITEM_RE.match(p["text"]))
                )
                if p["kind"] == "body" and len(p["text"]) >= MIN_QUOTE_TEXT
            ),
            None,
        ),
    }


def trim_quote(text: str) -> str:
    if len(text) <= MAX_QUOTE_CHARS:
        return text
    sentences = re.split(r"(?<=[.!?])\s+", text)
    out = ""
    for s in sentences:
        if out and len(out) + 1 + len(s) > MAX_QUOTE_CHARS:
            break
        out = f"{out} {s}".strip()
    if len(out) > MAX_QUOTE_CHARS:  # one very long sentence
        out = out[: MAX_QUOTE_CHARS - 1].rsplit(" ", 1)[0] + "…"
    return out


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("pdf", type=Path)
    ap.add_argument("--first", type=int, default=15, help="first PDF page")
    ap.add_argument("--last", type=int, default=205, help="last PDF page")
    ap.add_argument("--page-size", default="235x330", help="sprite frame WxH")
    ap.add_argument("--render-dir", type=Path, required=True)
    ap.add_argument("--thumb-dir", type=Path, required=True)
    ap.add_argument("--json", type=Path, required=True)
    ap.add_argument("--asset-prefix", default="assets/images/book_pages")
    args = ap.parse_args()
    page_w, page_h = (int(v) for v in args.page_size.lower().split("x"))

    doc = pymupdf.open(args.pdf)
    args.render_dir.mkdir(parents=True, exist_ok=True)
    args.thumb_dir.mkdir(parents=True, exist_ok=True)

    quotes = []
    chapter = ""
    spread_title_prev = ""
    for pno in range(args.first, args.last + 1):
        page = doc[pno - 1]
        halves = [extract_half(page, side) for side in (0, 1)]
        # Prefer the clean running-header title (right page), else the curved one.
        spread_title = halves[1]["title"] or halves[0]["title"]
        headers = halves[0]["headers"] + halves[1]["headers"]
        if headers:
            chapter = headers[0].title()
        # Full-art spreads have no header: they continue the previous topic.
        spread_title = _nice_case(spread_title) or spread_title_prev
        spread_title_prev = spread_title

        for side, half in enumerate(halves):
            bp = book_page(pno, side)
            name = f"b{bp:03d}"
            hi_res = render_half(page, side)
            cover(hi_res, page_w, page_h).save(args.render_dir / f"{name}.png", optimize=True)
            full_text = "\n\n".join(half["paragraphs"])
            source = half["intro"] or half["first_body"]
            if not source or len(full_text) < MIN_QUOTE_TEXT:
                continue
            thumb = cover(hi_res, THUMB_W, THUMB_H)
            thumb.save(args.thumb_dir / f"{name}.jpg", quality=82, optimize=True)
            quotes.append(
                {
                    "id": f"rebuild_civ_{bp:03d}",
                    "bookPage": bp,
                    "pdfPage": pno,
                    "side": "left" if side == 0 else "right",
                    "frame": bp - book_page(args.first, 0),
                    "chapter": chapter,
                    "title": spread_title,
                    "thumb": f"{args.asset_prefix}/{name}.jpg",
                    "quote": trim_quote(source),
                    "text": full_text,
                }
            )
        print(f"pdf {pno}: {spread_title!r} [{chapter}]")

    payload = {
        "version": 1,
        "book": "The Book: The Ultimate Guide to Rebuilding Civilization",
        "quotes": quotes,
    }
    args.json.write_text(json.dumps(payload, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"{len(quotes)} quotes -> {args.json}")


if __name__ == "__main__":
    main()
