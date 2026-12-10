"use strict";

const params = new URLSearchParams(location.search);
const site = params.get("site") || "";
const reason = params.get("reason") || "";

document.getElementById("site").textContent = site || "site inconnu";

const lead = document.getElementById("lead");
const warn = document.getElementById("warn");

if (reason === "remote") {
  lead.textContent = "Ce site veut vous faire installer un logiciel de prise de contrôle à distance.";
  warn.innerHTML =
    "Si quelqu'un vous a demandé par téléphone d'aller sur ce site, c'est très probablement une <b>arnaque</b>. " +
    "Ne téléchargez rien et raccrochez. En cas de doute, contactez SecureeTech au numéro qui figure sur vos documents.";
} else {
  lead.textContent = "Ce site figure dans votre liste de sites bloqués.";
  warn.innerHTML =
    "L'accès a été bloqué par SecureeTech Protection. Si vous pensez qu'il s'agit d'une erreur, " +
    "contactez votre technicien SecureeTech.";
}

document.getElementById("backBtn").addEventListener("click", () => {
  if (history.length > 1) history.back();
  else location.href = "https://www.google.com";
});
