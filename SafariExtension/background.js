/* SecureeTech Protection v2 (Safari) - service worker (MV3)
 * - Blocage reseau des pubs/traqueurs : rulesets declarativeNetRequest (AdGuard base, tracking, francais)
 * - Scriptlets cibles (YouTube, france.tv) : lances par scriptlets/inject.js (version Safari)
 * - Blocage prise en main a distance + blacklist client : navigation (repris de la v1)
 * - Verification des liens : jeu de domaines anti-phishing interroge par le content script
 * ------------------------------------------------------------------ */

const WHITELIST = ["secureetech.com"];

const REMOTE_ACCESS_DOMAINS = [
  "anydesk.com", "teamviewer.com", "get.teamviewer.com", "ultraviewer.net",
  "supremocontrol.com", "nanosystems.it", "logmein.com", "goto.com", "gotomypc.com",
  "rustdesk.com", "remotepc.com", "ammyy.com", "aeroadmin.com", "getscreen.me",
  "iperius-remote.com", "showmypc.com", "zoho.com/assist", "assist.zoho.com",
  "quicksupport.net", "splashtop.com", "connectwise.com", "screenconnect.com",
  "dwservice.net", "litemanager.com", "remotedesktop.google.com", "helpwire.app"
];

/* rulesets DNR declares dans le manifest (pub + traqueurs) */
const AD_RULESETS = ["stech_base", "stech_tracking", "stech_french"];

const DEFAULTS = {
  enabled: true,
  blockAds: true,
  blockCookies: true,
  checkLinks: true,
  blockRemote: true,
  blacklist: [],
  threatsToday: 0,
  threatsDate: ""
};

/* --- utilitaires (repris v1) ------------------------------------- */

function todayStr() { return new Date().toISOString().slice(0, 10); }

function getHost(url) {
  try { return new URL(url).hostname.toLowerCase().replace(/^www\./, ""); }
  catch (e) { return ""; }
}

function hostMatches(host, domain) {
  domain = domain.toLowerCase().replace(/^www\./, "").split("/")[0];
  return host === domain || host.endsWith("." + domain);
}

function isWhitelisted(host) { return WHITELIST.some(d => hostMatches(host, d)); }

async function getState() {
  const s = await chrome.storage.local.get(DEFAULTS);
  if (s.threatsDate !== todayStr()) {
    s.threatsToday = 0;
    s.threatsDate = todayStr();
    await chrome.storage.local.set({ threatsToday: 0, threatsDate: s.threatsDate });
  }
  return s;
}

async function bumpCounter() {
  const s = await getState();
  await chrome.storage.local.set({ threatsToday: (s.threatsToday || 0) + 1 });
}

function blockReason(host, s) {
  if (!host || !s.enabled) return null;
  if (isWhitelisted(host)) return null;
  for (const d of (s.blacklist || [])) if (d && hostMatches(host, d)) return "blacklist";
  if (s.blockRemote) for (const d of REMOTE_ACCESS_DOMAINS) if (hostMatches(host, d)) return "remote";
  return null;
}

/* --- blocage reseau : activer/desactiver les rulesets DNR -------- */

async function syncRulesets(s) {
  const on = s.enabled && s.blockAds;
  try {
    await chrome.declarativeNetRequest.updateEnabledRulesets(
      on ? { enableRulesetIds: AD_RULESETS } : { disableRulesetIds: AD_RULESETS }
    );
  } catch (e) { /* ignore */ }
}

async function reconcile() {
  const s = await getState();
  await syncRulesets(s);
}

/* --- verification des liens : jeu de domaines anti-phishing ------ */

let PHISH = null;
async function loadPhish() {
  if (PHISH) return PHISH;
  try {
    const r = await fetch(chrome.runtime.getURL("scriptlets/phishing-domains.json"));
    PHISH = new Set(await r.json());
  } catch (e) { PHISH = new Set(); }
  return PHISH;
}

function hostFlagged(set, host) {
  host = (host || "").toLowerCase().replace(/^www\./, "");
  if (!host) return false;
  if (set.has(host)) return true;
  const parts = host.split(".");
  for (let i = 1; i < parts.length - 1; i++) {
    if (set.has(parts.slice(i).join("."))) return true;
  }
  return false;
}

/* --- initialisation ---------------------------------------------- */

chrome.runtime.onInstalled.addListener(async () => {
  const cur = await chrome.storage.local.get(DEFAULTS);
  await chrome.storage.local.set({ ...DEFAULTS, ...cur, threatsDate: todayStr() });
  reconcile();
});

chrome.runtime.onStartup.addListener(reconcile);

/* reconcilie si les toggles pub/protection changent (quelle que soit la source) */
chrome.storage.onChanged.addListener((changes, area) => {
  if (area !== "local") return;
  if ("enabled" in changes || "blockAds" in changes) reconcile();
});

/* --- blocage de navigation (prise en main a distance + blacklist) */

chrome.webNavigation.onBeforeNavigate.addListener(async (details) => {
  if (details.frameId !== 0) return;
  const host = getHost(details.url);
  if (!host) return;
  const s = await getState();
  const reason = blockReason(host, s);
  if (!reason) return;
  await bumpCounter();
  const target = chrome.runtime.getURL(
    "block/block.html?site=" + encodeURIComponent(host) + "&reason=" + reason
  );
  chrome.tabs.update(details.tabId, { url: target });
});

/* --- API pour le popup et le content script ---------------------- */

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  (async () => {
    if (msg.type === "getState") {
      sendResponse(await getState());

    } else if (msg.type === "setToggle") {
      await chrome.storage.local.set({ [msg.key]: msg.value });
      sendResponse({ ok: true });

    } else if (msg.type === "addBlacklist") {
      const s = await getState();
      const d = (msg.domain || "").trim().toLowerCase()
        .replace(/^https?:\/\//, "").replace(/^www\./, "").replace(/\/.*$/, "");
      if (!d || !d.includes(".")) { sendResponse({ ok: false, error: "invalide" }); return; }
      const list = s.blacklist || [];
      if (!list.includes(d)) list.push(d);
      await chrome.storage.local.set({ blacklist: list });
      sendResponse({ ok: true, blacklist: list });

    } else if (msg.type === "removeBlacklist") {
      const s = await getState();
      const list = (s.blacklist || []).filter(x => x !== msg.domain);
      await chrome.storage.local.set({ blacklist: list });
      sendResponse({ ok: true, blacklist: list });

    } else if (msg.type === "checkLinks") {
      const set = await loadPhish();
      const flagged = (msg.hosts || []).filter(h => hostFlagged(set, h));
      sendResponse({ flagged });
    }
  })();
  return true;
});
