// Copyright 2026 The mavi-browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#ifndef COMPONENTS_PAGY_ADBLOCK_FILTER_MATCHER_H_
#define COMPONENTS_PAGY_ADBLOCK_FILTER_MATCHER_H_

#include <cstddef>
#include <string_view>

#include "base/containers/span.h"
#include "components/pagy_adblock/pattern_rule.h"

namespace pagy_adblock {

// The matching primitives. They only work on strings and know nothing about
// requests, see request_filter.h for the actual decisions.

// Returns true if `host` or one of its parent domains is in `sorted_hosts`.
// `host` has to be lower case, a trailing dot is ignored.
bool HostMatches(std::string_view host,
                 base::span<const std::string_view> sorted_hosts);

// Returns true if `rule` matches `spec`, a complete lower case URL whose host
// starts at `host_begin` and is `host_length` characters long.
bool PatternMatches(const PatternRule& rule,
                    std::string_view spec,
                    size_t host_begin,
                    size_t host_length);

}  // namespace pagy_adblock

#endif  // COMPONENTS_PAGY_ADBLOCK_FILTER_MATCHER_H_
