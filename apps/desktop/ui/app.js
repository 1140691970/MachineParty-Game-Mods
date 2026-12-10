import * as bridge from "./bridge.js";
import { MESSAGES, pickLoc } from "./i18n.js";

const state = {
  lang: localStorage.getItem("mpgm-lang") || "zh-CN",
  catalog: null,
  gameRoot: localStorage.getItem("mpgm-game-root") || "",
  status: null,
  lastRepairError: null,
  maxPlayers: 12,
  disabledSet: new Set(),
  search: "",
  category: "all",
  author: "all",
  showCovers: localStorage.getItem("mpgm-show-covers") !== "0",
  busy: false,
  detecting: true,
  progressText: "",
  launchingBannerActive: false,
};

let launchPollTimer = null;
let launchPollDeadline = 0;
let runningPollTimer = null;

function stopLaunchPoll() {
  if (launchPollTimer !== null) {
    clearInterval(launchPollTimer);
    launchPollTimer = null;
  }
  state.launchingBannerActive = false;
}

function stopRunningPoll() {
  if (runningPollTimer !== null) {
    clearInterval(runningPollTimer);
    runningPollTimer = null;
  }
}

function startRunningPoll() {
  if (runningPollTimer !== null) return;
  runningPollTimer = setInterval(async () => {
    if (!state.gameRoot || !state.status?.gameRunning) {
      stopRunningPoll();
      return;
    }
    if (state.busy || state.detecting) return;
    await refreshGameStatus();
  }, 2000);
}

function startLaunchPoll() {
  stopLaunchPoll();
  state.launchingBannerActive = true;
  launchPollDeadline = Date.now() + 60000;
  launchPollTimer = setInterval(async () => {
    if (!state.launchingBannerActive || !state.gameRoot || Date.now() > launchPollDeadline) {
      stopLaunchPoll();
      return;
    }
    if (state.busy) return;
    await refreshGameStatus();
  }, 1500);
}

function formatProgressText(payload) {
  const m = t();
  const pct = Math.max(0, Math.min(100, Number(payload?.percent ?? 0)));
  switch (payload?.stage) {
    case "checking":
      return m.progressChecking;
    case "backup":
      return m.progressBackup(pct);
    case "patching":
      return m.progressPatching;
    case "verifying":
      return m.progressVerifying(pct);
    case "syncingMods":
      return m.progressSyncingMods(pct);
    case "finishing":
      return m.progressFinishing;
    default:
      return m.working;
  }
}

const REPAIRABLE_ERRORS = new Set([
  "gameUpdatedOrModified",
  "restoreVerifyFailed",
  "restoreCorrupt",
  "externalLoaderPresent",
  "otherModsDetected",
]);

const $ = (id) => document.getElementById(id);

function t() {
  return MESSAGES[state.lang] || MESSAGES["zh-CN"];
}

function showBanner(type, text, opts = {}) {
  if (!opts.isLaunch) {
    stopLaunchPoll();
  } else {
    state.launchingBannerActive = true;
  }
  const el = $("feedbackBanner");
  el.className = `banner ${type}`;
  el.textContent = text;
}

function clearBanner() {
  stopLaunchPoll();
  $("feedbackBanner").className = "banner hidden";
}

function translateError(err) {
  const key = String(err || "");
  return t().errors[key] || key;
}

function syncCoverToggleUi() {
  const m = t();
  const btn = $("btnToggleCovers");
  const grid = $("gamesGrid");
  if (grid) {
    grid.classList.toggle("covers-hidden", !state.showCovers);
  }
  if (btn) {
    btn.textContent = state.showCovers ? m.hideCoversBtn : m.showCoversBtn;
    btn.setAttribute("aria-pressed", String(!state.showCovers));
    btn.classList.toggle("active", !state.showCovers);
  }
}

function renderStaticText() {
  const m = t();
  document.documentElement.lang = state.lang;
  $("brandSub").textContent = m.brandSub;
  $("heroTitle").textContent = m.heroTitle;
  $("heroDesc").textContent = m.heroDesc;
  $("pathLabel").textContent = m.pathLabel;
  $("btnDetect").textContent = m.detect;
  $("btnPickFolder").textContent = m.pickFolder;
  $("capacityLabel").textContent = m.capacityLabel;
  $("coreSectionTitle").textContent = m.coreSectionTitle;
  $("coreSectionMeta").textContent = m.coreSectionMeta;
  $("gamesSectionTitle").textContent = m.gamesSectionTitle;
  $("btnImportMod").textContent = m.importModBtn;
  $("gameSearch").placeholder = m.searchPlaceholder;
  $("footerNote").textContent = m.footerNote;
  $("authorLabel").textContent = m.authorLabel;
  $("btnSteamRepairText").textContent = m.steamRepairBtn;
  $("btnAlertSteamRepair").textContent = m.steamRepairBtn;
  $("btnAlertRecheck").textContent = m.recheckBtn;
  $("repairDetectedLabel").textContent = m.repairDetectedLabel;
  $("runningAlertTitle").textContent = m.runningTitle;
  $("runningAlertDesc").textContent = m.runningDesc;
  $("btnForceCloseGame").textContent = m.forceCloseGameBtn;
  $("btnRunningRecheck").textContent = m.recheckBtn;
  syncCoverToggleUi();

  document.querySelectorAll(".lang-btn").forEach((btn) => {
    btn.classList.toggle("active", btn.dataset.lang === state.lang);
  });
}

function renderStatus() {
  const m = t();
  const s = state.status;
  const pill = $("statusPill");
  const text = $("statusText");
  const repairErr = state.lastRepairError;
  const showRepair =
    Boolean(s?.validGame && (s.needsSteamRepair || s.otherModsDetected)) || Boolean(repairErr);
  const isMismatch =
    s?.pckIntegrity === "mismatchOrModified" ||
    repairErr === "gameUpdatedOrModified" ||
    repairErr === "restoreVerifyFailed" ||
    repairErr === "restoreCorrupt";

  $("gamePathValue").textContent = state.gameRoot || m.noGameFound;
  $("capacityBadge").textContent = `${state.maxPlayers} ${m.playersUnit}`;

  if (state.detecting) {
    pill.className = "status-pill";
    text.textContent = m.statusDetecting;
  } else if (!s || !s.validGame) {
    pill.className = "status-pill warning";
    text.textContent = m.statusInvalid;
  } else if (s.gameRunning) {
    pill.className = "status-pill warning";
    text.textContent = m.statusRunning;
  } else if (s.pckIntegrity === "mismatchOrModified" || repairErr === "gameUpdatedOrModified") {
    pill.className = "status-pill warning";
    text.textContent = m.statusModified;
  } else if (s.pckIntegrity === "otherModDetected" || s.otherModsDetected) {
    pill.className = "status-pill warning";
    text.textContent = m.statusOtherMods;
  } else if (s.installed) {
    pill.className = "status-pill installed";
    text.textContent = `${m.statusInstalled} (v${s.suiteVersion || "0.0.3"})`;
  } else {
    pill.className = "status-pill ready";
    text.textContent = m.statusReady;
  }

  if (s?.gameRunning && state.launchingBannerActive) {
    clearBanner();
  }

  const showRunning = Boolean(s?.validGame && s.gameRunning);
  if (showRunning) {
    startRunningPoll();
  } else {
    stopRunningPoll();
  }

  const locked = state.busy || state.detecting;
  const canAct = Boolean(s?.validGame) && !s?.gameRunning && !locked;
  const repairDisabled = locked || Boolean(s?.gameRunning);
  $("btnInstall").disabled = !canAct;
  $("btnRestore").disabled = !canAct || !s?.loaderInstalled;
  $("btnLaunch").disabled = !Boolean(s?.validGame) || locked;
  $("btnImportMod").disabled = !canAct;
  $("btnDetect").disabled = locked;
  $("btnPickFolder").disabled = locked;
  $("btnSteamRepair").classList.remove("hidden");
  $("btnSteamRepair").disabled = repairDisabled;
  $("repairAlert").classList.toggle("hidden", !showRepair);
  $("btnAlertSteamRepair").disabled = repairDisabled;
  $("btnAlertRecheck").disabled = locked;
  $("runningAlert").classList.toggle("hidden", !showRunning);
  $("btnForceCloseGame").disabled = locked;
  $("btnRunningRecheck").disabled = locked;
  $("btnInstallText").textContent = state.busy
    ? state.progressText || m.working
    : s?.installed
      ? m.reinstallBtn
      : m.installBtn;
  $("btnRestoreText").textContent = state.busy ? m.working : m.restoreBtn;
  $("btnLaunchText").textContent = m.launchBtn;

  if (showRepair) {
    $("repairAlertTitle").textContent = isMismatch ? m.repairTitleMismatch : m.repairTitleOtherMods;
    $("repairAlertDesc").textContent = m.repairDesc;
    const conflicts = s?.detectedConflicts || [];
    $("repairAlertDetectedWrap").classList.toggle("hidden", conflicts.length === 0);
    $("repairAlertList").innerHTML = conflicts
      .map((item) => `<span class="tag tag-conflict">${escapeHtml(item)}</span>`)
      .join("");
  } else {
    $("repairAlertDetectedWrap").classList.add("hidden");
    $("repairAlertList").innerHTML = "";
  }
}

function renderAuthorRow(item, m) {
  if (!item?.author) return "";
  return `<div class="card-author-row">
    <span class="card-author-label">${escapeHtml(m.authorPrefix)}</span>
    ${
      item.authorUrl
        ? `<a class="card-author-link js-author-link" href="${escapeHtml(item.authorUrl)}" title="${escapeHtml(m.openRepoHint)}: ${escapeHtml(item.authorUrl)}">${escapeHtml(item.author)} ↗</a>`
        : `<span class="card-author-name">${escapeHtml(item.author)}</span>`
    }
  </div>`;
}

function bindAuthorLink(card, url) {
  const authorLink = card.querySelector(".js-author-link");
  if (authorLink && url) {
    authorLink.addEventListener("click", async (e) => {
      e.preventDefault();
      try {
        await bridge.openExternalUrl(url);
      } catch (err) {
        showBanner("error", translateError(err));
      }
    });
  }
}

function renderCoreModules() {
  const m = t();
  const grid = $("coreGrid");
  grid.innerHTML = "";
  for (const mod of state.catalog?.coreModules || []) {
    const enabled = !state.disabledSet.has(mod.id);
    const card = document.createElement("article");
    card.className = "core-card";
    card.innerHTML = `
      <div>
        <div class="card-top">
          <div class="card-title">${escapeHtml(pickLoc(mod.name, state.lang))}</div>
          <span class="card-version">v${escapeHtml(mod.version)}</span>
        </div>
        <p class="card-summary">${escapeHtml(pickLoc(mod.summary, state.lang))}</p>
      </div>
      <div>
        ${renderAuthorRow(mod, m)}
        <div class="card-footer">
          <span class="tag">${mod.required ? escapeHtml(m.requiredTag) : escapeHtml(mod.id)}</span>
          ${
            mod.required
              ? `<span class="tag">${escapeHtml(m.enabled)}</span>`
              : `<label class="toggle"><input type="checkbox" ${enabled ? "checked" : ""} /><span>${escapeHtml(enabled ? m.enabled : m.disabled)}</span></label>`
          }
        </div>
      </div>
    `;
    const checkbox = card.querySelector("input[type=checkbox]");
    if (checkbox) {
      checkbox.addEventListener("change", () => handleToggle(mod.id, checkbox.checked, checkbox));
    }
    bindAuthorLink(card, mod.authorUrl);
    grid.appendChild(card);
  }
}

function renderCategoryPills() {
  const m = t();
  const categories = [
    { id: "all", label: m.catAll },
    { id: "race", label: m.catRace },
    { id: "survival", label: m.catSurvival },
    { id: "party", label: m.catParty },
  ];
  const container = $("categoryPills");
  container.innerHTML = "";
  for (const cat of categories) {
    const btn = document.createElement("button");
    btn.className = `pill-btn ${state.category === cat.id ? "active" : ""}`;
    btn.textContent = cat.label;
    btn.addEventListener("click", () => {
      state.category = cat.id;
      renderCategoryPills();
      renderGames();
    });
    container.appendChild(btn);
  }
}

function renderAuthorFilter() {
  const sel = $("authorFilter");
  if (!sel) return;
  const m = t();
  sel.setAttribute("aria-label", m.authorFilterLabel);
  const games = state.catalog?.games || [];
  const otherAuthors = Array.from(
    new Set(games.map((g) => g.author).filter((a) => a && a !== "kk"))
  ).sort((a, b) => a.localeCompare(b));
  const hasKk = games.some((g) => g.author === "kk");
  const hasCommunity = (state.status?.externalMods || []).length > 0;

  const options = [{ value: "all", label: m.authorAll }];
  if (hasKk) {
    options.push({ value: "kk", label: `${m.authorPrefix}kk` });
  }
  for (const a of otherAuthors) {
    options.push({ value: a, label: `${m.authorPrefix}${a}` });
  }
  if (hasCommunity) {
    options.push({ value: "__community__", label: m.authorCommunity });
  }

  const validValues = new Set(options.map((o) => o.value));
  if (!validValues.has(state.author)) {
    state.author = "all";
  }

  sel.innerHTML = "";
  for (const opt of options) {
    const o = document.createElement("option");
    o.value = opt.value;
    o.textContent = opt.label;
    sel.appendChild(o);
  }
  sel.value = state.author;
}

function escapeHtml(text) {
  return String(text ?? "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
}

function renderGames() {
  const m = t();
  const q = state.search.trim().toLowerCase();
  const builtinGames = (state.catalog?.games || []).map((g) => ({ ...g, isExternal: false }));
  const externalGames = (state.status?.externalMods || []).map((ext) => ({
    id: ext.id,
    version: ext.version,
    category: "party",
    minPlayers: 1,
    maxPlayers: state.maxPlayers || 12,
    tags: ["community", ext.id],
    name: { "zh-CN": ext.name, "zh-TW": ext.name, en: ext.name },
    summary: { "zh-CN": m.communityTag, "zh-TW": m.communityTag, en: m.communityTag },
    controls: { "zh-CN": ext.folder, "zh-TW": ext.folder, en: ext.folder },
    isExternal: true,
  }));
  const allGames = [...builtinGames, ...externalGames];
  const filtered = allGames.filter((g) => {
    if (state.category !== "all" && g.category !== state.category) return false;
    if (state.author === "__community__") {
      if (!g.isExternal) return false;
    } else if (state.author !== "all") {
      if (g.isExternal || g.author !== state.author) return false;
    }
    if (!q) return true;
    const hay = [
      g.id,
      g.author || "",
      pickLoc(g.name, state.lang),
      pickLoc(g.summary, state.lang),
      ...(g.tags || []),
    ]
      .join(" ")
      .toLowerCase();
    return hay.includes(q);
  });

  $("gamesCountMeta").textContent = m.gamesCount(filtered.length);
  const grid = $("gamesGrid");
  grid.innerHTML = "";

  for (const g of filtered) {
    const enabled = !state.disabledSet.has(g.id);
    const titleText = pickLoc(g.name, state.lang);
    const summaryText = pickLoc(g.summary, state.lang);
    const controlsText = g.isExternal ? g.id : m.controlsPrefix + pickLoc(g.controls, state.lang);
    const coverHtml = g.cover
      ? `<img class="game-cover" src="${escapeHtml(g.cover)}" alt="${escapeHtml(titleText)}" loading="lazy" decoding="async" />`
      : `<div class="game-cover-fallback"><span>${escapeHtml(titleText)}</span></div>`;
    const authorHtml = renderAuthorRow(g, m);

    const card = document.createElement("article");
    card.className = "game-card";
    card.innerHTML = `
      <div class="game-cover-wrap">
        ${coverHtml}
        <span class="card-version game-cover-version">v${escapeHtml(g.version)}</span>
      </div>
      <div class="game-card-body">
        <div>
          <div class="card-top">
            <div class="card-title">${escapeHtml(titleText)}</div>
            <span class="card-version card-version-inline">v${escapeHtml(g.version)}</span>
          </div>
          <p class="card-summary">${escapeHtml(summaryText)}</p>
          <p class="card-summary card-controls">${escapeHtml(controlsText)}</p>
        </div>
        <div>
          ${authorHtml}
          <div class="card-footer">
            <div class="tag-row">
              <span class="tag">${g.isExternal ? escapeHtml(m.communityTag) : `${g.minPlayers}-${g.maxPlayers}${escapeHtml(m.playersUnit)}`}</span>
              ${g.isExternal ? `<button class="btn btn-ghost btn-sm js-remove">${escapeHtml(m.removeBtn)}</button>` : `<span class="tag">${escapeHtml(g.category)}</span>`}
            </div>
            <label class="toggle">
              <input type="checkbox" ${enabled ? "checked" : ""} />
              <span>${escapeHtml(enabled ? m.enabled : m.disabled)}</span>
            </label>
          </div>
        </div>
      </div>
    `;
    const checkbox = card.querySelector("input[type=checkbox]");
    checkbox.addEventListener("change", () => handleToggle(g.id, checkbox.checked, checkbox));
    bindAuthorLink(card, g.authorUrl);
    const rmBtn = card.querySelector(".js-remove");
    if (rmBtn) {
      rmBtn.addEventListener("click", async () => {
        if (!state.gameRoot || state.busy) return;
        state.busy = true;
        renderStatus();
        try {
          state.status = await bridge.removeExternalMod(state.gameRoot, g.id);
          state.disabledSet = new Set(state.status.disabledMods || []);
          renderGames();
          showBanner("info", m.removeSuccess);
        } catch (e) {
          showBanner("error", translateError(e));
        } finally {
          state.busy = false;
          renderStatus();
        }
      });
    }
    grid.appendChild(card);
  }
}

async function handleToggle(modId, enabled, checkboxEl = null) {
  const prevDisabled = state.disabledSet.has(modId);
  if (enabled) state.disabledSet.delete(modId);
  else state.disabledSet.add(modId);
  if (checkboxEl) {
    const labelSpan = checkboxEl.nextElementSibling;
    if (labelSpan) {
      const m = t();
      labelSpan.textContent = enabled ? m.enabled : m.disabled;
    }
  } else {
    renderCoreModules();
    renderGames();
  }
  if (state.status?.installed && state.gameRoot) {
    try {
      state.status = await bridge.toggleModEnabled(state.gameRoot, modId, enabled);
      state.disabledSet = new Set(state.status.disabledMods || []);
    } catch (e) {
      if (prevDisabled) state.disabledSet.add(modId);
      else state.disabledSet.delete(modId);
      if (checkboxEl) {
        checkboxEl.checked = !prevDisabled;
        const labelSpan = checkboxEl.nextElementSibling;
        if (labelSpan) {
          const m = t();
          labelSpan.textContent = !prevDisabled ? m.enabled : m.disabled;
        }
      } else {
        renderCoreModules();
        renderGames();
      }
      showBanner("error", translateError(e));
    }
  }
}

async function refreshGameStatus() {
  if (!state.gameRoot) {
    state.status = null;
    renderStatus();
    return;
  }
  try {
    state.status = await bridge.inspectGame(state.gameRoot);
    state.maxPlayers = state.status?.maxPlayers || state.catalog?.defaultMaxPlayers || 12;
    if (state.status?.installed) {
      state.disabledSet = new Set(state.status.disabledMods || []);
    }
  } catch (e) {
    state.status = null;
    showBanner("error", translateError(e));
  }
  renderCoreModules();
  renderAuthorFilter();
  renderGames();
  renderStatus();
}

async function autoDetectGame() {
  clearBanner();
  state.lastRepairError = null;
  state.detecting = true;
  renderStatus();
  try {
    const detected = await bridge.detectGames();
    if (detected.length > 0) {
      state.gameRoot = detected[0];
      localStorage.setItem("mpgm-game-root", state.gameRoot);
    } else {
      state.gameRoot = "";
      localStorage.removeItem("mpgm-game-root");
    }
    state.detecting = false;
    await refreshGameStatus();
  } catch (e) {
    state.detecting = false;
    state.status = null;
    renderStatus();
    showBanner("error", translateError(e));
  }
}

async function handleSteamRepair() {
  if (state.busy) return;
  clearBanner();
  state.busy = true;
  renderStatus();
  try {
    const res = await bridge.repairGameViaSteam(state.gameRoot || "");
    if (res && res.status) {
      state.status = res.status;
      if (state.status.installed) {
        state.disabledSet = new Set(state.status.disabledMods || []);
      } else {
        state.disabledSet.clear();
      }
    }
    const stillNeedsRepair = Boolean(
      state.status?.needsSteamRepair || state.status?.otherModsDetected
    );
    if (res?.steamLaunched) {
      showBanner("info", t().steamRepairLaunched);
    } else if (!stillNeedsRepair) {
      state.lastRepairError = null;
      showBanner("success", t().repairCleanedSuccess);
    } else {
      showBanner("info", t().steamRepairLaunched);
    }
  } catch (e) {
    showBanner("error", translateError(e));
  } finally {
    state.busy = false;
    renderCoreModules();
    renderGames();
    renderStatus();
  }
}

async function boot() {
  state.catalog = await bridge.getCatalog();
  state.maxPlayers = state.catalog.defaultMaxPlayers || 12;
  $("suiteVersionLabel").textContent = `v${state.catalog.suiteVersion || "0.0.3"}`;

  renderStaticText();
  renderStatus();
  renderAuthorFilter();
  renderCategoryPills();
  renderCoreModules();
  renderGames();

  document.querySelectorAll(".lang-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.lang = btn.dataset.lang;
      localStorage.setItem("mpgm-lang", state.lang);
      renderStaticText();
      renderAuthorFilter();
      renderCategoryPills();
      renderCoreModules();
      renderGames();
      renderStatus();
    });
  });

  $("authorFilter").addEventListener("change", (e) => {
    state.author = e.target.value || "all";
    renderGames();
  });

  let searchTimer = null;
  $("gameSearch").addEventListener("input", (e) => {
    state.search = e.target.value;
    if (searchTimer) clearTimeout(searchTimer);
    searchTimer = setTimeout(() => {
      searchTimer = null;
      renderGames();
    }, 120);
  });

  $("btnDetect").addEventListener("click", autoDetectGame);

  $("authorLink").addEventListener("click", async (e) => {
    e.preventDefault();
    try {
      await bridge.openAuthorUrl();
    } catch (err) {
      showBanner("error", translateError(err));
    }
  });

  $("btnPickFolder").addEventListener("click", async () => {
    clearBanner();
    state.lastRepairError = null;
    const chosen = await bridge.pickGameFolder();
    if (chosen) {
      state.gameRoot = chosen;
      localStorage.setItem("mpgm-game-root", chosen);
      await refreshGameStatus();
    }
  });

  $("btnSteamRepair").addEventListener("click", handleSteamRepair);
  $("btnAlertSteamRepair").addEventListener("click", handleSteamRepair);
  $("btnAlertRecheck").addEventListener("click", async () => {
    state.lastRepairError = null;
    clearBanner();
    await refreshGameStatus();
  });

  $("btnForceCloseGame").addEventListener("click", async () => {
    if (!state.gameRoot || state.busy) return;
    clearBanner();
    state.busy = true;
    renderStatus();
    try {
      state.status = await bridge.closeGame(state.gameRoot);
      if (state.status?.installed) {
        state.disabledSet = new Set(state.status.disabledMods || []);
      }
      if (!state.status?.gameRunning) {
        showBanner("success", t().closeGameSuccess);
      }
    } catch (e) {
      showBanner("error", translateError(e));
    } finally {
      state.busy = false;
      renderCoreModules();
      renderGames();
      renderStatus();
    }
  });

  $("btnRunningRecheck").addEventListener("click", async () => {
    clearBanner();
    await refreshGameStatus();
  });

  $("btnInstall").addEventListener("click", async () => {
    if (!state.gameRoot) return;
    clearBanner();
    state.busy = true;
    state.progressText = t().progressChecking;
    renderStatus();
    try {
      state.status = await bridge.installGameSuite(
        state.gameRoot,
        state.maxPlayers,
        Array.from(state.disabledSet)
      );
      state.disabledSet = new Set(state.status?.disabledMods || []);
      state.lastRepairError = null;
      showBanner("success", t().installSuccess);
    } catch (e) {
      const key = String(e || "");
      if (REPAIRABLE_ERRORS.has(key)) {
        state.lastRepairError = key;
        await refreshGameStatus();
      }
      showBanner("error", translateError(e));
    } finally {
      state.busy = false;
      state.progressText = "";
      renderCoreModules();
      renderGames();
      renderStatus();
    }
  });

  $("btnRestore").addEventListener("click", async () => {
    if (!state.gameRoot) return;
    clearBanner();
    state.busy = true;
    renderStatus();
    try {
      state.status = await bridge.restoreGameVanilla(state.gameRoot);
      state.disabledSet.clear();
      state.lastRepairError = null;
      showBanner("success", t().restoreSuccess);
    } catch (e) {
      const key = String(e || "");
      if (REPAIRABLE_ERRORS.has(key)) {
        state.lastRepairError = key;
        await refreshGameStatus();
      }
      showBanner("error", translateError(e));
    } finally {
      state.busy = false;
      renderCoreModules();
      renderGames();
      renderStatus();
    }
  });

  $("btnLaunch").addEventListener("click", async () => {
    if (!state.gameRoot) return;
    clearBanner();
    try {
      await bridge.launchGame(state.gameRoot);
      showBanner("info", t().launchSuccess, { isLaunch: true });
      startLaunchPoll();
    } catch (e) {
      showBanner("error", translateError(e));
    }
  });

  $("btnImportMod").addEventListener("click", async () => {
    if (!state.gameRoot || state.busy) return;
    clearBanner();
    const zipPath = await bridge.pickModZip();
    if (!zipPath) return;
    state.busy = true;
    renderStatus();
    try {
      state.status = await bridge.importExternalMod(state.gameRoot, zipPath);
      state.disabledSet = new Set(state.status?.disabledMods || []);
      renderGames();
      showBanner("success", t().importSuccess);
    } catch (e) {
      showBanner("error", translateError(e));
    } finally {
      state.busy = false;
      renderStatus();
    }
  });

  $("btnToggleCovers").addEventListener("click", () => {
    state.showCovers = !state.showCovers;
    localStorage.setItem("mpgm-show-covers", state.showCovers ? "1" : "0");
    syncCoverToggleUi();
  });

  try {
    await bridge.onInstallProgress((payload) => {
      if (!state.busy) return;
      state.progressText = formatProgressText(payload);
      const installBtnText = $("btnInstallText");
      if (installBtnText) {
        installBtnText.textContent = state.progressText;
      }
    });
  } catch {
    // Non-fatal if event listener cannot attach in preview mode.
  }

  try {
    if (state.gameRoot) {
      await refreshGameStatus();
      if (!state.status?.validGame) {
        await autoDetectGame();
      }
    } else {
      await autoDetectGame();
    }
  } finally {
    state.detecting = false;
    renderStatus();
  }

  let focusCooldown = 0;
  window.addEventListener("focus", () => {
    const now = Date.now();
    if (state.busy || now - focusCooldown < 1500) return;
    focusCooldown = now;
    if (state.gameRoot) {
      refreshGameStatus();
    }
  });
}

window.addEventListener("DOMContentLoaded", boot);
