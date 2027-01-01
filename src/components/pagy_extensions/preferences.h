// Copyright 2026 The Pagy Browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#ifndef COMPONENTS_PAGY_EXTENSIONS_PREFERENCES_H_
#define COMPONENTS_PAGY_EXTENSIONS_PREFERENCES_H_

class PrefService;

namespace bookmarks {
class BookmarkModel;
}

namespace user_prefs {
class PrefRegistrySyncable;
}

namespace pagy_extensions {

// Whether the browser may ask Google for new versions of the extensions on its
// own. Off unless the user switches it on at chrome://add-extension.
inline constexpr char kUpdateExtensions[] = "pagy.update_extensions";

// Has to run after all other preferences are registered, because it also
// changes the default of the bookmark bar.
void RegisterProfilePrefs(user_prefs::PrefRegistrySyncable* registry);

bool AreUpdatesEnabled(const PrefService& prefs);

// Puts chrome://add-extension on the bookmark bar as soon as `model` is loaded.
// Happens once per profile, so a deleted bookmark does not come back.
// `prefs` has to outlive `model`.
void AddDefaultBookmark(bookmarks::BookmarkModel& model, PrefService& prefs);

}  // namespace pagy_extensions

#endif  // COMPONENTS_PAGY_EXTENSIONS_PREFERENCES_H_
