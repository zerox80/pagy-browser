// Stands in for the Ad-Shield loader. Sites that use it check with a message
// that the loader is there and show their ad blocker window if nobody answers.
// This answers that check, so the page stays usable without Ad-Shield.
(function () {
  'use strict';
  window.addEventListener('message', function (event) {
    const data = event.data;
    if (typeof data === 'string' && data.endsWith('_as_req')) {
      window.postMessage(data.slice(0, -7) + '_as_res', '*');
    }
  });
  // Some pages queue commands for the Ad-Shield API.
  window.adshield = window.adshield || {cmd: []};
})();
