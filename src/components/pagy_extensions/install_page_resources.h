// Copyright 2026 The Pagy Browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#ifndef COMPONENTS_PAGY_EXTENSIONS_INSTALL_PAGE_RESOURCES_H_
#define COMPONENTS_PAGY_EXTENSIONS_INSTALL_PAGE_RESOURCES_H_

namespace pagy_extensions {

inline constexpr char kPageHtml[] = R"HTML(<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Add extension</title>
<link rel="stylesheet" href="page.css">
<script src="page.js" defer></script>
</head>
<body>
<main>
<h1>Add extension</h1>
<form id="form">
<input id="link" type="text" autofocus autocomplete="off" spellcheck="false"
    placeholder="Link from the Chrome Web Store"
    aria-label="Link from the Chrome Web Store">
<button>Install</button>
</form>
<p id="status" role="status"></p>
<label><input id="updates" type="checkbox" UPDATES_STATE>
Update automatically</label>
<p class="hint">Regularly asks Google for new versions.</p>
<a href="https://chromewebstore.google.com/" target="_blank" rel="noopener noreferrer">Open the Web Store</a>
</main>
</body>
</html>
)HTML";

inline constexpr char kPageCss[] = R"CSS(
:root {
  color-scheme: light dark;
  --page: light-dark(#eef2f0, #1a1f1d);
  --card: light-dark(#fbfcfb, #232a27);
  --line: light-dark(#c9d3ce, #43504a);
  --text: light-dark(#1f2b27, #e6ece9);
  --hint: light-dark(#47574f, #b4c2bb);
  --accent: light-dark(#3a6655, #9cc7b5);
  --accent-text: light-dark(#ffffff, #14211b);
}
* { box-sizing: border-box; }
body { background: var(--page); color: var(--text);
  font: 18px/1.5 system-ui, sans-serif; margin: 0; padding: 12vh 20px 20px; }
main { background: var(--card); border: 1px solid var(--line);
  border-radius: 16px; margin: 0 auto; max-width: 620px; padding: 36px; }
h1 { font-size: 28px; font-weight: 600; line-height: 1.2; margin: 0 0 24px; }
form { display: flex; flex-wrap: wrap; gap: 12px; }
#link { background: var(--page); border: 1px solid var(--line);
  border-radius: 10px; color: inherit; flex: 1 1 260px; font: inherit;
  min-width: 0; padding: 12px 14px; }
#link::placeholder { color: var(--hint); opacity: 1; }
button { background: var(--accent); border: 0; border-radius: 10px;
  color: var(--accent-text); cursor: pointer; font: inherit; font-weight: 600;
  padding: 12px 22px; }
button:hover { filter: brightness(1.08); }
:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
#status { margin: 12px 0 20px; min-height: 1.5em; }
#status.error { color: light-dark(#8c3b32, #efb4ab); }
label { align-items: center; display: flex; gap: 12px; }
#updates { accent-color: var(--accent); height: 20px; margin: 0; width: 20px; }
.hint { color: var(--hint); font-size: 16px; margin: 2px 0 24px 32px; }
a { color: var(--accent); }
)CSS";

inline constexpr char kPageJs[] = R"JS('use strict';

const link = document.getElementById('link');
const status = document.getElementById('status');
const updates = document.getElementById('updates');

// Returns the ID of the extension or null. Accepts links to the new and the old
// store and the bare ID.
function findId(text) {
  const value = text.trim();
  if (/^[a-p]{32}$/.test(value)) {
    return value;
  }
  let url;
  try {
    url = new URL(value.includes('://') ? value : 'https://' + value);
  } catch {
    return null;
  }
  const isStore = url.hostname === 'chromewebstore.google.com' ||
      (url.hostname === 'chrome.google.com' &&
       url.pathname.startsWith('/webstore/'));
  const id = url.pathname.split('/').find(part => /^[a-p]{32}$/.test(part));
  return isStore && id ? id : null;
}

function getDownloadUrl(id) {
  const version = navigator.userAgent.match(/Chrome\/([\d.]+)/)[1];
  const url = new URL('https://clients2.google.com/service/update2/crx');
  url.searchParams.set('response', 'redirect');
  url.searchParams.set('acceptformat', 'crx2,crx3');
  url.searchParams.set('prodversion', version);
  url.searchParams.set('x', `id=${id}&installsource=ondemand&uc`);
  return url.href;
}

let timer = 0;
document.getElementById('form').addEventListener('submit', event => {
  event.preventDefault();
  clearTimeout(timer);
  const id = findId(link.value);
  status.classList.toggle('error', !id);
  status.textContent = id ? 'Loading from Google …' :
                            'This is not a link to an extension.';
  if (!id) {
    return;
  }
  // The page stays open, because the answer is a download.
  location.href = getDownloadUrl(id);
  timer = setTimeout(() => {
    status.textContent =
        'The browser did not ask? Then the extension does not exist.';
  }, 20000);
});

updates.addEventListener('change', () => {
  chrome.send('setUpdatesEnabled', [updates.checked]);
});
)JS";

}  // namespace pagy_extensions

#endif  // COMPONENTS_PAGY_EXTENSIONS_INSTALL_PAGE_RESOURCES_H_
