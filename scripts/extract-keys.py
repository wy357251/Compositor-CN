#!/usr/bin/env python3
"""Collect every String Catalog key the sources ask for, and report the ones the catalog is missing.

Swift only localizes a literal handed straight to a LocalizedStringKey API, and this app looks the rest up by hand,
so a key can arrive four ways. All four are collected here:

  1. a literal first argument of `Text("…")`, `Button("…")`, `.help("…")`, `.alert("…")` and friends;
  2. a literal inside `localized("…")` / `localizedString("…")`, including the branches of a ternary;
  3. a literal handed to a `String` parameter that a panel renders later (`control("Exposure", …, help: "…")`);
  4. a bare `enum` rawValue that is shown through `displayName`, which is what the catalog is keyed by.

Run from the repository root: `python3 scripts/extract-keys.py` writes the missing keys to
/tmp/compositor-missing-keys.json and prints them. `--all` lists every key found instead.
"""
import json
import os
import re
import sys

ROOT = 'Compositor'
CATALOG = 'Compositor/Localizable.xcstrings'
OUT = '/tmp/compositor-missing-keys.json'

# APIs whose first literal argument is a LocalizedStringKey.
PREFIXED = ('Text', 'Button', 'Label', 'Toggle', 'Picker', 'Menu', 'MenuButton', 'LabeledContent', 'CommandMenu',
            'DisclosureGroup', 'GroupBox', 'TextField', 'SecureField', 'Stepper', 'ColorPicker', 'ProgressView',
            'TableColumn', 'TextEditor')
DOTTED = ('.help', '.navigationTitle', '.navigationSubtitle', '.accessibilityLabel', '.accessibilityHint',
          '.accessibilityValue', '.accessibilityTitle', '.alert', '.confirmationDialog')
# Helpers that take a label as a plain String and render it later; their literal arguments are catalog keys too.
HELPERS = ('amount', 'slider', 'targetButton', 'colorSlider', 'pointSlider', 'wheel', 'sharpenSlider', 'opticsSlider',
           'hueRange', 'geometrySlider', 'calibrationSlider', 'channelRow', 'control', 'swatch', 'modifyControl',
           'field', 'dimension', 'icon', 'row', 'eye', 'pill')
# Written the same in either language, so a lookup would only ever return the key.
NEUTRAL = {'', 'R', 'G', 'B', 'X', 'Y', '°', '…', ' EV', ' K', 'px', '%', '·', '×', 'RGB', 'CMYK', 'HSL', '#', '*',
           # A suffix handed to `rawValue + " Selection"`: the keys are the whole phrases, which are registered.
           ' Selection'}


def strip_comments(text):
    out, i, n = [], 0, len(text)
    while i < n:
        two = text[i:i + 2]
        if two == '//':
            j = text.find('\n', i)
            i = n if j < 0 else j
        elif two == '/*':
            depth, i = 1, i + 2
            while i < n and depth:
                if text[i:i + 2] == '/*':
                    depth, i = depth + 1, i + 2
                elif text[i:i + 2] == '*/':
                    depth, i = depth - 1, i + 2
                else:
                    i += 1
        else:
            out.append(text[i])
            i += 1
    return ''.join(out)


def read_literal(text, i):
    """text[i] is the opening quote. Returns (value, end, interpolated)."""
    raw, i, interpolated = [], i + 1, False
    while i < len(text):
        ch = text[i]
        if ch == '"':
            return ''.join(raw), i + 1, interpolated
        if ch == '\\':
            nxt = text[i + 1] if i + 1 < len(text) else ''
            if nxt == '(':
                interpolated = True
                depth, j = 1, i + 2
                while j < len(text) and depth:
                    if text[j] == '(':
                        depth += 1
                    elif text[j] == ')':
                        depth -= 1
                    j += 1
                i = j
                continue
            raw.append({'n': '\n', 't': '\t', 'r': '\r', '"': '"', '\\': '\\', '0': '\0', "'": "'"}.get(nxt, nxt))
            i += 2
            continue
        raw.append(ch)
        i += 1
    return None


def arguments(text, start):
    """text[start] is '('. Returns the argument list, split on top-level commas."""
    out, depth, current, in_string = [], 0, '', False
    i = start + 1
    while i < len(text):
        ch = text[i]
        if in_string:
            if ch == '\\':
                current += text[i:i + 2]
                i += 2
                continue
            if ch == '"':
                in_string = False
        elif ch == '"':
            in_string = True
        elif ch in '([{':
            depth += 1
        elif ch in ')]}':
            if depth == 0:
                break
            depth -= 1
        elif ch == ',' and depth == 0:
            out.append(current.strip())
            current = ''
        current += ch
        i += 1
    if current.strip():
        out.append(current.strip())
    return out


def literals_in(fragment, keys):
    for match in re.finditer(r'"((?:[^"\\]|\\.)*)"', fragment):
        try:
            value = json.loads('"' + match.group(1) + '"')
        except json.JSONDecodeError:
            continue
        if value.strip():
            keys.add(value)


def collect():
    keys, interpolated = set(), []
    for dirpath, _, filenames in os.walk(ROOT):
        for name in sorted(filenames):
            if not name.endswith('.swift'):
                continue
            path = os.path.join(dirpath, name)
            source = strip_comments(open(path, encoding='utf-8').read())
            lines = [len(line) + 1 for line in source.splitlines()]
            offsets, total = [], 0
            for length in lines:
                offsets.append(total)
                total += length + 1

            def report(offset):
                import bisect
                interpolated.append(f'{path}:{bisect.bisect_right(offsets, offset)}')

            for api in PREFIXED:
                for match in re.finditer(r'(?<![A-Za-z0-9_])' + api + r'\s*\(\s*"', source):
                    parsed = read_literal(source, match.end() - 1)
                    if not parsed:
                        continue
                    value, _, has_interpolation = parsed
                    if has_interpolation:
                        report(match.start())
                    elif value.strip():
                        keys.add(value)
            for api in DOTTED:
                for match in re.finditer(re.escape(api) + r'\s*\(\s*"', source):
                    parsed = read_literal(source, match.end() - 1)
                    if not parsed:
                        continue
                    value, _, has_interpolation = parsed
                    if has_interpolation:
                        report(match.start())
                    elif value.strip():
                        keys.add(value)
            # Everything inside an explicit lookup, whichever argument it sits in.
            for match in re.finditer(r'(?<![\w.])(?:localizedString|localized)\s*\(', source):
                arguments(source, match.end() - 1) and keys_update(keys, source, match)
            # Labels handed to a panel's own helper, and `help:` sentences passed as a String argument.
            for name in HELPERS:
                for match in re.finditer(r'(?<![\w.])' + name + r'\s*\(', source):
                    head = arguments(source, match.end() - 1)
                    if head:
                        literals_in(' '.join(head[:2]), keys)
            labeled = r'\b(?:help|title|unit|closeLabel|closeHelp):\s*"(?:[^"\\]|\\.)*"'
            for match in re.finditer(labeled, source):
                literals_in(match.group(0), keys)
            # AppKit properties: nothing looks these up, so the literal is the key.
            for match in re.finditer(r'\.(?:stringValue|title|placeholderString|accessibilityDescription|messageText|informativeText|message|prompt)'
                                     r'\s*=\s*"(?:[^"\\]|\\.)*"', source):
                literals_in(match.group(0), keys)
            for match in re.finditer(r'addButton\(withTitle: (?:\w+ \? )?"(?:[^"\\]|\\.)*"', source):
                literals_in(match.group(0), keys)
            for match in re.finditer(r'\.(?:setAccessibilityLabel|setAccessibilityTitle)\(\s*"(?:[^"\\]|\\.)*"', source):
                literals_in(match.group(0), keys)
            for match in re.finditer(r'(?:let|var)\s+\w*(?:[Nn]ames|[Tt]itles|[Ll]abels)\w*\s*(?::\s*\[String\])?\s*=\s*\[[^\]]*\]', source):
                literals_in(match.group(0), keys)
    return keys, interpolated


def keys_update(keys, source, match):
    for argument in arguments(source, match.end() - 1):
        literals_in(argument, keys)


def enum_labels():
    """`Text(verbatim: localizedString($0.rawValue))` hands a runtime String to the lookup, so no literal anywhere
    names the key. Every `String` enum's raw values are collected here instead, as the labels they show."""
    missing = {}
    for dirpath, _, filenames in os.walk(ROOT):
        for name in sorted(filenames):
            if not name.endswith('.swift'):
                continue
            path = os.path.join(dirpath, name)
            source = strip_comments(open(path, encoding='utf-8').read())
            for match in re.finditer(r'enum\s+\w+[^{]*String[^{]*\{', source):
                i, depth = match.end(), 1
                while i < len(source) and depth:
                    depth += source[i] == '{'
                    depth -= source[i] == '}'
                    i += 1
                lines, values = source[match.end():i].splitlines(), []
                index = 0
                while index < len(lines):
                    statement = lines[index].strip()
                    if statement.startswith('case ') and '=' in statement:
                        while index + 1 < len(lines) and re.match(r'^\s+\w+\s*=\s*"', lines[index + 1]):
                            index += 1
                            statement += ' ' + lines[index].strip()
                        values += [v for v in re.findall(r'"((?:[^"\\]|\\.)*)"', statement) if v]
                    index += 1
                for value in values:
                    # A label, not a symbol name, a preference key, or a Core Image filter class.
                    if value[:1].isupper() and '\\(' not in value and not value.startswith('CI'):
                        missing.setdefault(path, []).append(value)
    return missing


def main():
    keys, interpolated = collect()
    catalog = json.load(open(CATALOG, encoding='utf-8'))['strings']
    keys = {k for k in keys if k.strip() and k not in NEUTRAL and not re.fullmatch(r'[\w.]+\(\)', k)}
    if '--all' in sys.argv:
        print(f'{len(keys)} keys used, {len(catalog)} registered')
        return
    missing = sorted(k for k in keys if k not in catalog)
    json.dump(missing, open(OUT, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    print(f'{len(keys)} keys used, {len(catalog)} registered, {len(missing)} missing -> {OUT}')
    for key in missing:
        print('  •', key if len(key) < 110 else key[:107] + '…')
    labels = {p: sorted({v for v in vs if v not in catalog and v not in NEUTRAL}) for p, vs in enum_labels().items()}
    labels = {p: v for p, v in labels.items() if v}
    if labels:
        print('enum rawValues shown through a lookup but not registered:')
        for path in sorted(labels):
            print(f'  {path}: ' + ', '.join(repr(v) for v in labels[path]))
    if interpolated:
        print(f'{len(interpolated)} interpolated literals (need an explicit key; SwiftUI\'s own cannot be named):')
        for site in interpolated:
            print('  !', site)


if __name__ == '__main__':
    main()
