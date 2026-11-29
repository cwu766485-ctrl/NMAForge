#!/usr/bin/env python3
"""Compare SpyGlass moresimple lint messages by rule and source file."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import sys

ROW = re.compile(r'^\[[0-9A-Fa-f]+\]\s+(\S+)\s+(?:(\S+)\s+)?(Fatal|Error|Warning|Info)\s+(\S+)\s+\d+\s+\d+\s+')


def read_report(path):
    text = path.read_text(encoding='utf-8')
    match = re.search(r'Number of Reported Messages\s*:\s*(\d+)', text)
    if not match:
        raise ValueError('missing reported-message count; report may be incomplete')
    rows = [m.groups() for line in text.splitlines() if (m := ROW.match(line))]
    if len(rows) != int(match.group(1)):
        raise ValueError(f'parsed {len(rows)} of {match.group(1)} reported messages')
    errors = [(rule, file) for rule, _, severity, file in rows if severity in ('Fatal', 'Error')]
    if errors:
        raise ValueError(f'report contains {len(errors)} fatal/error messages: {errors[:5]}')
    return Counter((rule, file) for rule, _, severity, file in rows if severity == 'Warning')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('report', type=Path)
    parser.add_argument('baseline', type=Path)
    parser.add_argument('--write', action='store_true', help='write a reviewed baseline from this report')
    args = parser.parse_args()
    try:
        current = read_report(args.report)
        if args.write:
            data = {'format': 1, 'warnings': [{'rule': rule, 'file': file, 'count': count}
                    for (rule, file), count in sorted(current.items())]}
            args.baseline.write_text(json.dumps(data, indent=2) + '\n', encoding='utf-8')
            print(f'Wrote {sum(current.values())} warnings to {args.baseline}')
            return 0
        data = json.loads(args.baseline.read_text(encoding='utf-8'))
        if data.get('format') != 1:
            raise ValueError('unsupported baseline format')
        previous = Counter()
        for row in data['warnings']:
            key = (row['rule'], row['file'])
            if key in previous or not isinstance(row['count'], int) or row['count'] <= 0:
                raise ValueError(f'invalid or duplicate baseline entry: {key}')
            previous[key] = row['count']
        increases = current - previous
        for (rule, file), count in sorted(increases.items()):
            print(f'INCREASE {rule} {file}: {previous[(rule, file)]} -> {current[(rule, file)]} (+{count})')
        print(f'Warnings: {sum(current.values())}; baseline: {sum(previous.values())}; increases: {sum(increases.values())}')
        return int(bool(increases))
    except (OSError, ValueError, KeyError, TypeError, json.JSONDecodeError) as exc:
        print(f'ERROR: {exc}', file=sys.stderr)
        return 2


if __name__ == '__main__':
    sys.exit(main())
