// Copyright 2026 The mavi-browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#include "components/mavi_extensions/preferences.h"

#include <string>
#include <utility>

#include "base/functional/bind.h"
#include "base/location.h"
#include "base/memory/weak_ptr.h"
#include "base/task/sequenced_task_runner.h"
#include "base/values.h"
#include "components/bookmarks/browser/bookmark_model.h"
#include "components/bookmarks/browser/bookmark_model_load_waiter.h"
#include "components/bookmarks/browser/bookmark_node.h"
#include "components/bookmarks/common/bookmark_bar_visibility_state.h"
#include "components/bookmarks/common/bookmark_pref_names.h"
#include "components/mavi_extensions/install_page.h"
#include "components/pref_registry/pref_registry_syncable.h"
#include "components/prefs/pref_service.h"
#include "url/gurl.h"

namespace mavi_extensions {

namespace {

constexpr char kBookmarkAdded[] = "pagy.add_extension_bookmark_added";

void AddBookmarkNow(base::WeakPtr<bookmarks::BookmarkModel> model,
                    PrefService* prefs) {
  if (!model) {
    return;
  }
  const bookmarks::BookmarkNode* bar = model->bookmark_bar_node();
  model->AddURL(bar, bar->children().size(),
                kInstallPageTitle, GURL(kInstallPageUrl));
  prefs->SetBoolean(kBookmarkAdded, true);
}

void AddBookmarkSoon(base::WeakPtr<bookmarks::BookmarkModel> model,
                     PrefService* prefs) {
  // Other observers do not know yet that the model is loaded. They must hear
  // that before they see a new bookmark.
  base::SequencedTaskRunner::GetCurrentDefault()->PostTask(
      FROM_HERE, base::BindOnce(&AddBookmarkNow, std::move(model),
                                base::Unretained(prefs)));
}

}  // namespace

void RegisterProfilePrefs(user_prefs::PrefRegistrySyncable* registry) {
  registry->RegisterBooleanPref(kUpdateExtensions, false);
  registry->RegisterBooleanPref(kBookmarkAdded, false);
  // Without the bar nobody would find the bookmark.
  registry->SetDefaultPrefValue(bookmarks::prefs::kShowBookmarkBar,
                                base::Value(true));
  registry->SetDefaultPrefValue(
      bookmarks::prefs::kBookmarkBarVisibilityState,
      base::Value(static_cast<int>(
          bookmarks::BookmarkBarVisibilityState::kAlwaysShow)));
}

bool AreUpdatesEnabled(const PrefService& prefs) {
  return prefs.GetBoolean(kUpdateExtensions);
}

void AddDefaultBookmark(bookmarks::BookmarkModel& model, PrefService& prefs) {
  if (prefs.GetBoolean(kBookmarkAdded)) {
    return;
  }
  bookmarks::ScheduleCallbackOnBookmarkModelLoad(
      model, base::BindOnce(&AddBookmarkSoon, model.AsWeakPtr(),
                            base::Unretained(&prefs)));
}

}  // namespace mavi_extensions
