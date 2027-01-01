// Stands in for Google Analytics and the Tag Manager. Nothing is counted, but
// links and forms that wait for the counting go on.
(function () {
  'use strict';
  function finish(callback) {
    if (typeof callback === 'function') {
      setTimeout(callback);
    }
  }

  // gtag.js and gtm.js
  const layer = window.dataLayer = window.dataLayer || [];
  function handle(item) {
    if (!item || typeof item !== 'object') {
      return;
    }
    finish(item.eventCallback);
    // gtag() passes its arguments on as they are.
    if (item[0] === 'event' && item[2]) {
      finish(item[2].event_callback);
    } else if (item[0] === 'get') {
      const callback = item[3];
      finish(typeof callback === 'function' && function () { callback(''); });
    }
  }
  if (Array.isArray(layer)) {
    layer.slice().forEach(handle);
    layer.push = function (...items) {
      const length = Array.prototype.push.apply(this, items);
      items.forEach(handle);
      return length;
    };
  }

  // analytics.js
  const name = window.GoogleAnalyticsObject || 'ga';
  const queue = window[name] && window[name].q;
  const tracker = {
    get: function () { return ''; },
    send: function () { ga('send', ...arguments); },
    set: function () {},
  };
  function ga(...args) {
    if (typeof args[0] === 'function') {
      const ready = args[0];
      finish(function () { ready(tracker); });
      return;
    }
    const last = args[args.length - 1];
    finish(last && last.hitCallback);
  }
  ga.create = function () { return tracker; };
  ga.getAll = function () { return [tracker]; };
  ga.getByName = function () { return tracker; };
  ga.loaded = true;
  ga.remove = function () {};
  window[name] = ga;
  if (queue) {
    Array.from(queue).forEach(function (args) { ga(...args); });
  }
})();
