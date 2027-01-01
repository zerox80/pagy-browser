// Copyright 2026 The mavi-browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#ifndef COMPONENTS_PAGY_ADBLOCK_PATTERN_RULE_H_
#define COMPONENTS_PAGY_ADBLOCK_PATTERN_RULE_H_

#include <string_view>

namespace pagy_adblock {

// Where in the URL a pattern has to start.
enum class PatternAnchor {
  kNone,   // anywhere
  kStart,  // "|":  at the very beginning
  kHost,   // "||": at the host or one of its subdomain labels
};

// A URL pattern in Adblock Plus syntax, lower case. "*" stands for any text,
// "^" for a separator or the end of the URL.
struct PatternRule {
  std::string_view pattern;
  PatternAnchor anchor;
  bool end_anchor;    // pattern ended with "|"
  bool is_exception;  // rule started with "@@"
};

// What a blocked request gets instead of an error, "$redirect=" in the list.
struct DecoyRule {
  PatternRule match;
  std::string_view script;
};

}  // namespace pagy_adblock

#endif  // COMPONENTS_PAGY_ADBLOCK_PATTERN_RULE_H_
