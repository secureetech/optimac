(function () {
  "use strict";
  /* SecureeTech Protection - neutralise la pub video france.tv (FreeWheel / fwmrm)
   * Equivaut a la regle AdGuard/uBO : france.tv##+js(prevent-fetch, fwmrm)
   * Injecte en MAIN world a document_start : intercepte l'appel au serveur de pub
   * et renvoie une reponse vide, sans casser la lecture ni declencher d'ecran noir. */
  var BLOCK = /fwmrm\.net|fwmrm|\/ad\/g\/|\/adserver\/|freewheel/i;

  try {
    var origFetch = window.fetch;
    if (typeof origFetch === "function") {
      window.fetch = function (input, init) {
        try {
          var url = (typeof input === "string") ? input : (input && input.url) || "";
          if (url && BLOCK.test(url)) {
            return Promise.resolve(new Response("", {
              status: 200,
              statusText: "OK",
              headers: { "Content-Type": "application/json" }
            }));
          }
        } catch (e) {}
        return origFetch.apply(this, arguments);
      };
    }
  } catch (e) {}
})();
