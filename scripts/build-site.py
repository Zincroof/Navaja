#!/usr/bin/env python3
"""Builds the generated part of navaja.ca. Edit site-src/ and this file, not the results.

    python3 scripts/build-site.py          write the pages
    python3 scripts/build-site.py --check  also check links, titles and structured data
"""
import html, json, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SITE, SRC = ROOT / "site", ROOT / "site-src"
URL = "https://navaja.ca"
REPO = "https://github.com/Zincroof/Navaja"
CSS = "8"
TOOLS = "2"  # tools.css and tools.js
TOPICS = ["Choosing an app", "Displays", "Sound", "Power", "Menu bar", "Everyday", "Files", "Mouse", "Privacy"]
# The day each page last really changed. Search engines stop trusting dates that move by themselves.
DATES = {"/": "2026-12-23", "/build": "2026-12-23", "/tools": "2026-12-23"}
esc = lambda text: html.escape(text, quote=True)
apostrophes = lambda text: re.sub(r"(?<=\w)'(?=\w)|(?<=\ws)'(?=\s)", "’", text)


def catalog():
    """The app's own list of tools, so the site never drifts from it."""
    source = (ROOT / "Crisp/Models/FeatureCatalog.swift").read_text()
    pattern = (r'Feature\(id: "([^"]+)", name: String\(localized: "([^"]+)"\), summary: String\(localized: "([^"]+)"\), group: "([^"]+)", tier: \.(\w+), '
               r'priceUSD: (\d+), permission: (nil|String\(localized: "[^"]+"\)), defaultOn: (\w+), shipped: (\w+)\)')
    return [dict(id=i, name=n, summary=s, group=g, tier=t, price=int(p), permission="None" if perm == "nil" else perm.split('"')[1],
                 defaultOn=d == "true", shipped=sh == "true") for i, n, s, g, t, p, perm, d, sh in re.findall(pattern, source)]


def sync_catalog(tools):
    path = SITE / "data/features.json"
    data = json.loads(path.read_text())
    known = {item["id"] for group in data["groups"] for item in group["items"]}
    for tool in tools:
        if tool["id"] in known or not tool["shipped"]:
            for item in (i for g in data["groups"] for i in g["items"] if i["id"] == tool["id"]):
                item.update({k: tool[k] for k in ("name", "summary", "permission")})
            continue
        group = next(g for g in data["groups"] if g["id"] == tool["group"])
        group["items"].append({k: tool[k] for k in ("id", "name", "summary", "tier", "price", "permission", "defaultOn")})
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    return data


def guides():
    found = {}
    for path in sorted((SRC / "guides").glob("*.html")):
        head, body = path.read_text().split("\n---\n", 1)
        meta = dict(line.split(": ", 1) for line in head.splitlines())
        meta = {key: apostrophes(value) for key, value in meta.items()}
        meta["related"] = meta["related"].split(", ")
        found[path.stem] = {**meta, "slug": path.stem, "body": apostrophes(body.strip())}
    return found


def ld(data):
    return '<script type="application/ld+json">' + json.dumps({"@context": "https://schema.org", **data}, ensure_ascii=False).replace("</", "<\\/") + "</script>"


def crumbs(*steps):
    return {"@type": "BreadcrumbList", "itemListElement": [
        {"@type": "ListItem", "position": n, "name": name, "item": URL + path} for n, (name, path) in enumerate(steps, 1)]}


def page(path, title, desc, main, data=None, kind="website", index=True, layout="article", extra=""):
    canonical = f'<link rel="canonical" href="{URL}{path}">\n  <meta property="og:url" content="{URL}{path}">' if index else ""
    robots = "index, follow, max-image-preview:large" if index else "noindex"
    return f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="color-scheme" content="light dark">
  <title>{esc(title)}</title>
  <meta name="description" content="{esc(desc)}">
  <meta name="robots" content="{robots}">
  {canonical}
  <meta property="og:site_name" content="Navaja">
  <meta property="og:title" content="{esc(title)}">
  <meta property="og:description" content="{esc(desc)}">
  <meta property="og:type" content="{kind}">
  <meta property="og:image" content="{URL}/assets/social.png">
  <meta property="og:image:width" content="1280">
  <meta property="og:image:height" content="640">
  <meta name="twitter:card" content="summary_large_image">
  <link rel="icon" type="image/png" sizes="48x48" href="/assets/favicon-48.png">
  <link rel="icon" type="image/png" sizes="192x192" href="/assets/favicon-192.png">
  <link rel="apple-touch-icon" href="/assets/apple-touch-icon.png">
  <link rel="stylesheet" href="/styles.css?v={CSS}">{extra}
  {ld(data) if data else ""}
</head>
<body>
  <header class="topbar">
    <div class="wrap topbar-inner">
      <a class="brand" href="/">
        <picture>
          <source srcset="/assets/icon-dark.png?v=2" media="(prefers-color-scheme: dark)">
          <img src="/assets/icon-light.png?v=2" alt="" width="26" height="26">
        </picture>
        <span>Navaja</span>
      </a>
      <nav class="nav-right" aria-label="Main">
        <a class="nav-link" href="/tools">Tools</a>
        <a class="nav-link" href="/guides/">Guides</a>
        <a class="nav-link" href="{REPO}">GitHub</a>
      </nav>
    </div>
  </header>

  <main class="wrap {layout}">
{main}
  </main>

  <footer class="footer wrap">
    <span class="footer-brand">© 2026 Navaja · <a class="zincroof-link" href="https://zincroof.dev"><img src="/assets/zincroof-logo.png?v=7" alt="" width="16" height="16">Powered by <strong>Zincroof</strong></a></span>
    <div class="footer-links">
      <a href="/">Home</a>
      <a href="/tools">Tools</a>
      <a href="/guides/">Guides</a>
    </div>
  </footer>
</body>
</html>
"""


def guide_page(guide, all_guides):
    path = f"/guides/{guide['slug']}"
    day = guide["date"]
    related = "\n".join(f'        <li><a href="/guides/{slug}">{esc(all_guides[slug]["short"])}</a></li>' for slug in guide["related"])
    main = f"""    <nav class="crumbs" aria-label="Breadcrumb"><a href="/">Navaja</a> / <a href="/guides/">Guides</a></nav>
    <article>
      <h1>{esc(guide["title"])}</h1>
      <p class="answer">{esc(guide["answer"])}</p>
{guide["body"]}
      <aside class="about-app">
        <p><strong>Navaja</strong> is an open source menu bar app for the Mac. We’re still building it, so there’s no download yet. You can <a href="{REPO}">follow it on GitHub</a> or <a href="/tools">see every tool</a>.</p>
      </aside>
      <h2>Related guides</h2>
      <ul>
{related}
      </ul>
      <p class="updated">Updated <time datetime="{day}">{day}</time></p>
    </article>"""
    publisher = {"@type": "Organization", "name": "Zincroof", "url": "https://zincroof.dev/"}
    data = {"@graph": [
        {"@type": "TechArticle", "headline": guide["title"], "description": guide["desc"], "url": URL + path, "mainEntityOfPage": URL + path,
         "image": f"{URL}/assets/social.png", "datePublished": guide.get("published", "2026-12-22"), "dateModified": day, "inLanguage": "en",
         "author": publisher, "publisher": publisher},
        crumbs(("Navaja", "/"), ("Guides", "/guides/"), (guide["short"], path))]}
    return page(path, guide["title"], guide["desc"], main, data, "article")


def guides_index(all_guides):
    parts = []
    for topic in TOPICS:
        items = [g for g in all_guides.values() if g["topic"] == topic]
        if items:
            rows = "\n".join(f'        <li><a href="/guides/{g["slug"]}">{esc(g["short"])}</a><p>{esc(g["desc"])}</p></li>' for g in items)
            parts.append(f'    <section>\n      <h2>{topic}</h2>\n      <ul class="guide-list">\n{rows}\n      </ul>\n    </section>')
    main = """    <h1>Mac guides</h1>
    <p class="lead">How to fix common Mac problems, starting with what macOS can already do.</p>
""" + "\n".join(parts)
    data = {"@graph": [{"@type": "CollectionPage", "name": "Mac guides", "url": URL + "/guides/"}, crumbs(("Navaja", "/"), ("Guides", "/guides/"))]}
    return page("/guides/", "Mac Guides: Displays, Sound, Power and Menu Bar | Navaja",
                "How to fix common Mac problems, such as blurry text on a monitor, a Mac that won’t stay awake, or menu bar icons that disappeared.", main, data)


def tool_sections(tools):
    """The order, wording and icons of the tools page, checked against the app's list."""
    left, sections = {t["id"]: t for t in tools if t["shipped"]}, []
    for line in (SRC / "tools.txt").read_text().splitlines():
        if not line or line.startswith("#"):
            continue
        parts = [part.strip() for part in line.removeprefix("==").split("|")]
        if line.startswith("=="):
            sections.append(dict(zip(("id", "title", "color", "icon"), parts), tools=[]))
        else:
            row = dict(zip(("id", "text", "words", "guide", "icon"), parts))
            sections[-1]["tools"].append({**left.pop(row["id"]), **row, "text": apostrophes(row["text"])})
    if left:
        sys.exit(f"site-src/tools.txt has no line for: {', '.join(left)}")
    return sections


def chip(path):
    return f'<span class="chip" aria-hidden="true"><svg viewBox="0 0 24 24"><path d="{path}"/></svg></span>'


def tools_page(tools, all_guides):
    sections = tool_sections(tools)
    shown = [t for section in sections for t in section["tools"]]
    side, body = [], []
    for section in sections:
        side.append(f'        <li><a href="#{section["id"]}" style="--tint: {section["color"]}">{chip(section["icon"])}<span>{esc(section["title"])}</span><span class="side-count">{len(section["tools"])}</span></a></li>')
        rows = []
        for tool in section["tools"]:
            notes = ([f'Needs {tool["permission"]}'] if tool["permission"] != "None" else []) + ([f'${tool["price"]} add-on'] if tool["tier"] == "addon" else [])
            guide = f' <a href="/guides/{tool["guide"]}">{esc(all_guides[tool["guide"]]["short"])}</a>' if tool["guide"] != "-" else ""
            rows.append(f"""          <li class="tool" id="tool-{tool["id"]}" data-words="{esc(tool["words"])}"{' data-asks' if tool["permission"] != "None" else ""}>
            {chip(tool["icon"])}
            <div><h3>{esc(tool["name"])}</h3><p>{esc(tool["text"])}{guide}</p></div>
            {"".join(f'<span class="note">{esc(note)}</span>' for note in notes)}
          </li>""")
        body.append(f"""        <section class="pane" id="{section["id"]}" style="--tint: {section["color"]}">
          <h2>{esc(section["title"])}</h2>
          <ul class="group">
{chr(10).join(rows)}
          </ul>
        </section>""")
    guide_rows = "\n".join(f'            <li class="tool" data-words=""><div><h3><a href="/guides/{g["slug"]}">{esc(g["short"])}</a></h3><p>{esc(g["desc"])}</p></div></li>' for g in all_guides.values())
    free = sum(t["permission"] == "None" for t in shown)
    asks = "".join(f'<button type="button" data-ask="{esc(words)}">{esc(label)}</button>' for label, words in (
        ("My monitor looks blurry", "blurry monitor"), ("My disk is full", "storage full"), ("Too many menu bar icons", "too many icons"),
        ("What drains my battery?", "battery drain"), ("One app is too loud", "app volume"), ("My mouse double-clicks", "double click")))
    main = f"""    <div class="tools-hero">
      <h1>All tools</h1>
      <p class="subtitle">{len(shown)} tools in one menu bar app. {free} of them don’t need any permission.</p>
      <div class="finder" hidden>
        <label class="search">
          <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M10.500 4a6.500 6.500 0 1 0 0 13 6.500 6.500 0 0 0 0-13zM15.500 15.500L20 20"/></svg>
          <input id="q" type="search" placeholder="Search tools" aria-label="Search the tools" autocomplete="off" spellcheck="false">
        </label>
        <div class="asks" role="group" aria-label="Common problems">{asks}</div>
      </div>
    </div>

    <div class="window">
      <nav class="side" aria-label="Tool groups">
        <ul>
{chr(10).join(side)}
        </ul>
      </nav>
      <div class="content">
        <div class="bar" hidden>
          <p id="found" role="status">{len(shown)} tools</p>
          <label class="switch">No permission needed<input id="quiet" type="checkbox" role="switch"><span aria-hidden="true"></span></label>
        </div>
{chr(10).join(body)}
        <section class="pane" id="guide-results" hidden>
          <h2>Guides</h2>
          <ul class="group">
{guide_rows}
          </ul>
        </section>
        <div class="nothing" hidden>
          <p><strong>No tool matches that.</strong></p>
          <p>Try a simpler word, such as “sound” or “battery”.</p>
          <button type="button" class="btn btn-secondary btn-sm" id="clear">Show every tool</button>
        </div>
      </div>
    </div>

    <div class="tools-end">
      <h2>Choose your tools.</h2>
      <p>You can pick them now and set them up when Navaja is ready to download.</p>
      <div class="actions"><a class="btn btn-primary" href="/build">Build your Navaja</a><a class="btn btn-secondary" href="{REPO}">Follow on GitHub</a></div>
    </div>"""
    return page("/tools", f"All {len(shown)} Navaja Tools for Mac: Displays, Sound, Power and More",
                f"See all {len(shown)} Mac tools in Navaja, what each one does, and which permission it needs, if any.", main,
                {"@graph": [crumbs(("Navaja", "/"), ("Tools", "/tools"))]}, layout="tools",
                extra=f'\n  <link rel="stylesheet" href="/tools.css?v={TOOLS}">\n  <script src="/tools.js?v={TOOLS}" defer></script>')


def missing_page():
    return page("/404", "Page Not Found | Navaja", "This page doesn’t exist.", """    <h1>This page doesn’t exist</h1>
    <p class="lead">It may have moved. Try the <a href="/guides/">guides</a>, the <a href="/tools">list of tools</a> or the <a href="/">home page</a>.</p>""", index=False)


def sitemap(all_guides):
    newest = max(g["date"] for g in all_guides.values())
    pages = {**DATES, "/guides/": newest, **{f"/guides/{s}": g["date"] for s, g in all_guides.items()}}
    rows = "\n".join(f"  <url>\n    <loc>{URL}{path}</loc>\n    <lastmod>{day}</lastmod>\n  </url>" for path, day in pages.items())
    return f'<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n{rows}\n</urlset>\n'


def llms(all_guides):
    rows = "\n".join(f'- [{g["title"]}]({URL}/guides/{s}): {g["desc"]}' for s, g in all_guides.items())
    return f"""# Navaja

> An open source (MIT) menu bar app for Macs with Apple silicon and macOS 14 or later. It has tools for displays, sound, power, windows and privacy, and it works offline. It is still in development, with no download yet.

- [All tools]({URL}/tools)
- [Source code]({REPO})

## Guides

{rows}
"""


def check():
    """Every page needs its own title and description, and every local link a target."""
    problems, titles, descs = [], {}, {}
    exists = lambda path: any((SITE / (path.strip("/") + end)).is_file() for end in ("", ".html", "/index.html")) or path == "/"
    listed = re.findall(r"<loc>(.*?)</loc>", (SITE / "sitemap.xml").read_text())
    for file in sorted(SITE.rglob("*.html")):
        text, name = file.read_text(), str(file.relative_to(SITE))
        get = lambda pattern: next(iter(re.findall(pattern, text, re.S)), None)
        title, desc, canonical = get(r"<title>(.*?)</title>"), get(r'name="description" content="(.*?)"'), get(r'rel="canonical" href="(.*?)"')
        if name != "404.html":
            for value, seen, what, most in ((title, titles, "title", 65), (desc, descs, "description", 165)):
                if not value: problems.append(f"{name}: no {what}")
                elif value in seen: problems.append(f"{name}: same {what} as {seen[value]}")
                elif len(html.unescape(value)) > most: problems.append(f"{name}: {what} has {len(html.unescape(value))} characters")
                seen[value] = name
            if canonical not in listed: problems.append(f"{name}: canonical {canonical} is not in the sitemap")
        if len(re.findall(r"<h1[ >]", text)) != 1: problems.append(f"{name}: needs exactly one h1")
        for block in re.findall(r'application/ld\+json">(.*?)</script>', text, re.S):
            json.loads(block)
        ids = set(re.findall(r'\bid="([^"]+)"', text))
        for link in re.findall(r'(?:href|src|srcset)="([^"]+)"', text):
            target, _, anchor = link.partition("#")
            target = target.split("?")[0]
            if re.match(r"https?:|navaja:|mailto:", link): continue
            if not target and anchor and anchor not in ids: problems.append(f"{name}: no #{anchor}")
            if target and not exists(target.replace("./", "/")): problems.append(f"{name}: broken link {link}")
        if re.search(r"crisp(?![a-z])|didrik", text, re.I): problems.append(f"{name}: names the project this app is based on")
    for url in listed:
        if not exists(url.removeprefix(URL)): problems.append(f"sitemap: {url} has no page")
    print("\n".join(problems) or f"{len(listed)} pages, no problems")
    return not problems


tools, all_guides = catalog(), guides()
data = sync_catalog(tools)
(SITE / "guides").mkdir(exist_ok=True)
for slug, guide in all_guides.items():
    (SITE / f"guides/{slug}.html").write_text(guide_page(guide, all_guides))
(SITE / "guides/index.html").write_text(guides_index(all_guides))
(SITE / "tools.html").write_text(tools_page(tools, all_guides))
(SITE / "404.html").write_text(missing_page())
(SITE / "sitemap.xml").write_text(sitemap(all_guides))
(SITE / "llms.txt").write_text(llms(all_guides))
if "--check" in sys.argv and not check():
    sys.exit(1)
