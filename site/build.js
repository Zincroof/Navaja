(() => {
  const suiteGrid = document.getElementById("suiteGrid");
  const toolGroups = document.getElementById("toolGroups");
  const selectedCountLabel = document.getElementById("selectedCountLabel");
  const dockCount = document.getElementById("dockCount");
  const dockPermissions = document.getElementById("dockPermissions");
  const dockPrice = document.getElementById("dockPrice");
  const buildBtn = document.getElementById("buildBtn");
  const resetBuilder = document.getElementById("resetBuilder");
  const setupDialog = document.getElementById("setupDialog");
  const setupSummary = document.getElementById("setupSummary");
  const setupLinkCode = document.getElementById("setupLinkCode");
  const copySetupBtn = document.getElementById("copySetupBtn");
  const setupFeedback = document.getElementById("setupFeedback");

  let catalog = null;
  let allItems = new Map();
  let selected = new Set();
  let activeSuiteId = null;

  function renderSuites() {
    suiteGrid.textContent = "";
    for (const suite of catalog.suites) {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "suite-card" + (activeSuiteId === suite.id ? " is-active" : "");
      btn.setAttribute("aria-pressed", String(activeSuiteId === suite.id));

      const title = document.createElement("span");
      title.className = "suite-name";
      title.textContent = suite.name;

      const tagline = document.createElement("span");
      tagline.className = "suite-tagline";
      tagline.textContent = suite.tagline;

      btn.append(title, tagline);
      btn.addEventListener("click", () => {
        activeSuiteId = suite.id;
        selected = new Set(suite.features.filter((id) => allItems.has(id)));
        renderSuites();
        syncCheckboxes();
        updateSummary();
      });
      suiteGrid.appendChild(btn);
    }
  }

  function renderGroups() {
    toolGroups.textContent = "";
    for (const group of catalog.groups) {
      const section = document.createElement("div");
      section.className = "tool-group";

      const heading = document.createElement("h3");
      heading.className = "tool-group-title";
      heading.textContent = group.name;
      section.appendChild(heading);

      const list = document.createElement("div");
      list.className = "tool-list";

      for (const item of group.items) {
        const label = document.createElement("label");
        label.className = "tool-row";

        const input = document.createElement("input");
        input.type = "checkbox";
        input.value = item.id;
        input.checked = selected.has(item.id);
        input.addEventListener("change", () => {
          if (input.checked) {
            selected.add(item.id);
          } else {
            selected.delete(item.id);
          }
          activeSuiteId = null;
          renderSuites();
          updateSummary();
        });

        const body = document.createElement("div");
        body.className = "tool-body";

        const top = document.createElement("div");
        top.className = "tool-top";

        const name = document.createElement("span");
        name.className = "tool-name";
        name.textContent = item.name;

        const badges = document.createElement("span");
        badges.className = "tool-badges";

        if (item.permission && item.permission !== "None") {
          const perm = document.createElement("span");
          perm.className = "tool-perm";
          perm.textContent = item.permission;
          badges.appendChild(perm);
        }

        const price = document.createElement("span");
        price.className = "tool-price" + (item.tier === "addon" ? " is-addon" : "");
        price.textContent = item.tier === "addon" ? `$${item.price}` : "Free";
        badges.appendChild(price);

        top.append(name, badges);

        const summary = document.createElement("span");
        summary.className = "tool-summary";
        summary.textContent = item.summary;

        body.append(top, summary);
        label.append(input, body);
        list.appendChild(label);
      }

      section.appendChild(list);
      toolGroups.appendChild(section);
    }
  }

  function syncCheckboxes() {
    for (const input of toolGroups.querySelectorAll('input[type="checkbox"]')) {
      input.checked = selected.has(input.value);
    }
  }

  function computeSummary() {
    let total = 0;
    let addonCount = 0;
    const perms = new Set();
    for (const id of selected) {
      const item = allItems.get(id);
      if (!item) continue;
      if (item.tier === "addon") {
        total += item.price;
        addonCount += 1;
      }
      if (item.permission && item.permission !== "None") {
        perms.add(item.permission);
      }
    }
    return { count: selected.size, total, addonCount, perms: Array.from(perms) };
  }

  function updateSummary() {
    const { count, total, addonCount, perms } = computeSummary();
    const label = count === 1 ? "1 tool" : `${count} tools`;
    selectedCountLabel.textContent = `${count} selected`;
    dockCount.textContent = label;
    dockPermissions.textContent =
      perms.length === 0 ? "No permissions needed" : `Needs: ${perms.join(", ")}`;
    dockPrice.textContent = total === 0 ? "Free" : `$${total} one-time`;
    buildBtn.textContent = total === 0 ? "Generate setup link" : `Preview unlock ($${total})`;
    buildBtn.disabled = count === 0;
    if (addonCount > 0 && total > 0) {
      buildBtn.title = "Paid add-ons will unlock via offline Ed25519 token at launch.";
    } else {
      buildBtn.title = "";
    }
  }

  function openSetupDialog() {
    const { count, total, addonCount } = computeSummary();
    const ids = Array.from(selected).join(",");
    const deepLink = `navaja://configure?enable=${ids}`;
    setupLinkCode.textContent = deepLink;
    setupFeedback.textContent = "";

    if (total === 0) {
      setupSummary.textContent = `${count} free tool${count === 1 ? "" : "s"} selected. Paste or open this link once Navaja is installed to turn on only what you picked.`;
    } else {
      setupSummary.textContent = `${count} tool${count === 1 ? "" : "s"} selected (${addonCount} paid add-on${addonCount === 1 ? "" : "s"}, $${total} one-time). At launch this link will include your signed offline license token.`;
    }

    if (typeof setupDialog.showModal === "function") {
      setupDialog.showModal();
    }
  }

  resetBuilder.addEventListener("click", () => {
    activeSuiteId = null;
    selected = new Set();
    for (const [id, item] of allItems.entries()) {
      if (item.defaultOn) selected.add(id);
    }
    renderSuites();
    syncCheckboxes();
    updateSummary();
  });

  buildBtn.addEventListener("click", openSetupDialog);

  copySetupBtn.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(setupLinkCode.textContent || "");
      setupFeedback.textContent = "Copied setup link.";
    } catch {
      setupFeedback.textContent = "Select the link above to copy.";
    }
  });

  for (const closeBtn of setupDialog.querySelectorAll("[data-close-dialog]")) {
    closeBtn.addEventListener("click", () => setupDialog.close());
  }

  setupDialog.addEventListener("click", (event) => {
    if (event.target === setupDialog) setupDialog.close();
  });

  fetch("./data/features.json")
    .then((res) => res.json())
    .then((data) => {
      catalog = data;
      allItems = new Map();
      for (const group of data.groups) {
        for (const item of group.items) {
          allItems.set(item.id, item);
          if (item.defaultOn) selected.add(item.id);
        }
      }
      renderSuites();
      renderGroups();
      updateSummary();
    })
    .catch(() => {
      selectedCountLabel.textContent = "Could not load feature catalog.";
    });
})();
