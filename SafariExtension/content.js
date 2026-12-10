"use strict";

/* SecureeTech Protection v2 - content script (monde isole)
 * - Masquage cosmetique des emplacements pub et bannieres cookies
 * - Pastille discrete de verification des liens (vert = rien de signale, rouge = domaine frauduleux)
 * Le blocage reseau est fait par les rulesets DNR ; ici on ne fait que du cosmetique + la pastille. */

const CFG = { enabled: true, blockAds: true, blockCookies: true, checkLinks: true };

const COOKIE_SELECTORS = [
  "#onetrust-banner-sdk", "#onetrust-consent-sdk", ".ot-sdk-container",
  "#cookie-banner", "#cookie-notice", ".cookie-banner", ".cookie-consent",
  "#didomi-host", ".didomi-popup-container", "#cmpbox", ".cmp-container",
  "#tarteaucitronRoot", ".cc-window", "#axeptio_overlay", ".fc-consent-root",
  "#sp_message_container_", "[id^='sp_message_container']"
];

const AD_SELECTORS = [
  'ins.adsbygoogle', 'iframe[src*="doubleclick.net"]', 'iframe[src*="googlesyndication"]',
  'iframe[src*="safeframe"]', '[id^="google_ads_"]', '[id^="div-gpt-ad"]',
  '[class*="ad-banner"]', '[class*="ad-slot"]', '[class*="ad-wrapper"]',
  '[id*="banner-ad"]', '.advertisement', '[data-ad-slot]', '[data-google-query-id]'
];

function hideAll(selectors) {
  for (const sel of selectors) {
    let nodes;
    try { nodes = document.querySelectorAll(sel); } catch (e) { continue; }
    nodes.forEach(el => { try { el.style.setProperty("display", "none", "important"); } catch (e) {} });
  }
}

function send(msg) {
  return new Promise((resolve) => {
    try { chrome.runtime.sendMessage(msg, resolve); } catch (e) { resolve(null); }
  });
}

/* pastille discrete a cote des liens */
async function markLinks() {
  if (!CFG.checkLinks) return;
  const links = Array.prototype.slice.call(
    document.querySelectorAll('a[href^="http"]:not([data-st])')
  );
  if (!links.length) return;

  const byHost = new Map();
  for (const a of links) {
    a.setAttribute("data-st", "1");
    let host;
    try { host = new URL(a.href).hostname; } catch (e) { continue; }
    if (!byHost.has(host)) byHost.set(host, []);
    byHost.get(host).push(a);
  }
  const hosts = Array.from(byHost.keys());
  if (!hosts.length) return;

  let flagged = [];
  const res = await send({ type: "checkLinks", hosts });
  if (res && res.flagged) flagged = res.flagged;
  const bad = new Set(flagged);

  for (const [host, anchors] of byHost) {
    const isBad = bad.has(host);
    for (const a of anchors) {
      a.classList.add(isBad ? "st-link-bad" : "st-link-ok");
      if (!a.getAttribute("title")) {
        a.setAttribute("title", isBad
          ? "⚠ Domaine signalé comme frauduleux — SecureeTech"
          : "Vérifié, rien de signalé — SecureeTech");
      }
    }
  }
}

let pending = false;
function run() {
  if (!CFG.enabled) return;
  if (CFG.blockCookies) hideAll(COOKIE_SELECTORS);
  if (CFG.blockAds) hideAll(AD_SELECTORS);
  markLinks();
}

function scheduleRun() {
  if (pending) return;
  pending = true;
  setTimeout(() => { pending = false; run(); }, 300);
}

chrome.storage.local.get(CFG, (s) => {
  Object.assign(CFG, s);
  run();
  try {
    const obs = new MutationObserver(scheduleRun);
    obs.observe(document.documentElement, { childList: true, subtree: true });
  } catch (e) {}
});

chrome.storage.onChanged.addListener((changes) => {
  for (const k in changes) if (k in CFG) CFG[k] = changes[k].newValue;
});
