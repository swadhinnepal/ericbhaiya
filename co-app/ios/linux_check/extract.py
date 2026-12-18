#!/usr/bin/env python3
"""Copy pure pieces out of SwiftUI/SceneKit files so tests that use them can compile on Linux.
usage: extract.py SRC.swift OUT.swift SPEC [SPEC...]
SPEC  decl:NAME          top-level `enum|struct|class|extension NAME` block (col 0 ... first col-0 '}')
      member:TYPE:NAME   a 4-space-indented `... func NAME(` / `var NAME` member of TYPE, wrapped in `enum TYPE {}`
      ext:TYPE:MEMBER    the top-level `extension TYPE {` block that contains MEMBER
The code itself is copied verbatim; only the wrapper lines are added."""
import re, sys
src, out, specs = sys.argv[1], sys.argv[2], sys.argv[3:]
lines = open(src).read().split('\n')
def block_from(i, indent, decl=None):
    decl = i if decl is None else decl
    close = ' ' * indent + '}'
    # a one-line member (e.g. `static let x = 1`) has no braces
    if '{' not in lines[decl] and indent:
        return lines[i:decl+1]
    j = decl
    while j < len(lines) and lines[j].rstrip() != close:
        j += 1
    return lines[i:j+1]
def doc_start(i):
    while i > 0 and lines[i-1].lstrip().startswith(('///', '@', 'nonisolated', '@MainActor')):
        i -= 1
    return i
res = ['import Foundation', f'// EXTRACTED by linux_check from {src.split("GenSpot/")[-1]}: {" ".join(specs)}']
missing = []
members = {}
for s in specs:
    k = s.split(':')
    if k[0] == 'decl':
        pat = re.compile(r'^(?:(?:private|fileprivate|public|final|indirect)\s+)*(?:enum|struct|class|extension)\s+' + re.escape(k[1]) + r'\b')
        hits = [i for i, l in enumerate(lines) if pat.match(l)]
        if not hits: missing.append(s); continue
        for i in hits: res += [''] + block_from(doc_start(i), 0, i)
    elif k[0] == 'member':
        pat = re.compile(r'^    (?:\S+\s+)*(?:func|var|let)\s+' + re.escape(k[2]) + r'\b')
        hits = [i for i, l in enumerate(lines) if pat.match(l)]
        if not hits: missing.append(s); continue
        members.setdefault(k[1], []).extend([''] + block_from(doc_start(hits[0]), 4, hits[0]))
    elif k[0] == 'ext':
        starts = [i for i, l in enumerate(lines) if re.match(r'^extension\s+' + re.escape(k[1]) + r'\b', l)]
        found = False
        for i in starts:
            b = block_from(i, 0)
            if any(re.search(r'\b' + re.escape(k[2]) + r'\b', l) for l in b):
                res += [''] + b; found = True; break
        if not found: missing.append(s)
for t, body in members.items(): res += ['', f'enum {t} {{'] + body + ['}']
open(out, 'w').write('\n'.join(res) + '\n')
if missing:
    print('extract.py: NOT FOUND in', src, ':', missing, file=sys.stderr); sys.exit(1)
