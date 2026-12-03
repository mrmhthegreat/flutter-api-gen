#!/usr/bin/env python3
"""Build the static documentation site (GitHub Pages) from the Markdown in this repo.

    pip install -r tool/requirements-docs.txt
    python tool/build_docs.py [--out site] [--repo-url URL] [--branch main]

* Self-contained output (no CDN, no external fonts): works on GitHub Pages and from file://.
* All links are relative, so it works under https://<user>.github.io/<repo>/.
* Fails (exit 1) on any broken internal link or anchor.
"""
from __future__ import annotations

import argparse
import html
import json
import os
import re
import shutil
import sys
from pathlib import Path

import markdown
from pygments.formatters import HtmlFormatter

ROOT = Path(__file__).resolve().parent.parent
HERE = Path(__file__).resolve().parent / "docs"

# (output file, nav label, source file, nav section)
PAGES = [
    ("index.html", "Overview", "README.md", "Start"),
    ("getting-started.html", "Getting started", "docs/getting-started.md", "Start"),
    ("configuration.html", "Configuration", "docs/configuration.md", "Reference"),
    ("importers.html", "Importers", "docs/importers.md", "Reference"),
    ("screens.html", "Screens", "docs/screens.md", "Reference"),
    ("templates.html", "Templates", "docs/templates.md", "Reference"),
    ("architecture.html", "Architecture", "docs/architecture.md", "Internals"),
    ("testing.html", "Testing", "docs/testing.md", "Internals"),
    ("troubleshooting.html", "Troubleshooting", "docs/troubleshooting.md", "Internals"),
    ("changelog.html", "Changelog", "CHANGELOG.md", "Project"),
    ("contributing.html", "Contributing", "CONTRIBUTING.md", "Project"),
    ("security.html", "Security", "SECURITY.md", "Project"),
]
SRC_TO_HTML = {src: out for out, _, src, _ in PAGES}

SITE_TITLE = "flutter_api_gen"
INDEX_TITLE = "flutter_api_gen: Flutter API generator for OpenAPI, GraphQL & YAML"
TITLE_SUFFIX = " – flutter_api_gen"
# Unique, human-written meta descriptions (50-165 chars). Enforced by tool/docs/site.test.js.
DESCRIPTIONS = {
    "index.html": "Flutter API generator: create typed models, a Dio client, auth and screens from OpenAPI, Postman, GraphQL or one YAML file. Offline CLI.",
    "getting-started.html": "Install the flutter_api_gen CLI, write an app.yaml, validate it, generate Flutter API code and wire it into your app with Riverpod, Bloc, GetX or Provider.",
    "configuration.html": "Complete app.yaml reference for flutter_api_gen: project options, Dio client, auth profiles, error handling, pagination, endpoints and schema syntax.",
    "importers.html": "Generate Flutter API code from an OpenAPI 3 or Swagger spec, a Postman collection or a GraphQL schema with flutter_api_gen. Supported features and limits.",
    "screens.html": "Generate Flutter screens from YAML: login, dashboard, paginated list, form, detail and settings with go_router or GetX routing and an auth guard.",
    "templates.html": "Customise flutter_api_gen output by overriding Jinja templates. Template context reference and a guide to adding state-management backends.",
    "architecture.html": "How flutter_api_gen works: config loading, OpenAPI and Postman import, validation, template rendering and the design decisions behind them.",
    "testing.html": "How flutter_api_gen tests generated Flutter code: unit tests, a compile matrix across state-management stacks and a runtime smoke test with real Dio.",
    "troubleshooting.html": "Fix common flutter_api_gen validation errors and runtime problems, and read the list of known limitations of the Flutter API generator.",
    "changelog.html": "Release notes and version history for flutter_api_gen, the Flutter API generator for OpenAPI, Postman, GraphQL and YAML.",
    "contributing.html": "Contribute to flutter_api_gen: development setup, project structure, testing rules and how to publish the documentation on GitHub Pages.",
    "security.html": "Security policy for flutter_api_gen: how to report vulnerabilities, plus notes on secrets and token storage in generated Flutter apps.",
}

LOGO = (
    '<svg viewBox="0 0 32 32" aria-hidden="true"><rect width="32" height="32" rx="8" fill="#2563eb"/>'
    '<path d="M9 11h9M9 16h14M9 21h7" stroke="#fff" stroke-width="2.4" stroke-linecap="round"/>'
    '<circle cx="23" cy="11" r="2.2" fill="#fff"/></svg>'
)
FAVICON = "data:image/svg+xml," + (
    "%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32'%3E%3Crect width='32' height='32' rx='8' fill='%232563eb'/%3E"
    "%3Cpath d='M9 11h9M9 16h14M9 21h7' stroke='white' stroke-width='2.4' stroke-linecap='round'/%3E%3C/svg%3E"
)

TEMPLATE = """<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>@@TITLE@@</title>
<meta name="description" content="@@DESC@@">
@@SEO@@
<meta name="theme-color" content="#2563eb">
<link rel="icon" href="@@FAVICON@@">
<script>(function(){var t;try{t=localStorage.getItem('fg-theme')}catch(e){}if(!t)t=(window.matchMedia&&matchMedia('(prefers-color-scheme: dark)').matches)?'dark':'light';document.documentElement.setAttribute('data-theme',t)})()</script>
<link rel="stylesheet" href="assets/style.css">
</head>
<body>
<header class="topbar">
  <button class="iconbtn menu-btn" id="menu" aria-label="Menu"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M4 6h16M4 12h16M4 18h16"/></svg></button>
  <a class="brand" href="index.html">@@LOGO@@ flutter_api_gen <small>v@@VERSION@@</small></a>
  <div class="spacer"></div>
  <div class="search"><input id="q" type="search" placeholder="Search the docs" autocomplete="off" aria-label="Search"><kbd>/</kbd><div class="results" id="results"></div></div>
  <a class="iconbtn" href="@@REPO@@" aria-label="GitHub repository" title="GitHub"><svg viewBox="0 0 24 24" fill="currentColor"><path d="M12 .5a11.5 11.5 0 0 0-3.6 22.4c.6.1.8-.3.8-.6v-2c-3.2.7-3.9-1.4-3.9-1.4-.5-1.3-1.3-1.7-1.3-1.7-1-.7.1-.7.1-.7 1.2.1 1.8 1.2 1.8 1.2 1 1.8 2.8 1.3 3.4 1 .1-.8.4-1.3.7-1.6-2.6-.3-5.3-1.3-5.3-5.7 0-1.3.5-2.3 1.2-3.1-.1-.3-.5-1.5.1-3.1 0 0 1-.3 3.2 1.2a11 11 0 0 1 5.8 0c2.2-1.5 3.2-1.2 3.2-1.2.6 1.6.2 2.8.1 3.1.8.8 1.2 1.8 1.2 3.1 0 4.4-2.7 5.4-5.3 5.7.4.4.8 1.1.8 2.2v3.2c0 .3.2.7.8.6A11.5 11.5 0 0 0 12 .5z"/></svg></a>
  <button class="iconbtn" id="theme" aria-label="Toggle theme"></button>
</header>
<div class="layout">
  <nav class="sidebar" aria-label="Documentation">@@NAV@@</nav>
  <main><article>
@@CONTENT@@
@@PAGER@@
  </article></main>
  <aside class="toc">@@TOC@@</aside>
</div>
<footer>@@FOOTER@@</footer>
<script src="search-index.js"></script>
<script src="assets/site.js"></script>
</body>
</html>
"""


def read_version() -> str:
    m = re.search(r"^version:\s*(\S+)", (ROOT / "pubspec.yaml").read_text(), re.M)
    return m.group(1) if m else "0.0.0"


def read_repo_url() -> str:
    m = re.search(r"^repository:\s*(\S+)", (ROOT / "pubspec.yaml").read_text(), re.M)
    return (m.group(1) if m else "https://github.com/mrmhthegreat/flutter-api-gen").rstrip("/")


def derive_site_url(repo: str) -> str:
    m = re.match(r"https?://github\.com/([^/]+)/([^/]+)$", repo)
    return f"https://{m.group(1)}.github.io/{m.group(2)}" if m else repo


def seo_block(title: str, desc: str, canon: str, index: bool, site: str, repo: str, version: str) -> str:
    t, d, c = (html.escape(x, quote=True) for x in (title, desc, canon))
    parts = [
        f'<link rel="canonical" href="{c}">',
        f'<meta property="og:type" content="website"><meta property="og:site_name" content="{SITE_TITLE}">',
        f'<meta property="og:title" content="{t}"><meta property="og:description" content="{d}"><meta property="og:url" content="{c}">',
        f'<meta name="twitter:card" content="summary"><meta name="twitter:title" content="{t}"><meta name="twitter:description" content="{d}">',
    ]
    if index:
        ld = {
            "@context": "https://schema.org",
            "@type": "SoftwareSourceCode",
            "name": SITE_TITLE,
            "description": desc,
            "url": site + "/",
            "codeRepository": repo,
            "programmingLanguage": "Dart",
            "license": "https://opensource.org/licenses/MIT",
            "version": version,
            "keywords": "flutter, api generator, openapi, swagger, postman, graphql, dio, riverpod, bloc, getx, code generation",
        }
        parts.append('<script type="application/ld+json">' + json.dumps(ld, ensure_ascii=False) + "</script>")
    return "\n".join(parts)


def make_md() -> markdown.Markdown:
    return markdown.Markdown(
        extensions=["tables", "fenced_code", "toc", "attr_list", "sane_lists", "codehilite"],
        extension_configs={
            "toc": {"permalink": "#", "permalink_class": "headerlink", "toc_depth": "2-3"},
            "codehilite": {"css_class": "highlight", "guess_lang": False, "noclasses": False},
        },
        output_format="html",
    )


def rewrite_links(body: str, src: str, repo: str, branch: str, problems: list[str]) -> str:
    src_dir = os.path.dirname(src)

    def fix(m: re.Match) -> str:
        url = m.group(1)
        if re.match(r"^([a-z][a-z0-9+.-]*:|#|//)", url, re.I):
            return m.group(0)
        path, _, anchor = url.partition("#")
        target = os.path.normpath(os.path.join(src_dir, path)).replace("\\", "/")
        frag = f"#{anchor}" if anchor else ""
        if target in SRC_TO_HTML:
            return f'href="{SRC_TO_HTML[target]}{frag}"'
        full = ROOT / target
        if not full.exists():
            problems.append(f"{src}: link target does not exist in repo: {url}")
            return m.group(0)
        kind = "tree" if full.is_dir() else "blob"
        return f'href="{repo}/{kind}/{branch}/{target}{frag}"'

    return re.sub(r'href="([^"]+)"', fix, body)


def decorate(body: str) -> str:
    # code blocks → copy-able wrappers
    body = re.sub(
        r'<div class="highlight">(.*?)</div>',
        lambda m: f'<div class="codewrap"><div class="highlight">{m.group(1)}</div></div>',
        body,
        flags=re.S,
    )
    body = re.sub(r'(?<!<div class="highlight">)<pre>(?!<span></span>)(.*?)</pre>',
                  lambda m: f'<div class="codewrap"><pre>{m.group(1)}</pre></div>', body, flags=re.S)
    body = body.replace("\\|", "|")  # GitHub-style escaped pipes inside table cells
    body = body.replace("<table>", '<div class="table-wrap"><table>').replace("</table>", "</table></div>")
    return body


def strip_tags(s: str) -> str:
    s = re.sub(r"<[^>]+>", " ", s)
    s = html.unescape(s).replace("#", " ")
    return re.sub(r"\s+", " ", s).strip()


def build_search(page_label: str, out: str, h1: str, body: str) -> list[dict]:
    entries = []
    heads = list(re.finditer(r'<h([23]) id="([^"]+)">(.*?)</h\1>', body, re.S))
    intro_end = heads[0].start() if heads else len(body)
    entries.append({"page": page_label, "heading": h1, "url": out, "text": strip_tags(body[:intro_end])[:600]})
    for i, m in enumerate(heads):
        end = heads[i + 1].start() if i + 1 < len(heads) else len(body)
        name = strip_tags(re.sub(r'<a class="headerlink".*?</a>', "", m.group(3), flags=re.S))
        entries.append({"page": page_label, "heading": name, "url": f"{out}#{m.group(2)}", "text": strip_tags(body[m.end():end])[:600]})
    return entries


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(ROOT / "site"))
    ap.add_argument("--repo-url", default=os.environ.get("REPO_URL") or read_repo_url())
    ap.add_argument("--branch", default=os.environ.get("DOCS_BRANCH") or "main")
    ap.add_argument("--site-url", default=os.environ.get("SITE_URL") or "",
                    help="Public URL of the site (default: derived from the GitHub repo URL).")
    a = ap.parse_args()
    repo, branch, out_dir = a.repo_url.rstrip("/"), a.branch, Path(a.out)
    version = read_version()
    site = (a.site_url or derive_site_url(repo)).rstrip("/")

    if out_dir.exists():
        shutil.rmtree(out_dir)
    (out_dir / "assets").mkdir(parents=True)

    problems: list[str] = []
    rendered = []  # (out, label, section, h1, body, toc_tokens, src)
    for out, label, src, section in PAGES:
        md = make_md()
        text = (ROOT / src).read_text(encoding="utf-8")
        body = md.convert(text)
        m = re.search(r"<h1[^>]*>(.*?)</h1>", body, re.S)
        h1 = strip_tags(m.group(1)) if m else label
        body = rewrite_links(body, src, repo, branch, problems)
        body = decorate(body)
        rendered.append((out, label, section, h1, body, md.toc_tokens, src))

    # navigation
    def nav(current: str) -> str:
        parts, last = [], None
        for out, label, section, *_ in rendered:
            if section != last:
                parts.append(f"<h4>{section}</h4>")
                last = section
            cls = ' class="current"' if out == current else ""
            parts.append(f'<a href="{out}"{cls}>{html.escape(label)}</a>')
        parts.append(f'<h4>Links</h4><a href="{repo}">GitHub</a><a href="{repo}/issues">Issues</a>'
                     f'<a href="{repo}/blob/{branch}/LICENSE">License (MIT)</a>')
        return "".join(parts)

    index_entries: list[dict] = []
    ids_by_page: dict[str, set[str]] = {}

    for i, (out, label, section, h1, body, tokens, src) in enumerate(rendered):
        if out == "index.html":
            # lift a centered header block (or a plain h1 + tagline) into a hero.
            # The README opens with:
            #   <div align="center"><h1>..</h1><p>tagline</p><p>description</p><p class="badges">..</p></div>
            # Python's markdown passes raw HTML blocks through unchanged, so we take the
            # inner content (minus the <h1>, which is rebuilt) and append CTA buttons.
            cm = re.match(r'\s*<div\s+align="center">\s*(.*?)\s*</div>', body, re.S)
            if cm:
                inner = cm.group(1)
                h1m = re.search(r"<h1[^>]*>(.*?)</h1>", inner, re.S)
                h1_text = strip_tags(h1m.group(1)) if h1m else label
                # inner content without the <h1>; unwrap a whole-paragraph <strong>
                rest = re.sub(r"<h1[^>]*>.*?</h1>", "", inner, flags=re.S)
                rest = re.sub(r"<p><strong>(.*?)</strong></p>", r"<p>\1</p>", rest, flags=re.S)
                rest = rest.strip()
                hero = (
                    f'<section class="hero"><h1>{h1_text}</h1>{rest}'
                    f'<div class="cta"><a class="btn primary" href="getting-started.html">Get started</a>'
                    f'<a class="btn" href="configuration.html">Configuration reference</a>'
                    f'<a class="btn" href="{repo}">View on GitHub</a></div></section>'
                )
                body = hero + body[cm.end():]
            else:
                # fallback: a plain h1 (+ optional following tagline paragraph)
                hm = re.search(r"<h1[^>]*>(.*?)</h1>\s*(<p>.*?</p>)?", body, re.S)
                if hm:
                    tag = hm.group(2) or ""
                    tag = re.sub(r"</?strong>", "", tag)
                    hero = (
                        f'<section class="hero"><h1>{strip_tags(hm.group(1))}</h1>{tag}'
                        f'<div class="cta"><a class="btn primary" href="getting-started.html">Get started</a>'
                        f'<a class="btn" href="configuration.html">Configuration reference</a>'
                        f'<a class="btn" href="{repo}">View on GitHub</a></div></section>'
                    )
                    body = hero + body[hm.end():]

        # right-hand outline
        flat = []
        for t in tokens:
            flat.append((2, t["id"], t["name"]))
            for c in t.get("children", []):
                flat.append((3, c["id"], c["name"]))
        toc = ""
        if len(flat) > 1:
            toc = "<h4>On this page</h4>" + "".join(
                f'<a class="l{lvl}" href="#{hid}">{html.escape(name)}</a>' for lvl, hid, name in flat
            )

        # pager
        def card(idx: int, cls: str, word: str) -> str:
            if idx < 0 or idx >= len(rendered):
                return ""
            o, l = rendered[idx][0], rendered[idx][1]
            return f'<a class="{cls}" href="{o}"><small>{word}</small>{html.escape(l)}</a>'

        pager = f'<div class="pager">{card(i - 1, "prev", "← Previous")}{card(i + 1, "next", "Next →")}</div>'
        edit = f'<a href="{repo}/edit/{branch}/{src}">Edit this page on GitHub</a>'
        footer = f"flutter_api_gen v{version} · MIT licensed · {edit}"

        desc = DESCRIPTIONS[out]
        title = INDEX_TITLE if out == "index.html" else f"{h1}{TITLE_SUFFIX}"
        canon = f"{site}/" if out == "index.html" else f"{site}/{out}"
        seo = seo_block(title, desc, canon, out == "index.html", site, repo, version)
        page = (
            TEMPLATE.replace("@@TITLE@@", html.escape(title))
            .replace("@@DESC@@", html.escape(desc, quote=True))
            .replace("@@SEO@@", seo)
            .replace("@@FAVICON@@", FAVICON)
            .replace("@@LOGO@@", LOGO)
            .replace("@@VERSION@@", version)
            .replace("@@REPO@@", repo)
            .replace("@@NAV@@", nav(out))
            .replace("@@TOC@@", toc)
            .replace("@@PAGER@@", pager)
            .replace("@@FOOTER@@", footer)
            .replace("@@CONTENT@@", body)
        )
        (out_dir / out).write_text(page, encoding="utf-8")
        ids_by_page[out] = set(re.findall(r'\bid="([^"]+)"', page))
        index_entries += build_search(label, out, h1, body)

    # 404
    nf = (
        TEMPLATE.replace("@@TITLE@@", "Page not found · flutter_api_gen").replace("@@DESC@@", "Page not found")
        .replace("@@SEO@@", '<meta name="robots" content="noindex">')
        .replace("@@FAVICON@@", FAVICON).replace("@@LOGO@@", LOGO).replace("@@VERSION@@", version)
        .replace("@@REPO@@", repo).replace("@@NAV@@", nav("")).replace("@@TOC@@", "").replace("@@PAGER@@", "")
        .replace("@@FOOTER@@", f"flutter_api_gen v{version}")
        .replace("@@CONTENT@@", '<h1>Page not found</h1><p>That page does not exist. Try the <a href="index.html">overview</a> or the search box above.</p>')
    )
    (out_dir / "404.html").write_text(nf, encoding="utf-8")

    # assets
    css = (HERE / "style.css").read_text()
    css += "\n/* pygments */\n" + HtmlFormatter(style="default").get_style_defs(".highlight")
    css += "\n" + HtmlFormatter(style="github-dark").get_style_defs('[data-theme="dark"] .highlight')
    (out_dir / "assets" / "style.css").write_text(css, encoding="utf-8")
    shutil.copy(HERE / "site.js", out_dir / "assets" / "site.js")
    (out_dir / "search-index.js").write_text(
        "window.SEARCH_INDEX=" + json.dumps(index_entries, ensure_ascii=False) + ";", encoding="utf-8"
    )
    (out_dir / ".nojekyll").write_text("")
    urls = [f"{site}/" if o == "index.html" else f"{site}/{o}" for o, *_ in rendered]
    (out_dir / "sitemap.xml").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
        + "".join(f"  <url><loc>{html.escape(u)}</loc></url>\n" for u in urls) + "</urlset>\n",
        encoding="utf-8",
    )
    (out_dir / "robots.txt").write_text(f"User-agent: *\nAllow: /\n\nSitemap: {site}/sitemap.xml\n", encoding="utf-8")

    # link check: every internal href/anchor must resolve
    for out, *_ in rendered:
        page = (out_dir / out).read_text(encoding="utf-8")
        for href in re.findall(r'href="([^"]+)"', page):
            if re.match(r"^([a-z][a-z0-9+.-]*:|//)", href, re.I):
                continue
            path, _, frag = href.partition("#")
            target = path or out
            if target.endswith(".html"):
                if not (out_dir / target).exists() and target != "404.html":
                    problems.append(f"{out}: broken link {href}")
                elif frag and target in ids_by_page and frag not in ids_by_page[target]:
                    problems.append(f"{out}: broken anchor {href}")
            elif target.startswith("assets/") and not (out_dir / target).exists():
                problems.append(f"{out}: missing asset {href}")

    if problems:
        print("Documentation problems:", file=sys.stderr)
        for p in sorted(set(problems)):
            print(f"  ✗ {p}", file=sys.stderr)
        return 1
    print(f"✓ built {len(rendered)} pages + 404 into {out_dir} ({len(index_entries)} search entries), repo={repo}, site={site}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
