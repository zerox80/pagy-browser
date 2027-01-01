// Copyright 2026 The Pagy Browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#include "components/pagy_adblock/request_filter.h"

#include <memory>
#include <optional>

#include "base/test/task_environment.h"
#include "net/base/isolation_info.h"
#include "net/base/network_anonymization_key.h"
#include "net/base/network_handle.h"
#include "net/base/schemeful_site.h"
#include "net/cookies/site_for_cookies.h"
#include "net/traffic_annotation/network_traffic_annotation_test_helper.h"
#include "net/url_request/url_request.h"
#include "net/url_request/url_request_context.h"
#include "net/url_request/url_request_context_builder.h"
#include "net/url_request/url_request_test_util.h"
#include "testing/gtest/include/gtest/gtest.h"
#include "url/gurl.h"
#include "url/origin.h"
#include "url/url_util.h"

namespace pagy_adblock {
namespace {

using RequestType = net::IsolationInfo::RequestType;

url::Origin Site(const char* url) {
  return url::Origin::Create(GURL(url));
}

TEST(PagyRequestFilterTest, BlocksThirdPartyAds) {
  const url::Origin news = Site("https://news.example");
  EXPECT_TRUE(IsAdRequest(GURL("https://doubleclick.net/x"), news));
  EXPECT_TRUE(IsAdRequest(GURL("http://ad.de.doubleclick.net/x"), news));
  EXPECT_TRUE(IsAdRequest(GURL("wss://ws.hotjar.com/x"), news));
  EXPECT_FALSE(IsAdRequest(GURL("https://cdn.news.example/x.js"), news));
  EXPECT_FALSE(IsAdRequest(GURL("https://notdoubleclick.net/x"), news));
  EXPECT_FALSE(IsAdRequest(GURL("data:text/plain,doubleclick.net"), news));
}

TEST(PagyRequestFilterTest, UsesTheExtraList) {
  const url::Origin site = Site("https://u.gg");
  EXPECT_TRUE(IsAdRequest(GURL("https://2.stg.html-load.cc/session/a"), site));
  EXPECT_TRUE(IsAdRequest(GURL("https://a.pub.network/u-gg/prebid.js"), site));
  // Only one folder of these servers, a lot of sites need the rest.
  EXPECT_TRUE(IsAdRequest(
      GURL("https://cdn.jsdelivr.net/gh/ad-shield/e/index.js"), site));
  EXPECT_TRUE(IsAdRequest(
      GURL("https://rawcdn.githack.com/ad-shield/e/refs/heads/main/index.js"),
      site));
  EXPECT_FALSE(IsAdRequest(
      GURL("https://cdn.jsdelivr.net/npm/remixicon@4.6.0/fonts/remixicon.css"),
      site));
}

TEST(PagyRequestFilterTest, LeavesFirstPartyAlone) {
  EXPECT_FALSE(IsAdRequest(GURL("https://static.hotjar.com/a.js"),
                           Site("https://www.hotjar.com")));
  EXPECT_FALSE(IsAdRequest(GURL("https://adservice.google.com/a"),
                           Site("https://www.google.com")));
  EXPECT_TRUE(IsAdRequest(GURL("https://adservice.google.com/a"),
                          Site("https://news.example")));
}

TEST(PagyRequestFilterTest, SandboxedPagesUseTheirPrecursor) {
  EXPECT_TRUE(IsAdRequest(GURL("https://doubleclick.net/x"),
                          Site("https://news.example").DeriveNewOpaqueOrigin()));
  EXPECT_FALSE(IsAdRequest(GURL("https://static.hotjar.com/x"),
                           Site("https://hotjar.com").DeriveNewOpaqueOrigin()));
  EXPECT_TRUE(IsAdRequest(GURL("https://doubleclick.net/x"), url::Origin()));
}

TEST(PagyRequestFilterTest, FindsTrackersBehindCnames) {
  const url::Origin shop = Site("https://www.shop.example");
  EXPECT_TRUE(HasAdAlias({"metrics.shop.example", "shop.example.sc.omtrdc.net"},
                         shop));
  EXPECT_FALSE(HasAdAlias({"www.shop.example", "shop.cdn.example"}, shop));
  EXPECT_FALSE(HasAdAlias({}, shop));
}

TEST(PagyRequestFilterTest, KnowsGoogleHosts) {
  for (const char* host :
       {"google.com", "www.google.de", "accounts.google.co.uk", "dns.google",
        "i.pki.goog", "update.googleapis.com", "redirector.gvt1.com",
        "clients2.google.com", "safebrowsing.googleapis.com", "mtalk.google.com",
        "www.gstatic.com", "optimizationguide-pa.googleapis.com"}) {
    EXPECT_TRUE(IsGoogleHost(host)) << host;
  }
  for (const char* host :
       {"duckduckgo.com", "notgoogle.com", "google.example.com",
        "mygoogleapis.com", "example.com", "localhost", "127.0.0.1", ""}) {
    EXPECT_FALSE(IsGoogleHost(host)) << host;
  }
}

TEST(PagyRequestFilterTest, FiltersPreconnects) {
  const auto news = net::NetworkAnonymizationKey::CreateSameSite(
      net::SchemefulSite(GURL("https://news.example")));
  const GURL ad("https://doubleclick.net");
  const GURL google("https://www.googleapis.com");
  EXPECT_TRUE(ShouldBlockPreconnect(ad, news, true));
  EXPECT_FALSE(ShouldBlockPreconnect(ad, news, false));
  EXPECT_FALSE(ShouldBlockPreconnect(google, news, true));

  const net::NetworkAnonymizationKey empty;
  EXPECT_TRUE(ShouldBlockPreconnect(google, empty, false));
  EXPECT_FALSE(ShouldBlockPreconnect(GURL("https://a.test"), empty, true));
  const auto settings = net::NetworkAnonymizationKey::CreateSameSite(
      net::SchemefulSite(GURL("https://settings.example")));
  EXPECT_FALSE(ShouldBlockPreconnect(google, settings, true));
}

class PagyRequestClassificationTest : public testing::Test {
 protected:
  PagyRequestClassificationTest()
      : context_(net::CreateTestURLRequestContextBuilder()->Build()) {}

  std::unique_ptr<net::URLRequest> MakeRequest(
      const net::IsolationInfo& isolation_info,
      std::optional<url::Origin> initiator) {
    auto request =
        context_->CreateRequest(GURL("https://www.google.com/"), net::LOWEST,
                                &delegate_, TRAFFIC_ANNOTATION_FOR_TESTS,
                                net::handles::kInvalidNetworkHandle);
    request->set_isolation_info(isolation_info);
    request->set_initiator(std::move(initiator));
    return request;
  }

  net::IsolationInfo Info(RequestType type,
                          const url::Origin& top,
                          const url::Origin& frame) {
    return net::IsolationInfo::Create(type, top, frame,
                                      net::SiteForCookies::FromOrigin(top));
  }

  base::test::TaskEnvironment task_environment_{
      base::test::TaskEnvironment::MainThreadType::IO};
  std::unique_ptr<net::URLRequestContext> context_;
  net::TestDelegate delegate_;
};

TEST_F(PagyRequestClassificationTest, BackgroundRequestIsInternal) {
  auto request = MakeRequest(net::IsolationInfo(), std::nullopt);
  EXPECT_TRUE(IsBrowserInternalRequest(*request));
  EXPECT_FALSE(GetTopFrameOriginForFiltering(*request));

  // Services that attach their own origin, like the account code does.
  const url::Origin accounts = Site("https://accounts.google.com");
  request = MakeRequest(Info(RequestType::kOther, accounts, accounts),
                        std::nullopt);
  EXPECT_TRUE(IsBrowserInternalRequest(*request));
}

TEST_F(PagyRequestClassificationTest, BrowserPageIsInternal) {
  url::ScopedSchemeRegistryForTests scoped_registry;
  url::AddStandardScheme("chrome", url::SCHEME_WITH_HOST);
  const url::Origin ntp = Site("chrome://new-tab-page");
  auto request = MakeRequest(Info(RequestType::kOther, ntp, ntp), ntp);
  EXPECT_TRUE(IsBrowserInternalRequest(*request));
}

TEST_F(PagyRequestClassificationTest, WebsiteRequestIsNotInternal) {
  const url::Origin news = Site("https://news.example");
  auto request = MakeRequest(Info(RequestType::kOther, news, news), news);
  EXPECT_FALSE(IsBrowserInternalRequest(*request));
  EXPECT_EQ(news, GetTopFrameOriginForFiltering(*request));
}

TEST_F(PagyRequestClassificationTest, OpeningAPageIsNeverFiltered) {
  const url::Origin google = Site("https://www.google.com");
  auto request = MakeRequest(Info(RequestType::kMainFrame, google, google),
                             std::nullopt);
  EXPECT_FALSE(IsBrowserInternalRequest(*request));
  EXPECT_FALSE(GetTopFrameOriginForFiltering(*request));
}

TEST_F(PagyRequestClassificationTest, FramesAreFilteredByTopFrame) {
  const url::Origin news = Site("https://news.example");
  const url::Origin frame = Site("https://frame.example");
  auto request = MakeRequest(Info(RequestType::kSubFrame, news, frame), news);
  EXPECT_FALSE(IsBrowserInternalRequest(*request));
  EXPECT_EQ(news, GetTopFrameOriginForFiltering(*request));
}

}  // namespace
}  // namespace pagy_adblock
