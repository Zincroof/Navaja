// Search and filters for the tools page. Everything runs in the page; nothing you type is sent.
(() => {
  const $ = (id) => document.getElementById(id);
  const search = $("q"), quiet = $("quiet"), found = $("found");
  const guides = $("guide-results"), nothing = document.querySelector(".nothing");
  const links = [...document.querySelectorAll(".side a")];
  const panes = [...document.querySelectorAll(".pane")];
  const ignored = new Set("a an and any app apps can do does for how i in is it mac macbook macos make me my of on one or so the this to too what when with".split(" "));
  const wordsOf = (text) => text.toLowerCase().match(/[\p{L}\p{N}]+/gu) || [];

  const rows = panes.flatMap((pane) => [...pane.querySelectorAll(".tool")].map((row) => ({
    row, pane, isGuide: pane === guides,
    words: wordsOf(`${row.textContent} ${row.dataset.words} ${pane.id} ${pane.firstElementChild.textContent}`),
  })));

  const hits = (words, terms) => terms.filter((term) => words.some((word) => word.startsWith(term))).length;

  function update() {
    const all = wordsOf(search.value);
    const useful = all.filter((word) => !ignored.has(word));
    const terms = useful.length ? useful : all;
    // Rows with every word; when there are none, the ones with the most.
    const scores = rows.map(({ words }) => hits(words, terms));
    const best = Math.max(...scores.filter((_, i) => !rows[i].isGuide));
    let tools = 0, shownGuides = 0;
    rows.forEach(({ row, isGuide }, i) => {
      const matches = !terms.length || (best > 0 && scores[i] >= best) || scores[i] === terms.length;
      row.hidden = !matches || (isGuide ? !terms.length : quiet.checked && "asks" in row.dataset);
      if (!row.hidden) isGuide ? shownGuides++ : tools++;
    });
    for (const pane of panes) {
      const visible = [...pane.querySelectorAll(".tool")].filter((row) => !row.hidden);
      pane.hidden = !visible.length;
      pane.querySelector(".is-first")?.classList.remove("is-first");
      visible[0]?.classList.add("is-first");
      links.find((link) => link.hash === `#${pane.id}`)?.classList.toggle("is-empty", pane.hidden);
    }
    nothing.hidden = tools + shownGuides > 0;
    found.textContent = tools === 1 ? "1 tool" : `${tools} tools`;
    follow();
  }

  function follow() {
    const open = panes.filter((pane) => !pane.hidden && pane !== guides);
    const atEnd = innerHeight + scrollY >= document.documentElement.scrollHeight - 4;
    const now = atEnd ? open.at(-1) : open.findLast((pane) => pane.getBoundingClientRect().top < 150) || open[0];
    for (const link of links) {
      const current = now && link.hash === `#${now.id}`;
      if (current === link.hasAttribute("aria-current")) continue;
      link.toggleAttribute("aria-current", current);
      if (current) {
        link.setAttribute("aria-current", "true");
        const strip = link.closest("ul");
        if (strip.scrollWidth > strip.clientWidth) strip.scrollTo({ left: link.offsetLeft - 60 });
      }
    }
  }

  function clear() {
    search.value = "";
    quiet.checked = false;
    update();
  }

  document.querySelectorAll(".finder, .bar").forEach((part) => { part.hidden = false; });
  search.addEventListener("input", update);
  quiet.addEventListener("change", update);
  $("clear").addEventListener("click", () => { clear(); search.focus(); });
  document.querySelector(".asks").addEventListener("click", (event) => {
    const ask = event.target.dataset.ask;
    if (!ask) return;
    search.value = ask;
    quiet.checked = false;
    update();
    document.querySelector(".window").scrollIntoView({ block: innerWidth < 760 ? "start" : "nearest" });
  });
  // A group the search has hidden comes back when it is clicked.
  for (const link of links) link.addEventListener("click", () => { if (link.classList.contains("is-empty")) clear(); });
  addEventListener("keydown", (event) => {
    if (event.key === "/" && !event.metaKey && !event.ctrlKey && !/INPUT|TEXTAREA/.test(document.activeElement.tagName)) {
      event.preventDefault();
      search.focus();
    }
  });
  let waiting = false;
  addEventListener("scroll", () => {
    if (waiting) return;
    waiting = true;
    requestAnimationFrame(() => { waiting = false; follow(); });
  }, { passive: true });
  search.value = new URLSearchParams(location.search).get("q") || "";
  update();
})();
