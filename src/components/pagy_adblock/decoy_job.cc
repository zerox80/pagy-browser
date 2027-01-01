// Copyright 2026 The mavi-browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#include "components/pagy_adblock/decoy_job.h"

#include <algorithm>
#include <optional>
#include <string>
#include <string_view>

#include "base/containers/span.h"
#include "base/functional/bind.h"
#include "base/location.h"
#include "base/memory/scoped_refptr.h"
#include "base/memory/weak_ptr.h"
#include "base/numerics/safe_conversions.h"
#include "base/strings/strcat.h"
#include "base/strings/string_number_conversions.h"
#include "base/task/single_thread_task_runner.h"
#include "base/time/time.h"
#include "components/pagy_adblock/request_filter.h"
#include "net/base/io_buffer.h"
#include "net/http/http_response_headers.h"
#include "net/http/http_response_info.h"
#include "net/http/http_util.h"
#include "net/url_request/url_request.h"
#include "net/url_request/url_request_job.h"
#include "url/gurl.h"
#include "url/origin.h"

namespace pagy_adblock {

namespace {

class DecoyJob : public net::URLRequestJob {
 public:
  DecoyJob(net::URLRequest* request, std::string_view script)
      : net::URLRequestJob(request),
        script_(script),
        // Some sites only ask with HEAD, the answer to that has no body.
        rest_(request->method() == "HEAD" ? std::string_view() : script) {}

  // net::URLRequestJob:
  void Start() override {
    // Has to answer asynchronously, like the network.
    base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
        FROM_HERE,
        base::BindOnce(&DecoyJob::StartAsync, weak_factory_.GetWeakPtr()));
  }

  void Kill() override {
    weak_factory_.InvalidateWeakPtrs();
    net::URLRequestJob::Kill();
  }

  int ReadRawData(net::IOBuffer* buffer, int buffer_size) override {
    const size_t size =
        std::min(base::checked_cast<size_t>(buffer_size), rest_.size());
    buffer->span().copy_prefix_from(base::as_byte_span(rest_).first(size));
    rest_.remove_prefix(size);
    return base::checked_cast<int>(size);
  }

  void GetResponseInfo(net::HttpResponseInfo* info) override {
    info->request_time = info->response_time = response_time_;
    info->headers = headers_;
  }

  bool GetMimeType(std::string* mime_type) const override {
    return headers_ && headers_->GetMimeType(mime_type);
  }

  int GetResponseCode() const override { return 200; }

 private:
  void StartAsync() {
    // The website may want to read it, so allow that like an ad server would.
    // "no-store", because the user can allow ads at any time.
    const std::optional<url::Origin>& initiator = request()->initiator();
    headers_ = base::MakeRefCounted<net::HttpResponseHeaders>(
        net::HttpUtil::AssembleRawHeaders(base::StrCat(
            {"HTTP/1.1 200 OK\r\n"
             "Content-Type: text/javascript; charset=utf-8\r\n"
             "Content-Length: ",
             base::NumberToString(script_.size()),
             "\r\n"
             "Cache-Control: no-store\r\n"
             "Cross-Origin-Resource-Policy: cross-origin\r\n"
             "Access-Control-Allow-Credentials: true\r\n"
             "Access-Control-Allow-Origin: ",
             initiator ? initiator->Serialize() : "null", "\r\n\r\n"})));
    response_time_ = base::Time::Now();
    set_expected_content_size(base::checked_cast<int64_t>(script_.size()));
    NotifyHeadersComplete();
  }

  const std::string_view script_;
  std::string_view rest_;
  base::Time response_time_;
  scoped_refptr<net::HttpResponseHeaders> headers_;
  base::WeakPtrFactory<DecoyJob> weak_factory_{this};
};

}  // namespace

std::unique_ptr<net::URLRequestJob> CreateDecoyJob(net::URLRequest* request,
                                                   const GURL& url) {
  const std::optional<std::string_view> script = FindDecoy(url);
  if (!script) {
    return nullptr;
  }
  return std::make_unique<DecoyJob>(request, *script);
}

}  // namespace pagy_adblock
