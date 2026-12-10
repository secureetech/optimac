/* SecureeTech Protection (Safari) - lance les scriptlets YouTube / france.tv dans la page
 * avant ses propres scripts (Safari n'execute pas toujours le monde MAIN demande par le service worker). */
(function () {
  "use strict";
  var h = location.hostname;
  var file = /(^|\.)youtube\.com$/.test(h) ? "scriptlets/youtube.js"
           : /(^|\.)(france\.tv|francetvinfo\.fr)$/.test(h) ? "scriptlets/francetv.js" : null;
  if (!file) return;
  chrome.storage.local.get({ enabled: true, blockAds: true }, function (s) {
    if (!s.enabled || !s.blockAds) return;
    try {
      var el = document.createElement("script");
      el.src = chrome.runtime.getURL(file);
      el.onload = function () { el.remove(); };
      (document.head || document.documentElement).appendChild(el);
    } catch (e) {}
  });
})();
