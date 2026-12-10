"use strict";

const TOGGLES = ["enabled", "blockAds", "blockCookies", "checkLinks", "blockRemote"];

function send(msg) {
  return new Promise((resolve) => chrome.runtime.sendMessage(msg, resolve));
}

function renderBlacklist(list) {
  const ul = document.getElementById("blList");
  ul.innerHTML = "";
  if (!list || list.length === 0) {
    const li = document.createElement("div");
    li.className = "bl-empty";
    li.textContent = "Aucun site ajouté pour l'instant.";
    ul.appendChild(li);
    return;
  }
  for (const domain of list) {
    const li = document.createElement("li");
    const span = document.createElement("span");
    const ico = document.createElement("i");
    ico.className = "ico ico-world";
    const txt = document.createElement("span");
    txt.textContent = domain;
    txt.style.cssText = "display:inline;";
    span.appendChild(ico);
    span.appendChild(txt);
    const del = document.createElement("i");
    del.className = "ico ico-trash";
    del.title = "Retirer";
    del.addEventListener("click", async () => {
      const res = await send({ type: "removeBlacklist", domain });
      if (res && res.ok) renderBlacklist(res.blacklist);
    });
    li.appendChild(span);
    li.appendChild(del);
    ul.appendChild(li);
  }
}

function applyStatus(s) {
  const line = document.getElementById("statusLine");
  document.body.classList.toggle("disabled", !s.enabled);
  if (s.enabled) { line.textContent = "Vous êtes protégé"; line.classList.remove("off"); }
  else { line.textContent = "Protection désactivée"; line.classList.add("off"); }
}

async function init() {
  const s = await send({ type: "getState" });

  for (const key of TOGGLES) {
    const el = document.getElementById("tg-" + key);
    if (!el) continue;
    el.checked = !!s[key];
    el.addEventListener("change", async () => {
      await send({ type: "setToggle", key, value: el.checked });
      if (key === "enabled") applyStatus({ enabled: el.checked });
    });
  }

  document.getElementById("counter").textContent = s.threatsToday || 0;
  renderBlacklist(s.blacklist || []);
  applyStatus(s);

  const form = document.getElementById("blForm");
  const input = document.getElementById("blInput");
  const err = document.getElementById("blError");

  input.addEventListener("input", () => { err.textContent = ""; });

  form.addEventListener("submit", async (e) => {
    e.preventDefault();
    const val = input.value.trim();
    if (!val) { err.textContent = "Entrez un site."; return; }
    const res = await send({ type: "addBlacklist", domain: val });
    if (res && res.ok) {
      input.value = "";
      err.textContent = "";
      renderBlacklist(res.blacklist);
    } else {
      err.textContent = "Adresse invalide (ex. exemple-arnaque.com).";
    }
  });
}

document.addEventListener("DOMContentLoaded", init);
