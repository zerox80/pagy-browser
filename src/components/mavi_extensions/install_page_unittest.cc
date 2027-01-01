// Copyright 2026 The mavi-browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#include "components/mavi_extensions/install_page.h"

#include <optional>

#include "testing/gtest/include/gtest/gtest.h"
#include "url/gurl.h"
#include "url/origin.h"
#include "url/url_util.h"

namespace mavi_extensions {

namespace {

constexpr char kCrxUrl[] =
    "https://clients2.google.com/service/update2/crx?response=redirect";

class MaviInstallPageTest : public testing::Test {
 public:
  MaviInstallPageTest() {
    url::AddStandardScheme("chrome", url::SCHEME_WITH_HOST);
  }

 private:
  url::ScopedSchemeRegistryForTests scheme_registry_;
};

url::Origin OriginOf(const char* url) {
  return url::Origin::Create(GURL(url));
}

TEST_F(MaviInstallPageTest, AcceptsOwnPage) {
  EXPECT_TRUE(IsInstallPageDownload(OriginOf(kInstallPageUrl), GURL(kCrxUrl)));
}

TEST_F(MaviInstallPageTest, RejectsOtherInitiators) {
  EXPECT_FALSE(IsInstallPageDownload(std::nullopt, GURL(kCrxUrl)));
  for (const char* url :
       {"https://evil.test/", "https://chromewebstore.google.com/",
        "https://add-extension/", "chrome://settings/"}) {
    EXPECT_FALSE(IsInstallPageDownload(OriginOf(url), GURL(kCrxUrl))) << url;
  }
  EXPECT_FALSE(IsInstallPageDownload(
      OriginOf(kInstallPageUrl).DeriveNewOpaqueOrigin(), GURL(kCrxUrl)));
}

TEST_F(MaviInstallPageTest, RejectsOtherSources) {
  for (const char* url :
       {"http://clients2.google.com/service/update2/crx",
        "https://clients2.google.com/service/update2/crx/evil",
        "https://clients2.google.com.evil.test/service/update2/crx",
        "https://evil.test/service/update2/crx", ""}) {
    EXPECT_FALSE(IsInstallPageDownload(OriginOf(kInstallPageUrl), GURL(url)))
        << url;
  }
}

}  // namespace

}  // namespace mavi_extensions
