// Copyright 2026 The mavi-browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#include "components/pagy_adblock/decoy_job.h"

#include <memory>
#include <string>

#include "base/test/task_environment.h"
#include "components/pagy_adblock/request_filter.h"
#include "net/base/net_errors.h"
#include "net/base/network_delegate_impl.h"
#include "net/base/network_handle.h"
#include "net/http/http_response_headers.h"
#include "net/traffic_annotation/network_traffic_annotation_test_helper.h"
#include "net/url_request/url_request.h"
#include "net/url_request/url_request_context.h"
#include "net/url_request/url_request_context_builder.h"
#include "net/url_request/url_request_job.h"
#include "net/url_request/url_request_test_util.h"
#include "testing/gtest/include/gtest/gtest.h"
#include "url/gurl.h"
#include "url/origin.h"

namespace pagy_adblock {
namespace {

constexpr char kGpt[] = "https://securepubads.g.doubleclick.net/tag/js/gpt.js";

// Does the same as the network service.
class DecoyDelegate : public net::NetworkDelegateImpl {
 public:
  int OnBeforeURLRequest(net::URLRequest* request,
                         net::CompletionOnceCallback callback,
                         GURL* new_url) override {
    auto job = CreateDecoyJob(request, request->url());
    if (!job) {
      return net::ERR_BLOCKED_BY_CLIENT;
    }
    net::SetDelegateJob(*request, std::move(job));
    return net::OK;
  }
};

TEST(PagyDecoyTest, OnlyForListedScripts) {
  EXPECT_TRUE(FindDecoy(GURL(kGpt)));
  EXPECT_TRUE(FindDecoy(GURL("https://ads.adthrive.com/abd/abd.js")));
  EXPECT_TRUE(FindDecoy(
      GURL("https://ads.adthrive.com/sites/649ee06b/ads.min.js?cb=17")));
  EXPECT_TRUE(
      FindDecoy(GURL("https://www.googletagmanager.com/gtag/js?id=G-1")));
  EXPECT_TRUE(FindDecoy(GURL("https://html-load.com/sdk.js")));
  EXPECT_TRUE(
      FindDecoy(GURL("https://html-load.com/loader.min.js?x=1")));
  EXPECT_TRUE(
      FindDecoy(GURL("https://content-loader.com/loader.min.js")));
  EXPECT_FALSE(FindDecoy(GURL("https://ad.doubleclick.net/image.png")));
  EXPECT_FALSE(FindDecoy(GURL("https://html-load.cc/script/a.js")));
  EXPECT_FALSE(FindDecoy(GURL("https://news.example/?u=gpt.js")));
}

TEST(PagyDecoyTest, EveryDecoyReplacesABlockedRequest) {
  const url::Origin site = url::Origin::Create(GURL("https://news.example"));
  for (const char* url :
       {kGpt, "https://ads.adthrive.com/abd/abd.js",
        "https://www.googletagservices.com/tag/js/gpt.js",
        "https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js",
        "https://www.google-analytics.com/analytics.js",
        "https://html-load.com/sdk.js",
        "https://html-load.com/loader.min.js",
        "https://content-loader.com/sdk.js"}) {
    EXPECT_TRUE(IsAdRequest(GURL(url), site)) << url;
  }
}

class PagyDecoyJobTest : public testing::Test {
 protected:
  PagyDecoyJobTest() {
    auto builder = net::CreateTestURLRequestContextBuilder();
    builder->set_network_delegate(std::make_unique<DecoyDelegate>());
    context_ = builder->Build();
  }

  std::unique_ptr<net::URLRequest> Load(const char* url,
                                        const char* method = "GET") {
    auto request = context_->CreateRequest(
        GURL(url), net::LOWEST, &delegate_, TRAFFIC_ANNOTATION_FOR_TESTS,
        net::handles::kInvalidNetworkHandle);
    request->set_initiator(url::Origin::Create(GURL("https://news.example")));
    request->set_method(method);
    request->Start();
    delegate_.RunUntilComplete();
    return request;
  }

  base::test::TaskEnvironment task_environment_{
      base::test::TaskEnvironment::MainThreadType::IO};
  std::unique_ptr<net::URLRequestContext> context_;
  net::TestDelegate delegate_;
};

TEST_F(PagyDecoyJobTest, AnswersLikeAServer) {
  auto request = Load(kGpt);
  EXPECT_EQ(net::OK, delegate_.request_status());
  EXPECT_EQ(200, request->GetResponseCode());
  EXPECT_EQ(*FindDecoy(GURL(kGpt)), delegate_.data_received());
  EXPECT_NE(std::string::npos, delegate_.data_received().find("apiReady"));
  EXPECT_TRUE(request->response_headers()->HasHeaderValue(
      "Access-Control-Allow-Origin", "https://news.example"));
  std::string mime_type;
  request->GetMimeType(&mime_type);
  EXPECT_EQ("text/javascript", mime_type);
}

TEST_F(PagyDecoyJobTest, AdShieldLoaderAnswersTheCheck) {
  auto request = Load("https://html-load.com/sdk.js");
  EXPECT_EQ(net::OK, delegate_.request_status());
  EXPECT_EQ(200, request->GetResponseCode());
  EXPECT_NE(std::string::npos, delegate_.data_received().find("_as_req"));
  EXPECT_NE(std::string::npos, delegate_.data_received().find("_as_res"));
}

TEST_F(PagyDecoyJobTest, AnswersHeadWithoutABody) {
  auto request = Load(kGpt, "HEAD");
  EXPECT_EQ(net::OK, delegate_.request_status());
  EXPECT_EQ(200, request->GetResponseCode());
  EXPECT_TRUE(delegate_.data_received().empty());
}

TEST_F(PagyDecoyJobTest, TheRestStaysBlocked) {
  Load("https://ad.doubleclick.net/image.png");
  EXPECT_EQ(net::ERR_BLOCKED_BY_CLIENT, delegate_.request_status());
  EXPECT_TRUE(delegate_.data_received().empty());
}

}  // namespace
}  // namespace pagy_adblock
