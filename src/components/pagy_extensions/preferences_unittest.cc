// Copyright 2026 The Pagy Browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#include "components/pagy_extensions/preferences.h"

#include <memory>
#include <string>
#include <vector>

#include "base/scoped_observation.h"
#include "base/test/task_environment.h"
#include "components/bookmarks/browser/base_bookmark_model_observer.h"
#include "components/bookmarks/browser/bookmark_model.h"
#include "components/bookmarks/browser/bookmark_node.h"
#include "components/bookmarks/browser/bookmark_utils.h"
#include "components/bookmarks/common/bookmark_metrics.h"
#include "components/bookmarks/common/bookmark_pref_names.h"
#include "components/bookmarks/test/test_bookmark_client.h"
#include "components/pagy_extensions/install_page.h"
#include "components/sync_preferences/testing_pref_service_syncable.h"
#include "testing/gtest/include/gtest/gtest.h"

namespace pagy_extensions {

namespace {

// Writes down in which order an observer hears about changes.
class EventRecorder : public bookmarks::BaseBookmarkModelObserver {
 public:
  explicit EventRecorder(bookmarks::BookmarkModel* model) {
    observation_.Observe(model);
  }

  const std::vector<std::string>& events() const { return events_; }

  // bookmarks::BaseBookmarkModelObserver:
  void BookmarkModelLoaded(bool ids_reassigned) override {
    events_.push_back("loaded");
  }
  void BookmarkNodeAdded(const bookmarks::BookmarkNode* parent,
                         size_t index,
                         bool added_by_user) override {
    events_.push_back("added");
  }
  void BookmarkModelChanged() override {}

 private:
  std::vector<std::string> events_;
  base::ScopedObservation<bookmarks::BookmarkModel,
                          bookmarks::BookmarkModelObserver>
      observation_{this};
};

class PagyPreferencesTest : public testing::Test {
 public:
  PagyPreferencesTest() {
    bookmarks::RegisterProfilePrefs(prefs_.registry());
    RegisterProfilePrefs(prefs_.registry());
    model_ = bookmarks::TestBookmarkClient::CreateModel();
  }

 protected:
  const bookmarks::BookmarkNode& bar() { return *model_->bookmark_bar_node(); }

  base::test::TaskEnvironment task_environment_;
  sync_preferences::TestingPrefServiceSyncable prefs_;
  std::unique_ptr<bookmarks::BookmarkModel> model_;
};

TEST_F(PagyPreferencesTest, UpdatesAreOffUntilTheUserWantsThem) {
  EXPECT_FALSE(AreUpdatesEnabled(prefs_));
  prefs_.SetBoolean(kUpdateExtensions, true);
  EXPECT_TRUE(AreUpdatesEnabled(prefs_));
}

TEST_F(PagyPreferencesTest, ShowsTheBookmarkBar) {
  EXPECT_TRUE(prefs_.GetBoolean(bookmarks::prefs::kShowBookmarkBar));
}

TEST_F(PagyPreferencesTest, AddsTheBookmarkOnlyOnce) {
  AddDefaultBookmark(*model_, prefs_);
  task_environment_.RunUntilIdle();
  ASSERT_EQ(bar().children().size(), 1u);
  EXPECT_EQ(bar().children()[0]->url(), GURL(kInstallPageUrl));

  AddDefaultBookmark(*model_, prefs_);
  task_environment_.RunUntilIdle();
  EXPECT_EQ(bar().children().size(), 1u);

  model_->Remove(bar().children()[0].get(),
                 bookmarks::metrics::BookmarkEditSource::kUser, FROM_HERE);
  AddDefaultBookmark(*model_, prefs_);
  task_environment_.RunUntilIdle();
  EXPECT_TRUE(bar().children().empty());
}

// The browser crashes if an observer sees the bookmark before it knows that the
// model is loaded.
TEST_F(PagyPreferencesTest, AddsTheBookmarkAfterEverybodyKnowsTheModel) {
  bookmarks::BookmarkModel model(
      std::make_unique<bookmarks::TestBookmarkClient>());
  AddDefaultBookmark(model, prefs_);
  EventRecorder recorder(&model);
  model.LoadEmptyForTest();
  task_environment_.RunUntilIdle();
  EXPECT_EQ(recorder.events(), (std::vector<std::string>{"loaded", "added"}));
}

TEST_F(PagyPreferencesTest, SurvivesAModelThatGoesAway) {
  {
    bookmarks::BookmarkModel model(
        std::make_unique<bookmarks::TestBookmarkClient>());
    AddDefaultBookmark(model, prefs_);
    model.LoadEmptyForTest();
  }
  task_environment_.RunUntilIdle();
  // The next start tries again.
  AddDefaultBookmark(*model_, prefs_);
  task_environment_.RunUntilIdle();
  EXPECT_EQ(bar().children().size(), 1u);
}

}  // namespace

}  // namespace pagy_extensions
