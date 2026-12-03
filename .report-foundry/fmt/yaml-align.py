#!/usr/bin/env python3

import re
import sys
import unicodedata

BLOCK_SCALAR = re.compile(r"(?:^|[\s:-])[|>](?:[1-9][+-]?|[+-][1-9]?)?$")
COMMENT_GAP = 2


def inline_comment_index(text):
    single_quoted = False
    double_quoted = False
    escaped = False
    index = 0

    while index < len(text):
        char = text[index]

        if double_quoted:
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                double_quoted = False
        elif single_quoted:
            if char == "'":
                if index + 1 < len(text) and text[index + 1] == "'":
                    index += 1
                else:
                    single_quoted = False
        elif char == '"':
            double_quoted = True
        elif char == "'":
            single_quoted = True
        elif char == "#" and (index == 0 or text[index - 1] in " \t"):
            return index

        index += 1

    return None


def display_width(text):
    width = 0
    for char in text.expandtabs(4):
        if unicodedata.combining(char):
            continue
        width += 2 if unicodedata.east_asian_width(char) in ("F", "W") else 1
    return width


def normalize_comment(comment):
    match = re.match(r"^(#+)[ \t]*(.*)$", comment)
    if not match:
        return comment
    marker, content = match.groups()
    return f"{marker} {content}" if content else marker


def split_line(raw):
    if raw.endswith("\r\n"):
        return raw[:-2], "\r\n"
    if raw.endswith("\n"):
        return raw[:-1], "\n"
    if raw.endswith("\r"):
        return raw[:-1], "\r"
    return raw, ""


def align_comments(text):
    lines = text.splitlines(keepends=True)
    aligned = list(lines)
    group = []
    block_parent = None

    def flush():
        if not group:
            return
        target = max(display_width(code) for _, code, _, _ in group)
        for line_index, code, comment, newline in group:
            padding = " " * (target - display_width(code) + COMMENT_GAP)
            aligned[line_index] = code + padding + comment + newline
        group.clear()

    for line_index, raw in enumerate(lines):
        body, newline = split_line(raw)
        indent = len(body) - len(body.lstrip(" "))

        if block_parent is not None:
            if not body.strip() or indent > block_parent:
                flush()
                continue
            block_parent = None

        comment_index = inline_comment_index(body)
        if comment_index is None:
            flush()
            if BLOCK_SCALAR.search(body.rstrip()):
                block_parent = indent
            continue

        prefix = body[:comment_index]
        code = prefix.rstrip(" \t")
        comment = normalize_comment(body[comment_index:].rstrip(" \t"))
        if not code.strip():
            aligned[line_index] = prefix + comment + newline
            flush()
            continue

        group.append((line_index, code, comment, newline))
        if BLOCK_SCALAR.search(code):
            block_parent = indent

    flush()
    return "".join(aligned)


def format_file(path):
    try:
        with open(path, "r", encoding="utf-8", newline="") as handle:
            original = handle.read()
    except (OSError, UnicodeError) as error:
        print(f"yaml-align: {path}: {error}", file=sys.stderr)
        return 1

    formatted = align_comments(original)
    if formatted == original:
        return 0

    try:
        with open(path, "w", encoding="utf-8", newline="") as handle:
            handle.write(formatted)
    except OSError as error:
        print(f"yaml-align: {path}: {error}", file=sys.stderr)
        return 1
    return 0


def main(paths):
    if not paths:
        print("usage: .report-foundry/fmt/yaml-align.py <file> [...]", file=sys.stderr)
        return 2

    status = 0
    for path in paths:
        status |= format_file(path)
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
