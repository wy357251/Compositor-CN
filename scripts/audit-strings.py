#!/usr/bin/env python3
"""Audit the Compositor sources for display strings that never reach the String Catalog."""
import os
import re
import sys

ROOT = sys.argv[1] if len(sys.argv) > 1 else 'Compositor'
files = []
for root, _, fs in os.walk(ROOT):
    files += [os.path.join(root, f) for f in fs if f.endswith('.swift')]

CHECKS = [
    ('A. bare .rawValue shown as a label',
     [r'(Text|Label|Button|Toggle|Picker|TextField)\([^)]*\.rawValue',
      r'accessibilityLabel\([^)]*\.rawValue',
      r'\.help\([^)]*\.rawValue']),
    ('B. ternary string into .help / accessibility',
     [r'\.(help|accessibilityLabel|accessibilityValue|setAccessibilityLabel)\([^)]*\?']),
    ('C. concatenation building a title',
     [r'"\s*\+\s*\w+(\?\.\w+)*\.(rawValue|displayName|title|label)',
      r'\.(rawValue|displayName)\s*\+\s*"']),
    ('D. NSMenuItem(title:) without a lookup',
     [r'NSMenuItem\(title:\s*(?!\w*[Ll]ocalized)']),
    ('E. AppKit tooltip / a11y setter without a lookup',
     [r'\.toolTip\s*=\s*(?!\w*[Ll]ocalized)',
      r'setAccessibilityLabel\((?!\w*[Ll]ocalized)',
      r'setAccessibilityValue\((?!\w*[Ll]ocalized)']),
    ('F. array of literal labels held in a property',
     [r'(?:let|var)\s+\w*(?:[Nn]ames|[Tt]itles|[Ll]abels)\w*\s*(?::\s*\[String\])?\s*=\s*\[\s*"[A-Z]']),
    # AppKit reads these properties as plain strings; nothing in the toolchain looks them up.
    ('G. AppKit string property assigned from a literal or a computed string',
     [r'\.(stringValue|title|placeholderString|accessibilityTitle|accessibilityLabel|accessibilityDescription|messageText|informativeText|message|prompt|nameFieldLabel)\s*=\s*(?!\w*[Ll]ocalized)',
      r'addButton\(withTitle: (?!\w*[Ll]ocalized)',
      r'\.setAccessibilityTitle\((?!\w*[Ll]ocalized)']),
]


def main():
    total = 0
    for title, patterns in CHECKS:
        hits = []
        for path in files:
            for number, line in enumerate(open(path, encoding='utf-8'), 1):
                if 'localizedString' in line or 'verbatim' in line or 'localized(' in line:
                    continue
                if any(re.search(pattern, line) for pattern in patterns):
                    hits.append(f'{path}:{number}  {line.strip()[:104]}')
        total += len(hits)
        print(f'--- {title}: {len(hits)}')
        for hit in hits[:16]:
            print('   ', hit)
    print(f'total flagged: {total}')


if __name__ == '__main__':
    main()
