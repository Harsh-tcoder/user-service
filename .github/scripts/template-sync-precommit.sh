
#!/usr/bin/env bash
set -euo pipefail

echo "===== RESOLVE IDENTICAL-CONTENT CONFLICTS ====="

python3 - <<'PY'
import subprocess
from collections import defaultdict

result = subprocess.run(
    ["git", "ls-files", "-u", "-z"],
    check=True,
    capture_output=True,
)

entries = defaultdict(dict)

for record in result.stdout.split(b"\0"):
    if not record:
        continue

    metadata, path = record.split(b"\t", 1)
    mode, blob, stage = metadata.decode().split()
    entries[path.decode()][stage] = (mode, blob)

resolved = []
different = []

for path, stages in entries.items():
    ours = stages.get("2")
    theirs = stages.get("3")

    if ours and theirs and ours[1] == theirs[1]:
        mode, blob = ours
        subprocess.run(
            ["git", "update-index", "--cacheinfo",
             f"{mode},{blob},{path}"],
            check=True,
        )
        resolved.append(path)
    else:
        different.append(path)

print(f"Identical-content conflicts resolved: {len(resolved)}")

if different:
    print("Conflicts requiring manual review:")
    for path in different:
        print(f"  {path}")
    raise SystemExit(1)
PY

echo "===== CHECK FOR UNRESOLVED CONFLICTS ====="

conflicts="$(git diff --name-only --diff-filter=U)"

if [ -n "$conflicts" ]; then
  echo "ERROR: Unresolved conflicts remain:"
  echo "$conflicts"
  exit 1
fi

echo "===== REGENERATE LOAD TEST LOCKFILE ====="

cd tests/Load
pnpm install --lockfile-only

echo "===== VERIFY FROZEN INSTALL ====="
pnpm install --frozen-lockfile

cd ../..

echo "===== REMOVE GENERATED NODE MODULES ====="
rm -rf tests/Load/node_modules

echo "===== VERIFY REQUIRED OVERRIDES ====="
grep -n -A 4 '^overrides:' tests/Load/pnpm-lock.yaml

echo "===== PRECOMMIT VALIDATION PASSED ====="
