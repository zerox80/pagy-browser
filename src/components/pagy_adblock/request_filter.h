// Copyright 2026 The mavi-browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#ifndef COMPONENTS_PAGY_ADBLOCK_REQUEST_FILTER_H_
#define COMPONENTS_PAGY_ADBLOCK_REQUEST_FILTER_H_

#include <optional>
#include <string>
#include <string_view>

#include "base/containers/flat_set.h"

class GURL;

namespace net {
class NetworkAnonymizationKey;
class URLRequest;
}  // namespace net

namespace url {
class Origin;
}

namespace pagy_adblock {

// Decisions for the network service. Everything here is stateless and works on
// the lists that were compiled into the binary.

// Returns true for hosts run by Google, including google.<country>.
bool IsGoogleHost(std::string_view host);

// Returns true if `url` is on the filter list and does not belong to the site
// `top_frame_origin`. Like in Pagy Blocker only third-party requests count, so
// opening the website of an ad company still works.
bool IsAdRequest(const GURL& url, const url::Origin& top_frame_origin);

// The harmless script that stands in for the ad script at `url`, if there is one.
// Only makes sense if IsAdRequest() returned true.
std::optional<std::string_view> FindDecoy(const GURL& url);

// Same check for the DNS names a host turned out to be an alias of. Catches
// trackers hiding behind a CNAME such as metrics.shop.example.
bool HasAdAlias(const base::flat_set<std::string>& dns_aliases,
                const url::Origin& top_frame_origin);

// The site the user is looking at while `request` is made, or nullopt if the
// request does not belong to a website or is the page itself.
std::optional<url::Origin> GetTopFrameOriginForFiltering(
    const net::URLRequest& request);

// Returns true if the browser itself made the request, as opposed to a website
// or the user opening a page.
bool IsBrowserInternalRequest(const net::URLRequest& request);

// Preconnects carry no request, only the key of the site they are made for.
// `adblock_enabled` is the setting for that site.
bool ShouldBlockPreconnect(const GURL& url,
                           const net::NetworkAnonymizationKey& key,
                           bool adblock_enabled);

}  // namespace pagy_adblock

#endif  // COMPONENTS_PAGY_ADBLOCK_REQUEST_FILTER_H_
