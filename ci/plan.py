"""Resolve watched feed trees against the last verified release."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory


def read_lock(path):
    result = {}
    for line in path.read_text().splitlines():
        name, revision = line.split()
        if name in result or not re.fullmatch('[0-9a-f]{40}', revision):
            raise ValueError(f'Invalid lock entry: {name}')
        result[name] = revision
    return result


def changes(repo, old, new, paths):
    def trees(rev):
        entries = subprocess.check_output(
            ['git', '-C', repo, 'ls-tree', rev, '--', *paths], text=True)
        return {line.split('\t')[1]: line.split()[2] for line in entries.splitlines()}

    before, after = trees(old), trees(new)
    if not before or not after:
        raise ValueError(f'No watched directories found in {repo}')
    return [p for p in paths if before.get(p) != after.get(p)]


def resolve(spec, old):
    url = f"https://github.com/{spec['repo']}.git"
    head = subprocess.check_output(['git', 'ls-remote', '--exit-code', url, spec['ref']],
                                   text=True).split()[0]
    if head == old:
        return old, []
    with TemporaryDirectory() as repo:
        subprocess.run(['git', 'init', '-q', repo], check=True)
        subprocess.run(['git', '-C', repo, 'fetch', '--quiet', '--depth=1',
                        '--filter=blob:none', url, old, head], check=True)
        paths = changes(repo, old, head, spec['paths'])
    return (head if paths else old), paths


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('mode', choices=['poll', 'quarter', 'manual', 'locked'])
    parser.add_argument('out', type=Path)
    args = parser.parse_args()
    out = args.out
    out.mkdir(exist_ok=True)
    base = read_lock(Path('feeds.lock'))
    previous = out / 'previous.lock'
    revisions = read_lock(previous) if previous.exists() else base.copy()
    if revisions.keys() != base.keys():
        raise ValueError('Feed set differs from the pinned baseline')
    notes = [f'触发方式：{args.mode}', '']
    changed = False
    if args.mode == 'locked':
        revisions = base
    else:
        for feed, spec in json.loads(Path('ci/watch.json').read_text()).items():
            old = revisions[feed]
            revision, paths = resolve(spec, old)
            if paths:
                changed = True
                revisions[feed] = revision
                notes.append(f"- [{spec['repo']} {old[:8]} → {revision[:8]}]"
                             f"(https://github.com/{spec['repo']}/compare/{old}...{revision})")
                notes.extend(f'  - `{p}`' for p in paths)
    (out / 'feeds.lock').write_text(''.join(f'{k} {revisions[k]}\n' for k in base))
    (out / 'notes.md').write_text('\n'.join(notes) + '\n')
    print((out / 'notes.md').read_text(), file=sys.stderr)
    print('build=' + str(changed or args.mode != 'poll').lower())


if __name__ == '__main__':
    main()
