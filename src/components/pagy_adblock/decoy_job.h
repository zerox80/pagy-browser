// Copyright 2026 The mavi-browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#ifndef COMPONENTS_PAGY_ADBLOCK_DECOY_JOB_H_
#define COMPONENTS_PAGY_ADBLOCK_DECOY_JOB_H_

#include <memory>

class GURL;

namespace net {
class URLRequest;
class URLRequestJob;
}  // namespace net

namespace pagy_adblock {

// Some websites refuse to work if an ad script does not load. This returns a
// job that answers `request` with a harmless script from decoys/ and never
// touches the network, or null if there is none for `url`.
std::unique_ptr<net::URLRequestJob> CreateDecoyJob(net::URLRequest* request,
                                                   const GURL& url);

}  // namespace pagy_adblock

#endif  // COMPONENTS_PAGY_ADBLOCK_DECOY_JOB_H_
