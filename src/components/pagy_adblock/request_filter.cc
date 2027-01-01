// Copyright 2026 The mavi-browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#include "components/pagy_adblock/request_filter.h"

#include <algorithm>

#include "base/strings/strcat.h"
#include "base/strings/string_util.h"
#include "components/pagy_adblock/filter_data.h"
#include "components/pagy_adblock/filter_matcher.h"
#include "net/base/isolation_info.h"
#include "net/base/network_anonymization_key.h"
#include "net/base/registry_controlled_domains/registry_controlled_domain.h"
#include "net/base/schemeful_site.h"
#include "net/url_request/url_request.h"
#include "url/gurl.h"
#include "url/origin.h"
#include "url/scheme_host_port.h"
#include "url/url_constants.h"

namespace pagy_adblock {

namespace {

namespace rcd = net::registry_controlled_domains;

static_assert(std::ranges::is_sorted(data::kBlockedHosts));
static_assert(std::ranges::is_sorted(data::kAllowedHosts));
static_assert(std::ranges::is_sorted(data::kGoogleHosts));

// Schemes of the browser's own pages. Spelled out here because the constants
// live in //content, which the network service must not depend on.
constexpr std::string_view kBrowserPageSchemes[] = {
    "chrome",
    "chrome-search",
    "chrome-untrusted",
    "devtools",
};

bool IsWebUrl(const GURL& url) {
  return url.SchemeIsHTTPOrHTTPS() || url.SchemeIsWSOrWSS();
}

bool IsOnFilterList(const GURL& url) {
  const std::string_view host = url.host();
  bool blocked = HostMatches(host, data::kBlockedHosts);

  if constexpr (!data::kPatternRules.empty()) {
    const std::string spec = base::ToLowerASCII(url.possibly_invalid_spec());
    const size_t host_begin = url.parsed_for_possibly_invalid_spec().host.begin;
    for (const PatternRule& rule : data::kPatternRules) {
      if (blocked && !rule.is_exception) {
        continue;
      }
      if (PatternMatches(rule, spec, host_begin, host.size())) {
        if (rule.is_exception) {
          return false;
        }
        blocked = true;
      }
    }
  }

  return blocked && !HostMatches(host, data::kAllowedHosts);
}

}  // namespace

bool IsGoogleHost(std::string_view host) {
  if (HostMatches(host, data::kGoogleHosts)) {
    return true;
  }
  // google.com, google.de, google.co.uk and so on.
  return rcd::GetDomainAndRegistry(host, rcd::EXCLUDE_PRIVATE_REGISTRIES)
      .starts_with("google.");
}

bool IsAdRequest(const GURL& url, const url::Origin& top_frame_origin) {
  if (!IsWebUrl(url) || !IsOnFilterList(url)) {
    return false;
  }
  // Sandboxed pages have an opaque origin, use the site they came from. If
  // there is none the request cannot be first-party.
  const url::SchemeHostPort& top_frame =
      top_frame_origin.GetTupleOrPrecursorTupleIfOpaque();
  return !top_frame.IsValid() ||
         !rcd::SameDomainOrHost(url, top_frame.GetURL(),
                                rcd::INCLUDE_PRIVATE_REGISTRIES);
}

std::optional<std::string_view> FindDecoy(const GURL& url) {
  const std::string spec = base::ToLowerASCII(url.possibly_invalid_spec());
  const size_t host_begin = url.parsed_for_possibly_invalid_spec().host.begin;
  for (const DecoyRule& rule : data::kDecoyRules) {
    if (PatternMatches(rule.match, spec, host_begin, url.host().size())) {
      return rule.script;
    }
  }
  return std::nullopt;
}

bool HasAdAlias(const base::flat_set<std::string>& dns_aliases,
                const url::Origin& top_frame_origin) {
  return std::ranges::any_of(dns_aliases, [&](const std::string& alias) {
    const GURL url(base::StrCat({"https://", alias, "/"}));
    return url.is_valid() && IsAdRequest(url, top_frame_origin);
  });
}

std::optional<url::Origin> GetTopFrameOriginForFiltering(
    const net::URLRequest& request) {
  const net::IsolationInfo& isolation_info = request.isolation_info();
  if (isolation_info.IsMainFrameRequest()) {
    return std::nullopt;
  }

  std::optional<url::Origin> origin = isolation_info.top_frame_origin();
  if (!origin) {
    origin = request.initiator();
  }
  if (!origin) {
    return std::nullopt;
  }

  // Leave extensions and the browser's own pages alone.
  const url::SchemeHostPort& tuple = origin->GetTupleOrPrecursorTupleIfOpaque();
  if (tuple.IsValid() && tuple.scheme() != url::kHttpScheme &&
      tuple.scheme() != url::kHttpsScheme &&
      tuple.scheme() != url::kFileScheme) {
    return std::nullopt;
  }
  return origin;
}

bool IsBrowserInternalRequest(const net::URLRequest& request) {
  if (request.isolation_info().request_type() !=
      net::IsolationInfo::RequestType::kOther) {
    return false;  // A page or a frame is being opened.
  }
  const std::optional<url::Origin>& initiator = request.initiator();
  return !initiator ||
         std::ranges::contains(
             kBrowserPageSchemes,
             initiator->GetTupleOrPrecursorTupleIfOpaque().scheme());
}

bool ShouldBlockPreconnect(const GURL& url,
                           const net::NetworkAnonymizationKey& key,
                           bool adblock_enabled) {
  const std::optional<net::SchemefulSite>& site = key.GetTopFrameSite();
  if (!site || site->opaque()) {
    return IsGoogleHost(url.host());
  }
  const GURL site_url = site->GetURL();
  if (!site_url.SchemeIsHTTPOrHTTPS()) {
    return IsGoogleHost(url.host());
  }
  return adblock_enabled && IsAdRequest(url, url::Origin::Create(site_url));
}

}  // namespace pagy_adblock
