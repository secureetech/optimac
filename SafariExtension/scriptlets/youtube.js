(function () {
  "use strict";
  /* SecureeTech Protection - retrait des pubs YouTube (best-effort).
   * YouTube sert ses pubs depuis les memes serveurs que la video : on ne peut pas
   * les bloquer au niveau reseau. On retire donc les blocs de pub des donnees du
   * lecteur (adPlacements / playerAds / adSlots). YouTube modifiant souvent son
   * systeme, cette couche demande un entretien regulier. */
  var AD_KEYS = ["adPlacements", "playerAds", "adSlots", "adBreakHeartbeatParams"];

  function prune(obj, depth) {
    if (!obj || typeof obj !== "object" || depth > 6) return obj;
    try {
      for (var i = 0; i < AD_KEYS.length; i++) {
        if (AD_KEYS[i] in obj) { try { delete obj[AD_KEYS[i]]; } catch (e) {} }
      }
      if (obj.playerResponse) prune(obj.playerResponse, depth + 1);
      if (obj.playerConfig) prune(obj.playerConfig, depth + 1);
    } catch (e) {}
    return obj;
  }

  try {
    var origParse = JSON.parse;
    JSON.parse = function () {
      var r = origParse.apply(this, arguments);
      try {
        if (r && typeof r === "object" &&
            (r.adPlacements || r.playerAds || r.adSlots || r.playerResponse)) {
          prune(r, 0);
        }
      } catch (e) {}
      return r;
    };
  } catch (e) {}

  try {
    var origJson = Response.prototype.json;
    Response.prototype.json = function () {
      return origJson.apply(this, arguments).then(function (data) {
        try { prune(data, 0); } catch (e) {}
        return data;
      });
    };
  } catch (e) {}
})();
