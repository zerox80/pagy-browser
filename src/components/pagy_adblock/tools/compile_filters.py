#!/usr/bin/env python3
"""Turns the filter lists into a C++ header that is compiled into the browser.

Runs as a GN action during the build, so there is no list to parse, download or
tamper with at runtime.
"""

import argparse
import os
import re
import sys

HOST_RE = re.compile(
    r"(?=.{1,253}$)[a-z0-9_]([a-z0-9_-]{0,61}[a-z0-9_])?"
    r"(\.[a-z0-9_]([a-z0-9_-]{0,61}[a-z0-9_])?)*")
COSMETIC_RE = re.compile(r"#[@?$%]*#")
# Options that do not change anything here: every rule is third-party only.
NOOP_OPTIONS = {"third-party", "3p", "important", "all"}


class UnsupportedRule(ValueError):
    pass


class FilterList:

    def __init__(self):
        self.blocked_hosts = set()
        self.allowed_hosts = set()
        self.patterns = {}  # (text, anchor, end_anchor, exception) -> None
        self.decoys = {}  # (text, anchor, end_anchor) -> file in decoys/
        self.skipped = []

    def parse(self, text):
        for number, raw in enumerate(text.splitlines(), 1):
            line = raw.strip()
            if not line or line.startswith(("!", "[")):
                continue
            try:
                self._parse_rule(line)
            except UnsupportedRule as error:
                self.skipped.append((number, line, str(error)))

    def _parse_rule(self, line):
        if COSMETIC_RE.search(line):
            raise UnsupportedRule("cosmetic filter")
        rule = line
        exception = rule.startswith("@@")
        if exception:
            rule = rule[2:]
        if len(rule) > 1 and rule.startswith("/") and rule.endswith("/"):
            raise UnsupportedRule("regular expression")

        rule, separator, options = rule.rpartition("$")
        if not separator:
            rule, options = options, ""
        decoy = None
        for option in filter(None, (o.strip().lower()
                                    for o in options.split(","))):
            if option.startswith("redirect=") and not exception:
                decoy = option.removeprefix("redirect=")
            elif option not in NOOP_OPTIONS:
                raise UnsupportedRule(f"option '{option}'")

        rule = rule.lower()
        if not rule.isascii() or any(c.isspace() for c in rule):
            raise UnsupportedRule("not a plain ASCII pattern")

        if not decoy and rule.startswith("||"):
            host = rule[2:].removesuffix("^")
            if HOST_RE.fullmatch(host) and (rule.endswith("^")
                                            or "." in host):
                hosts = self.allowed_hosts if exception else self.blocked_hosts
                hosts.add(host)
                return

        anchor = "kNone"
        if rule.startswith("||"):
            anchor, rule = "kHost", rule[2:]
        elif rule.startswith("|"):
            anchor, rule = "kStart", rule[1:]
        end_anchor = rule.endswith("|")
        rule = re.sub(r"\*+", "*", rule.removesuffix("|"))
        # Guards against a typo that would block half of the web.
        if len(rule.strip("*^")) < 3:
            raise UnsupportedRule("pattern is too short")
        self.patterns[(rule, anchor, end_anchor, exception)] = None
        if decoy:
            self.decoys[(rule, anchor, end_anchor)] = decoy


def drop_covered(hosts):
    """Removes hosts that are already covered by a parent domain."""
    result = set()
    for host in hosts:
        labels = host.split(".")
        parents = (".".join(labels[i:]) for i in range(1, len(labels)))
        if not any(parent in hosts for parent in parents):
            result.add(host)
    return sorted(result)


def parse_plain_hosts(text):
    hosts = set()
    for number, raw in enumerate(text.splitlines(), 1):
        line = raw.strip().lower()
        if not line or line.startswith("!"):
            continue
        if not HOST_RE.fullmatch(line):
            sys.exit(f"google_hosts: line {number} is not a host: {line}")
        hosts.add(line)
    return drop_covered(hosts)


def quote(text):
    # "??" would start a trigraph and "\" an escape sequence.
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace(
        "?", "\\?") + '"'


def host_array(name, hosts):
    lines = [
        f"inline constexpr std::array<std::string_view, {len(hosts)}> "
        f"{name} = {{"
    ]
    lines += [f"    {quote(host)}," for host in hosts]
    lines.append("};")
    return lines


def pattern_rule(text, anchor, end_anchor, exception):
    return (f"PatternRule{{{quote(text)}, PatternAnchor::{anchor}, "
            f"{str(end_anchor).lower()}, {str(exception).lower()}}}")


def load_decoys(names, folder):
    """Reads the scripts, without the comment lines that only explain them."""
    decoys = {}
    for name in sorted(names):
        path = os.path.join(folder, name)
        if os.path.basename(name) != name or not os.path.isfile(path):
            sys.exit(f"redirect={name}: there is no such file in {folder}")
        with open(path, encoding="ascii") as f:
            lines = [line.strip() for line in f]
        decoys[name] = [l for l in lines if l and not l.startswith("//")]
    return decoys


def generate(filters, google_hosts, decoys):
    out = [
        "// Generated by compile_filters.py. Do not edit.",
        "",
        "#ifndef COMPONENTS_PAGY_ADBLOCK_FILTER_DATA_H_",
        "#define COMPONENTS_PAGY_ADBLOCK_FILTER_DATA_H_",
        "",
        "#include <array>",
        "#include <string_view>",
        "",
        '#include "components/pagy_adblock/pattern_rule.h"',
        "",
        "namespace pagy_adblock::data {",
        "",
        "// Sorted, looked up with a binary search.",
    ]
    out += host_array("kBlockedHosts", drop_covered(filters.blocked_hosts))
    out.append("")
    out += host_array("kAllowedHosts", drop_covered(filters.allowed_hosts))
    out.append("")
    out += host_array("kGoogleHosts", google_hosts)
    out.append("")
    out.append(f"inline constexpr std::array<PatternRule, "
               f"{len(filters.patterns)}> kPatternRules = {{")
    for pattern in filters.patterns:
        out.append(f"    {pattern_rule(*pattern)},")
    out += ["};", ""]
    constants = {name: f"kDecoy{i}" for i, name in enumerate(decoys)}
    for name, lines in decoys.items():
        out += [f"// {name}", f"inline constexpr char {constants[name]}[] ="]
        out += [f"    {quote(line)[:-1]}\\n\"" for line in lines] or ['    ""']
        out += ["    ;", ""]
    out.append(f"inline constexpr std::array<DecoyRule, "
               f"{len(filters.decoys)}> kDecoyRules = {{")
    for (text, anchor, end_anchor), name in filters.decoys.items():
        out.append(f"    DecoyRule{{{pattern_rule(text, anchor, end_anchor, False)}"
                   f", {constants[name]}}},")
    out += [
        "};",
        "",
        "}  // namespace pagy_adblock::data",
        "",
        "#endif  // COMPONENTS_PAGY_ADBLOCK_FILTER_DATA_H_",
        "",
    ]
    return "\n".join(out)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--filters", required=True)
    parser.add_argument("--extra-filters", help="second list, may be empty")
    parser.add_argument("--decoys", required=True,
                        help="folder with the scripts for redirect=")
    parser.add_argument("--google-hosts", required=True)
    parser.add_argument("--output", help="header to write, omit to only check")
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()

    filters = FilterList()
    with open(args.filters, encoding="utf-8") as f:
        filters.parse(f.read())
    with open(args.google_hosts, encoding="utf-8") as f:
        google_hosts = parse_plain_hosts(f.read())

    # An empty list means a broken download. Never build a browser that looks
    # protected but blocks nothing.
    if not filters.blocked_hosts:
        sys.exit(f"{args.filters}: no usable domain rules found")
    if not google_hosts:
        sys.exit(f"{args.google_hosts}: list is empty")
    if args.extra_filters:
        with open(args.extra_filters, encoding="utf-8") as f:
            filters.parse(f.read())

    decoys = load_decoys(set(filters.decoys.values()), args.decoys)

    if args.verbose:
        for number, line, reason in filters.skipped:
            print(f"skipped line {number}: {line} ({reason})", file=sys.stderr)
        print(
            f"{len(filters.blocked_hosts)} domains, "
            f"{len(filters.patterns)} patterns, "
            f"{len(filters.allowed_hosts)} exceptions, "
            f"{len(filters.decoys)} decoys, "
            f"{len(filters.skipped)} skipped, "
            f"{len(google_hosts)} Google hosts",
            file=sys.stderr)

    if args.output:
        with open(args.output, "w", encoding="utf-8", newline="\n") as f:
            f.write(generate(filters, google_hosts, decoys))


if __name__ == "__main__":
    main()
