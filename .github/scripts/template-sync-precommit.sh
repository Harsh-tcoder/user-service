
#!/usr/bin/env bash
set -euo pipefail

echo "===== TEMPLATE SYNC CONFLICT RESOLUTION ====="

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

preserve_target = {
    "README.md",
    ".github/workflows/symfony.yml",
    ".github/workflows/load-tests.yml",
}

resolved_identical = []
preserved_target = []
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
        resolved_identical.append(path)

    elif path in preserve_target and ours:
        mode, blob = ours
        subprocess.run(
            ["git", "update-index", "--cacheinfo",
             f"{mode},{blob},{path}"],
            check=True,
        )
        preserved_target.append(path)

    elif path == ".dockerignore" and ours and theirs:
        subprocess.run(
            ["git", "checkout", "--ours", "--", path],
            check=True,
        )
        with open(path, "r", encoding="utf-8") as file:
            content = file.read()

        if "**/*.dist" not in content.splitlines():
            with open(path, "a", encoding="utf-8") as file:
                file.write("\n**/*.dist\n")

        subprocess.run(["git", "add", "--", path], check=True)
        preserved_target.append(path)

    else:
        different.append(path)

print(f"Identical conflicts resolved: {len(resolved_identical)}")
print(f"Target versions preserved/merged: {len(preserved_target)}")

if different:
    print("Conflicts requiring further investigation:")
    for path in different:
        print(f"  {path}")
    raise SystemExit(1)
PY

echo "===== CHECK UNRESOLVED CONFLICTS ====="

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
