// Copyright 2026 The mavi-browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#ifndef COMPONENTS_MAVI_EXTENSIONS_PREFERENCES_H_
#define COMPONENTS_MAVI_EXTENSIONS_PREFERENCES_H_

class PrefService;

namespace bookmarks {
class BookmarkModel;
}

namespace user_prefs {
class PrefRegistrySyncable;
}

namespace mavi_extensions {

// Whether the browser may ask Google for new versions of the extensions on its
// own. Off unless the user switches it on at chrome://add-extension.
// Starts with the old name of the browser, so nobody loses the setting.
inline constexpr char kUpdateExtensions[] = "pagy.update_extensions";

// Has to run after all other preferences are registered, because it also
// changes the default of the bookmark bar.
void RegisterProfilePrefs(user_prefs::PrefRegistrySyncable* registry);

bool AreUpdatesEnabled(const PrefService& prefs);

// Puts chrome://add-extension on the bookmark bar as soon as `model` is loaded.
// Happens once per profile, so a deleted bookmark does not come back.
// `prefs` has to outlive `model`.
void AddDefaultBookmark(bookmarks::BookmarkModel& model, PrefService& prefs);

}  // namespace mavi_extensions

#endif  // COMPONENTS_MAVI_EXTENSIONS_PREFERENCES_H_
