#!/usr/bin/env bash
# Clone the full ROS 2 source into backup for inspection (no build, no pip).
#
#   ./ros2-clone.sh [workspace-dir]
#   ROS_BRANCH=lyrical ./ros2-clone.sh     # once Lyrical Luth is branched
#
# Pure git: parses ros2.repos with stdlib python and shallow-clones every repo
# in parallel. No vcstool, no venv (Zainium's ensurepip is broken, so we avoid
# pip entirely). Then extracts every declared dependency key into deps.txt.

set -uo pipefail

WS="${1:-$HOME/backup/ros2-lyrical}"
BRANCH="${ROS_BRANCH:-rolling}"
REPOS_URL="https://raw.githubusercontent.com/ros2/ros2/${BRANCH}/ros2.repos"
JOBS="${JOBS:-6}"

echo ">> workspace : $WS"
echo ">> branch    : $BRANCH"
mkdir -p "$WS/src" || exit 1
cd "$WS" || exit 1

# 1) manifest
echo ">> fetching ros2.repos"
curl -fsSL "$REPOS_URL" -o ros2.repos || { echo "fetch failed: $REPOS_URL"; exit 1; }

# 2) parse ros2.repos -> path <TAB> url <TAB> version   (stdlib only)
python3 -I - ros2.repos > .repos.tsv <<'PY'
import sys, re
path, cur, out = None, {}, []
for raw in open(sys.argv[1]):
    line = raw.rstrip("\n")
    if not line.strip() or line.strip().startswith("#"):
        continue
    m = re.match(r"^  (\S.*):\s*$", line)          # repo entry (2-space indent)
    if m:
        if path and cur.get("url"):
            out.append((path, cur["url"], cur.get("version", "")))
        path, cur = m.group(1).strip(), {}
        continue
    m = re.match(r"^    (\w+):\s*(.*)$", line)      # field (4-space indent)
    if m and path:
        cur[m.group(1)] = m.group(2).strip()
if path and cur.get("url"):
    out.append((path, cur["url"], cur.get("version", "")))
for p, u, v in out:
    print(f"{p}\t{u}\t{v}")
PY
TOTAL="$(wc -l < .repos.tsv)"
echo ">> repos to clone: $TOTAL"

# 3) shallow clone in parallel
echo ">> cloning (shallow, $JOBS parallel) ..."
while IFS=$'\t' read -r path url version; do
  dst="src/$path"
  [ -d "$dst/.git" ] && { echo "   skip $path"; continue; }
  (
    mkdir -p "$(dirname "$dst")"
    if [ -n "$version" ]; then
      git clone --depth 1 --branch "$version" "$url" "$dst" >/dev/null 2>&1 \
        || git clone --depth 1 "$url" "$dst" >/dev/null 2>&1 \
        || echo "   FAIL $path ($url @ $version)"
    else
      git clone --depth 1 "$url" "$dst" >/dev/null 2>&1 || echo "   FAIL $path ($url)"
    fi
  ) &
  while [ "$(jobs -r | wc -l)" -ge "$JOBS" ]; do wait -n 2>/dev/null || true; done
done < .repos.tsv
wait 2>/dev/null || true

# 4) report + full dependency key list
CLONED="$(find src -maxdepth 4 -name .git -type d | wc -l)"
PKGS="$(find src -name package.xml | wc -l)"
echo ">> cloned repos: $CLONED / $TOTAL"
echo ">> package.xml : $PKGS"

echo ">> extracting dependency keys -> deps.txt"
python3 -I - "$WS/src" > deps.txt <<'PY'
import sys, os, xml.etree.ElementTree as ET
root = sys.argv[1]
tags = {"depend", "build_depend", "buildtool_depend", "build_export_depend",
        "exec_depend", "test_depend", "run_depend", "buildtool_export_depend"}
deps = set()
for dp, _, fn in os.walk(root):
    if "package.xml" in fn:
        try:
            r = ET.parse(os.path.join(dp, "package.xml")).getroot()
        except Exception:
            continue
        for e in r.iter():
            if e.tag.split('}')[-1] in tags and e.text:
                deps.add(e.text.strip())
for d in sorted(deps):
    print(d)
PY
echo "   unique dependency keys: $(wc -l < deps.txt)"
echo
echo ">> done.  source: $WS/src   deps: $WS/deps.txt"
echo "   any clone failures are printed above as 'FAIL'."
