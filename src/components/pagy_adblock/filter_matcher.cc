// Copyright 2026 The Pagy Browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#include "components/pagy_adblock/filter_matcher.h"

#include <algorithm>

#include "base/strings/string_util.h"

namespace pagy_adblock {

namespace {

// Everything except letters, digits and "_-.%" counts as a separator.
bool IsSeparator(char c) {
  return !base::IsAsciiAlphaNumeric(c) && c != '_' && c != '-' && c != '.' &&
         c != '%';
}

bool CharMatches(char pattern, char text) {
  return pattern == '^' ? IsSeparator(text) : pattern == text;
}

// Matches `pattern` against the beginning of `text`, or against all of it if
// `end_anchor` is set. Only ever backtracks to the last "*", so there is no
// exponential blowup on hostile URLs.
bool GlobMatches(std::string_view pattern,
                 std::string_view text,
                 bool end_anchor) {
  size_t p = 0;
  size_t t = 0;
  size_t star = std::string_view::npos;
  size_t star_text = 0;
  while (true) {
    if (p == pattern.size()) {
      if (!end_anchor || t == text.size()) {
        return true;
      }
    } else if (pattern[p] == '*') {
      star = p++;
      star_text = t;
      continue;
    } else if (t < text.size() && CharMatches(pattern[p], text[t])) {
      ++p;
      ++t;
      continue;
    } else if (t == text.size() && pattern[p] == '^') {
      ++p;
      continue;
    }

    // Mismatch: let the last "*" swallow one more character.
    if (star == std::string_view::npos || star_text == text.size()) {
      return false;
    }
    p = star + 1;
    t = ++star_text;
  }
}

}  // namespace

bool HostMatches(std::string_view host,
                 base::span<const std::string_view> sorted_hosts) {
  // "ads.example." is the same host as "ads.example".
  if (host.ends_with('.')) {
    host.remove_suffix(1);
  }
  while (!host.empty()) {
    if (std::ranges::binary_search(sorted_hosts, host)) {
      return true;
    }
    const size_t dot = host.find('.');
    if (dot == std::string_view::npos) {
      return false;
    }
    host.remove_prefix(dot + 1);
  }
  return false;
}

bool PatternMatches(const PatternRule& rule,
                    std::string_view spec,
                    size_t host_begin,
                    size_t host_length) {
  switch (rule.anchor) {
    case PatternAnchor::kStart:
      return GlobMatches(rule.pattern, spec, rule.end_anchor);

    case PatternAnchor::kHost: {
      const size_t host_end = std::min(host_begin + host_length, spec.size());
      for (size_t i = host_begin; i < host_end; ++i) {
        if ((i == host_begin || spec[i - 1] == '.') &&
            GlobMatches(rule.pattern, spec.substr(i), rule.end_anchor)) {
          return true;
        }
      }
      return false;
    }

    case PatternAnchor::kNone:
      for (size_t i = 0; i < spec.size(); ++i) {
        if (GlobMatches(rule.pattern, spec.substr(i), rule.end_anchor)) {
          return true;
        }
      }
      return false;
  }
}

}  // namespace pagy_adblock
