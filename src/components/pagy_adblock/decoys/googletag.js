// Stands in for the ad scripts from Google (gpt.js, adsbygoogle.js) and for ad
// companies that bring them along. All functions exist, but no ad ever comes.
(function () {
  'use strict';
  const nothing = function () {};

  // Runs what the site has queued up and everything it adds later.
  function drain(owner, name) {
    const queue = owner[name];
    const run = function (...jobs) {
      for (const job of jobs) {
        if (typeof job === 'function') {
          try {
            job.call(window);
          } catch (error) {
            console.error(error);
          }
        }
      }
      return jobs.length;
    };
    const live = [];
    live.push = run;
    owner[name] = live;
    if (Array.isArray(queue)) {
      run(...queue);
    }
  }

  // An object with the given functions. `chained` ones return the object.
  function fake(chained, values) {
    const object = {};
    for (const name of chained.split(' ')) {
      object[name] = function () { return object; };
    }
    for (const name of Object.keys(values)) {
      const value = values[name];
      object[name] = typeof value === 'function' ? value
                                                 : function () { return value; };
    }
    return object;
  }

  const slots = [];
  function slot(path, sizes, id) {
    const targeting = new Map();
    const result = fake(
        'addService clearCategoryExclusions defineSizeMapping set ' +
        'setCategoryExclusion setClickUrl setCollapseEmptyDiv setConfig ' +
        'setForceSafeFrame setSafeFrameConfig setSafeFrame updateTargetingFromMap',
        {
          clearTargeting: function (key) {
            key === undefined ? targeting.clear() : targeting.delete(key);
            return result;
          },
          get: null,
          getAdUnitPath: path || '',
          getAttributeKeys: function () { return []; },
          getCategoryExclusions: function () { return []; },
          getConfig: function () { return {}; },
          getHtml: '',
          getResponseInformation: null,
          getServices: function () { return [ads]; },
          getSizes: function () { return []; },
          getSlotElementId: id || '',
          getTargeting: function (key) { return targeting.get(key) || []; },
          getTargetingKeys: function () { return [...targeting.keys()]; },
          setTargeting: function (key, value) {
            targeting.set(key, [].concat(value).map(String));
            return result;
          },
        });
    slots.push(result);
    return result;
  }

  const page = new Map();
  const ads = fake(
      'addEventListener clearCategoryExclusions set setCategoryExclusion ' +
      'setCentering setForceSafeFrame setLocation setPrivacySettings ' +
      'setPublisherProvidedId setRequestNonPersonalizedAds ' +
      'setSafeFrameConfig setTagForChildDirectedTreatment ' +
      'setTagForUnderAgeOfConsent setVideoContent',
      {
        clear: true,
        clearTargeting: function (key) {
          key === undefined ? page.clear() : page.delete(key);
          return ads;
        },
        collapseEmptyDivs: true,
        disableInitialLoad: nothing,
        enableAsyncRendering: true,
        enableLazyLoad: nothing,
        enableSingleRequest: true,
        enableSyncRendering: false,
        enableVideoAds: nothing,
        get: null,
        getAttributeKeys: function () { return []; },
        getName: 'publisher_ads',
        getSlotIdMap: function () { return {}; },
        getSlots: function () { return slots.slice(); },
        getTargeting: function (key) { return page.get(key) || []; },
        getTargetingKeys: function () { return [...page.keys()]; },
        isInitialLoadDisabled: true,
        refresh: nothing,
        removeEventListener: false,
        setTargeting: function (key, value) {
          page.set(key, [].concat(value).map(String));
          return ads;
        },
        updateCorrelator: nothing,
      });

  const googletag = window.googletag = window.googletag || {};
  Object.assign(googletag, {
    apiReady: true,
    companionAds: function () {
      return fake('addEventListener', {
        enableSyncLoading: nothing,
        setRefreshUnfilledSlots: nothing,
      });
    },
    content: function () {
      return fake('addEventListener', {setContent: nothing});
    },
    defineOutOfPageSlot: function (path, id) { return slot(path, [], id); },
    defineSlot: slot,
    destroySlots: function (list) {
      for (const old of list || slots.slice()) {
        const index = slots.indexOf(old);
        if (index !== -1) {
          slots.splice(index, 1);
        }
      }
      return true;
    },
    disablePublisherConsole: nothing,
    display: nothing,
    enableServices: nothing,
    enums: {
      OutOfPageFormat: {
        TOP_ANCHOR: 2,
        BOTTOM_ANCHOR: 3,
        REWARDED: 4,
        INTERSTITIAL: 5,
        GAME_MANUAL_INTERSTITIAL: 7,
        LEFT_SIDE_RAIL: 8,
        RIGHT_SIDE_RAIL: 9,
      },
      TrafficSource: {ORGANIC: 1, PURCHASED: 0},
    },
    getConfig: function () { return {}; },
    getVersion: function () { return '1'; },
    openConsole: nothing,
    pubads: function () { return ads; },
    pubadsReady: true,
    setAdIframeTitle: nothing,
    setConfig: nothing,
    sizeMapping: function () {
      return fake('addSize', {build: function () { return []; }});
    },
  });
  drain(googletag, 'cmd');

  // adsbygoogle.js
  const old = window.adsbygoogle;
  window.adsbygoogle = {
    loaded: true,
    push: function (options) {
      if (options && typeof options.callback === 'function') {
        setTimeout(options.callback);
      }
      return 1;
    },
  };
  if (Array.isArray(old)) {
    old.forEach(window.adsbygoogle.push);
  }

  // Raptive, formerly AdThrive.
  if (window.adthrive) {
    // dokkandb.com looks if these two are there.
    window.adthrive.deployment = window.adthrive.deployment || '';
    window.adthrive.baseUrl = window.adthrive.baseUrl || '';
    drain(window.adthrive, 'cmd');
  }
})();
