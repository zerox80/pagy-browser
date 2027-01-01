// Copyright 2026 The Pagy Browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#include "components/pagy_adblock/filter_matcher.h"

#include <array>
#include <string>
#include <string_view>

#include "testing/gtest/include/gtest/gtest.h"
#include "url/gurl.h"

namespace pagy_adblock {
namespace {

constexpr std::array<std::string_view, 4> kHosts = {
    "ads.example",
    "goog",
    "sub.tracker.example",
    "zone.example",
};

bool Matches(std::string_view pattern,
             PatternAnchor anchor,
             std::string_view spec,
             bool end_anchor = false) {
  const GURL url(spec);
  EXPECT_TRUE(url.is_valid()) << spec;
  return PatternMatches({pattern, anchor, end_anchor, false}, url.spec(),
                        url.parsed_for_possibly_invalid_spec().host.begin,
                        url.host().size());
}

TEST(PagyFilterMatcherTest, HostMatchesHostAndSubdomains) {
  EXPECT_TRUE(HostMatches("ads.example", kHosts));
  EXPECT_TRUE(HostMatches("a.b.c.ads.example", kHosts));
  EXPECT_TRUE(HostMatches("sub.tracker.example", kHosts));
  EXPECT_TRUE(HostMatches("www.goog", kHosts));
}

TEST(PagyFilterMatcherTest, HostMatchesOnlyAtLabelBoundaries) {
  EXPECT_FALSE(HostMatches("bads.example", kHosts));
  EXPECT_FALSE(HostMatches("ads.example.org", kHosts));
  EXPECT_FALSE(HostMatches("tracker.example", kHosts));
  EXPECT_FALSE(HostMatches("example", kHosts));
  EXPECT_FALSE(HostMatches("", kHosts));
  EXPECT_FALSE(HostMatches(".", kHosts));
}

TEST(PagyFilterMatcherTest, HostMatchesIgnoresTrailingDot) {
  EXPECT_TRUE(HostMatches("ads.example.", kHosts));
  EXPECT_TRUE(HostMatches("x.ads.example.", kHosts));
}

TEST(PagyFilterMatcherTest, PatternAnywhere) {
  EXPECT_TRUE(
      Matches("/banner/", PatternAnchor::kNone, "https://a.test/banner/1.png"));
  EXPECT_TRUE(Matches("/ad*.js", PatternAnchor::kNone,
                      "https://a.test/x/advert.min.js?v=1"));
  EXPECT_FALSE(
      Matches("/ad*.js", PatternAnchor::kNone, "https://a.test/x/advert.css"));
}

TEST(PagyFilterMatcherTest, PatternAtHost) {
  constexpr auto kHost = PatternAnchor::kHost;
  EXPECT_TRUE(Matches("a.test/ads/", kHost, "https://a.test/ads/1"));
  EXPECT_TRUE(Matches("a.test/ads/", kHost, "https://www.a.test/ads/1"));
  EXPECT_FALSE(Matches("a.test/ads/", kHost, "https://ba.test/ads/1"));
  // The host of an unrelated page must not match inside the path.
  EXPECT_FALSE(Matches("a.test/ads/", kHost, "https://b.test/?u=a.test/ads/1"));
}

TEST(PagyFilterMatcherTest, PatternAtStartAndEnd) {
  constexpr auto kStart = PatternAnchor::kStart;
  EXPECT_TRUE(Matches("http://a.test/", kStart, "http://a.test/x"));
  EXPECT_FALSE(Matches("http://a.test/", kStart, "https://a.test/x"));
  EXPECT_TRUE(Matches(".swf", PatternAnchor::kNone, "https://a.test/x.swf",
                      /*end_anchor=*/true));
  EXPECT_FALSE(Matches(".swf", PatternAnchor::kNone, "https://a.test/x.swf?1",
                       /*end_anchor=*/true));
  // The first ".swf" is not at the end, the second one is.
  EXPECT_TRUE(Matches("a*.swf", PatternAnchor::kNone,
                      "https://a.test/x.swf/y.swf", /*end_anchor=*/true));
}

TEST(PagyFilterMatcherTest, SeparatorMatchesDelimiterOrEnd) {
  constexpr auto kNone = PatternAnchor::kNone;
  EXPECT_TRUE(Matches("/ad^", kNone, "https://a.test/ad?x=1"));
  EXPECT_TRUE(Matches("/ad^", kNone, "https://a.test/ad/x"));
  EXPECT_TRUE(Matches("/ad^", kNone, "https://a.test/ad"));
  EXPECT_FALSE(Matches("/ad^", kNone, "https://a.test/ads"));
  EXPECT_FALSE(Matches("/ad^", kNone, "https://a.test/ad-free"));
}

TEST(PagyFilterMatcherTest, ManyWildcardsStayFast) {
  const std::string spec = "https://a.test/" + std::string(20000, 'a');
  EXPECT_FALSE(Matches("*a*a*a*a*a*a*a*a*b", PatternAnchor::kStart, spec));
}

}  // namespace
}  // namespace pagy_adblock
