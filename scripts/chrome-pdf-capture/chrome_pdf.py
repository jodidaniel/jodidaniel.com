#!/usr/bin/env python3
"""Helper for the weekly Chrome PDF job on Adam's laptop (see README.md).

The daily pdf-archive job (cms-platform docs/MEDIA-ARCHIVE.md) gives up on
pages that turn a GitHub runner away. This job's Claude session opens those
pages in Adam's own Chrome, which usually gets through, and saves either the
page's own PDF or an HTML snapshot into the Downloads folder. Everything after
that is done here, deterministically:

    chrome_pdf.py list    [--limit N]          stopped items still without a copy (JSON)
    chrome_pdf.py take    SLUG                  move SLUG.pdf / SLUG.html from Downloads into the work dir
    chrome_pdf.py render  SLUG                  render the snapshot to SLUG.pdf with a provenance block
    chrome_pdf.py check   SLUG                  is SLUG.pdf a real copy of the item?
    chrome_pdf.py upload  SLUG                  create-only upload to the private archive; prints the object name
    chrome_pdf.py record  SLUG OBJECT           write pdf_archive_file + pdf_public: false into the item
    chrome_pdf.py finish                        commit the recorded items, push, open one cms/ready PR

The PDF bytes never enter the repo: it is public. Run from the repo root.
"""
from __future__ import annotations

import argparse
import datetime
import html
import json
import logging
import os
import re
import shutil
import subprocess
import sys
import urllib.parse
from pathlib import Path

import yaml

log = logging.getLogger("chrome_pdf")

REPO = Path(__file__).resolve().parents[2]  # scripts/chrome-pdf-capture/ -> repo root
MEDIA = REPO / "_media"
WORK = Path(os.environ.get("CHROME_PDF_WORK", Path.home() / ".cache" / "chrome-pdf-capture" / "work"))
DOWNLOADS = Path(os.environ.get("CHROME_DOWNLOADS", "/mnt/c/Users/passp/Downloads"))
BUCKET = os.environ.get("MEDIA_ARCHIVE_BUCKET", "jodidaniel-com-media-archive")
PROFILE = os.environ.get("MEDIA_ARCHIVE_PROFILE", "media-archive-uploader")
STATUS_REF = "origin/persistent/media-archive"
SLUG_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,120}$")
MIN_TEXT = 800
BLOCK_WORDS = ("verify you are human", "just a moment", "access denied", "captcha",
               "sign in to continue", "page not found", "404 not found",
               "already a subscriber", "start your free trial", "subscribe to continue")


class Refused(Exception):
    """A step that must not go on; the message is safe to print."""


def git(*args: str) -> str:
    return subprocess.run(["git", "-C", str(REPO), *args], check=True,
                          capture_output=True, text=True).stdout


def slug_arg(slug: str) -> str:
    if not SLUG_RE.match(slug) or not (MEDIA / f"{slug}.md").is_file():
        raise Refused(f"no media item named {slug!r}")
    return slug


def front_matter(path: Path) -> tuple[dict, str]:
    text = path.read_text(encoding="utf-8")
    m = re.match(r"^---\n(.*?)\n---\n?(.*)$", text, re.S)
    if not m:
        raise Refused(f"{path.name}: no front matter")
    data = yaml.safe_load(m.group(1)) or {}
    if not isinstance(data, dict):
        raise Refused(f"{path.name}: front matter is not a mapping")
    return data, m.group(2)


def config() -> dict:
    cfg = yaml.safe_load((REPO / "_config.yml").read_text(encoding="utf-8"))
    return (cfg.get("cms") or {}).get("pdf_archive") or {}


def names() -> list[str]:
    md = yaml.safe_load((REPO / ".github" / "media-discovery.yml").read_text(encoding="utf-8"))
    return [n for n in (md.get("person") or {}).get("names") or [] if isinstance(n, str)]


def cmd_list(args: argparse.Namespace) -> None:
    git("fetch", "-q", "origin", "persistent/media-archive")
    status = json.loads(git("show", f"{STATUS_REF}:capture-status.json")).get("items", {})
    out = []
    for slug, rec in status.items():
        if not isinstance(rec, dict) or rec.get("state") != "stopped":
            continue
        path = MEDIA / f"{slug}.md"
        if not SLUG_RE.match(slug) or not path.is_file():
            continue
        data, _ = front_matter(path)
        if data.get("pdf_archive_file") or not data.get("article_url"):
            continue
        out.append({
            "slug": slug,
            "url": str(data["article_url"]),
            "title": str(data.get("title", "")),
            "category": str(data.get("category", "")),
            "sort_date": str(data.get("sort_date", "")),
            "failure": rec.get("failure", ""),
            "names_required": data.get("category") in (config().get("name_required_categories") or []),
        })
    out.sort(key=lambda i: i["sort_date"], reverse=True)
    print(json.dumps(out[: args.limit], indent=2))


def cmd_take(args: argparse.Namespace) -> None:
    slug = slug_arg(args.slug)
    WORK.mkdir(parents=True, exist_ok=True)
    found = []
    for ext in ("pdf", "html"):
        cands = sorted(DOWNLOADS.glob(f"{slug}*.{ext}"), key=lambda p: p.stat().st_mtime, reverse=True)
        cands = [p for p in cands if re.fullmatch(re.escape(slug) + r"( \(\d+\))?\." + ext, p.name)]
        if cands:
            dest = WORK / f"{slug}.{'source.pdf' if ext == 'pdf' else 'html'}"
            shutil.move(str(cands[0]), dest)
            found.append(dest.name)
    if not found:
        raise Refused(f"nothing for {slug} in the Downloads folder")
    print(" ".join(found))


def cmd_render(args: argparse.Namespace) -> None:
    from readability import Document
    from weasyprint import HTML

    slug = slug_arg(args.slug)
    data, _ = front_matter(MEDIA / f"{slug}.md")
    src = WORK / f"{slug}.html"
    if not src.is_file():
        raise Refused(f"no snapshot for {slug}; run take first")
    raw_html = src.read_text(encoding="utf-8", errors="replace")
    # The snapshot carries the address it was taken from as <base href>
    # (a Wayback capture's, when one was used); else the item's link.
    import lxml.html
    bases = lxml.html.fromstring(raw_html).xpath("//base/@href")
    page_url = str(bases[0]) if bases else str(data.get("article_url"))
    if urllib.parse.urlparse(page_url).scheme not in ("http", "https"):
        raise Refused("the page address is not http(s)")
    doc = Document(raw_html, url=page_url)
    body = doc.summary(html_partial=True)
    today = datetime.date.today().isoformat()
    source = str(data.get("source") or urllib.parse.urlparse(page_url).netloc)
    prov = (
        '<div class="prov"><b>Archived copy for reference.</b><br>'
        f"Source: {html.escape(source)}<br>"
        f'Original URL: <a href="{html.escape(page_url, quote=True)}">{html.escape(page_url)}</a><br>'
        f"Saved: {html.escape(today)}, from a browser</div>"
    )
    title = html.escape(str(doc.short_title() or data.get("title") or ""))
    page = (f'<!doctype html><html><head><meta charset="utf-8"><title>{title}</title>'
            "<style>@page{size:Letter;margin:.75in}body{font:11pt/1.55 Georgia,serif}"
            ".prov{border-bottom:2px solid #333;padding-bottom:10px;margin-bottom:22px;"
            "font:9pt/1.5 sans-serif;color:#444}.prov a{word-break:break-all;color:#444}"
            "img{max-width:100%}</style></head>"
            f"<body>{prov}<h1>{title}</h1>{body}</body></html>")
    HTML(string=page, base_url=page_url).write_pdf(WORK / f"{slug}.pdf")
    print(f"{slug}.pdf")


def pdf_text(path: Path) -> tuple[str, int]:
    from pypdf import PdfReader
    reader = PdfReader(str(path))
    return "\n".join((p.extract_text() or "") for p in reader.pages), len(reader.pages)


def cmd_check(args: argparse.Namespace) -> None:
    slug = slug_arg(args.slug)
    data, _ = front_matter(MEDIA / f"{slug}.md")
    work_pdf = WORK / f"{slug}.pdf"
    source_pdf = WORK / f"{slug}.source.pdf"
    if source_pdf.is_file() and not work_pdf.is_file():
        shutil.copyfile(source_pdf, work_pdf)
    if not work_pdf.is_file():
        raise Refused(f"no PDF for {slug}")
    raw = work_pdf.read_bytes()
    if not raw.startswith(b"%PDF-") or b"%%EOF" not in raw[-1024:]:
        raise Refused("not a complete PDF")
    text, pages = pdf_text(work_pdf)
    flat = re.sub(r"\s+", " ", text)
    if pages < 1 or len(flat) < MIN_TEXT:
        raise Refused(f"too short ({len(flat)} characters)")
    top = flat[:1500].lower()
    hit = next((w for w in BLOCK_WORDS if w in top), None)
    if hit:
        raise Refused(f"looks like a bot wall, sign-in or missing page ({hit!r} near the top)")
    named = any(re.search(r"\b" + re.escape(n) + r"\b", flat, re.I) for n in names())
    words = {w for w in re.findall(r"[a-z0-9]{4,}", str(data.get("title", "")).lower())}
    share = (sum(1 for w in words if w in flat.lower()) / len(words)) if words else 0
    required = data.get("category") in (config().get("name_required_categories") or [])
    if not named and (required or share < 0.6):
        raise Refused("does not name her" + ("" if required else f" and has {share:.0%} of the title words"))
    print(json.dumps({"slug": slug, "pages": pages, "characters": len(flat),
                      "names_her": named, "title_words": round(share, 2)}))


def cmd_upload(args: argparse.Namespace) -> None:
    slug = slug_arg(args.slug)
    pdf = WORK / f"{slug}.pdf"
    if not pdf.is_file():
        raise Refused(f"no checked PDF for {slug}")
    today = datetime.date.today().strftime("%Y%m%d")
    for name in [f"{slug}.pdf", f"{slug}-{today}.pdf", *(f"{slug}-{today}-{i}.pdf" for i in range(2, 5))]:
        r = subprocess.run(
            ["aws", "s3api", "put-object", "--profile", PROFILE, "--bucket", BUCKET,
             "--key", f"media-pdfs/{name}", "--body", str(pdf),
             "--content-type", "application/pdf", "--if-none-match", "*"],
            capture_output=True, text=True, check=False)
        if r.returncode == 0:
            print(name)
            return
        if "PreconditionFailed" not in r.stderr and "(412)" not in r.stderr:
            # Never echo the CLI's message: it can carry the account id.
            raise Refused(f"upload refused (exit {r.returncode}); check the {PROFILE} profile")
    raise Refused("every file name for this item is taken")


def cmd_record(args: argparse.Namespace) -> None:
    slug = slug_arg(args.slug)
    obj = args.object
    if not re.fullmatch(re.escape(slug) + r"(-\d{8}(-\d)?)?\.pdf", obj):
        raise Refused("object name does not belong to this item")
    path = MEDIA / f"{slug}.md"
    data, body = front_matter(path)
    if "pdf_archive_file" in data or "pdf_public" in data:
        raise Refused(f"{slug} already names a file or a download choice")
    text = path.read_text(encoding="utf-8")
    end = text.index("\n---", 3)
    # json.dumps of this ASCII name is a valid YAML double-quoted scalar.
    new = text[:end] + f"\npdf_archive_file: {json.dumps(obj)}\npdf_public: false" + text[end:]
    after, after_body = front_matter_from_text(new)
    if after_body != body or {k: v for k, v in after.items() if k not in ("pdf_archive_file", "pdf_public")} != data \
            or after.get("pdf_archive_file") != obj or after.get("pdf_public") is not False:
        raise Refused("the edit would change more than the two keys")
    path.write_text(new, encoding="utf-8")
    print(f"_media/{slug}.md")


def front_matter_from_text(text: str) -> tuple[dict, str]:
    m = re.match(r"^---\n(.*?)\n---\n?(.*)$", text, re.S)
    if not m:
        raise Refused("front matter lost")
    return yaml.safe_load(m.group(1)) or {}, m.group(2)


def cmd_finish(args: argparse.Namespace) -> None:
    changed = [l[3:] for l in git("status", "--porcelain", "--", "_media").splitlines()]
    if not changed:
        print("nothing to record")
        return
    if any(not re.fullmatch(r"_media/[a-z0-9-]+\.md", c) for c in changed):
        raise Refused("unexpected changes under _media")
    branch = f"cms/media/chrome-pdf-{datetime.date.today():%Y%m%d}"
    git("checkout", "-B", branch)
    git("add", "--", *changed)
    git("commit", "-q", "-m", f"Name private PDF copies saved from a browser ({len(changed)})\n\nAgent: claude-code")
    git("push", "-q", "-u", "origin", branch)
    body = ("## TLDR\n\nNames the private archived PDF of "
            f"{len(changed)} media item(s) whose page turned the daily capture job away; "
            "each copy was saved from a browser and uploaded to the private archive. "
            "Every item keeps `pdf_public: false`.\n\n"
            + "".join(f"- `{c}`\n" for c in changed)
            + "\n<sub>🤖 Written by Claude Code on behalf of @Adam-S-Daniel</sub>\n")
    repo = os.environ.get("SITE_REPO", "jodidaniel/jodidaniel.com")
    r = subprocess.run(["gh", "api", f"repos/{repo}/pulls", "-f", f"title=Name {len(changed)} private PDF copies saved from a browser",
                        "-f", f"head={branch}", "-f", "base=main", "-f", f"body={body}", "--jq", ".html_url"],
                       check=True, capture_output=True, text=True)
    url = r.stdout.strip()
    number = url.rsplit("/", 1)[-1]
    subprocess.run(["gh", "api", f"repos/{repo}/issues/{number}/labels", "-f", "labels[]=cms/ready",
                    "-f", "labels[]=agent-authored", "--silent"], check=True)
    print(url)


def main() -> int:
    logging.basicConfig(level=logging.WARNING, format="%(message)s")
    log.setLevel(logging.INFO)
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("list"); s.add_argument("--limit", type=int, default=10); s.set_defaults(fn=cmd_list)
    for name, fn in (("take", cmd_take), ("render", cmd_render), ("check", cmd_check), ("upload", cmd_upload)):
        s = sub.add_parser(name); s.add_argument("slug"); s.set_defaults(fn=fn)
    s = sub.add_parser("record"); s.add_argument("slug"); s.add_argument("object"); s.set_defaults(fn=cmd_record)
    s = sub.add_parser("finish"); s.set_defaults(fn=cmd_finish)
    args = p.parse_args()
    try:
        args.fn(args)
    except Refused as e:
        log.error("refused: %s", e)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
