# Heme iOS app: notes for Claude

## Use the code map first (saves usage)

This folder has a Graphify code map at `graphify-out/` (built Dec 17 2026, code only, made locally with no AI calls, so it costs nothing to build or refresh). Old copies are left out on purpose: see `.graphifyignore`.

Setup in a fresh container (takes about 10 s):

    pip install graphifyy        # or: uv tool install graphifyy
    export GRAPHIFY_BACKEND=none GRAPHIFY_QUERY_LOG_DISABLE=1
    cd /mnt/project-files/co-app/ios/

Rules:
- Before you grep, search or open a Swift file to answer a code question, ask the map first, and put this rule in every subagent prompt that explores the code.
- For exact lookups, use the short `file:line` commands: `graphify def NAME`, `graphify callers NAME` (add `--depth 3` for callers of callers), `graphify callees NAME`, `graphify chain FROM TO`, `graphify outline FILE`, `graphify tests NAME`. `callers` already checks itself against rg, so don't grep again.
- For a broad question about how a feature spans files, use `graphify query "<question>" --budget 800`. Raise the budget only if the answer was cut.
- Then read only the lines those commands point to (for example `sed -n 160,220p FILE`). Don't read whole files.
- Read `graphify-out/GRAPH_REPORT.md` only for a big-picture architecture review.
- After editing any Swift file, run `graphify update .` (it is local and free). It only re-reads the changed files.
- Never run `graphify extract` without `--code-only`, and don't run `graphify label`. Those call a paid AI model.

## Other notes
- State, history and next steps: `RESUME.md`.
- This cloud copy is the master. The Mac Xcode project is at /Users/erichuang/Documents/GenSpot. Never overwrite the Mac's project.pbxproj; edit it in place.
