#!/usr/bin/env bash
# Zainium rosdep resolver. Run AFTER ros2-clone.sh.
#
#   ./ros2-resolve-deps.sh [workspace-dir] [map.toml]
#
# Reads deps.txt + src/ from the workspace, drops every key that a cloned ROS
# package provides (colcon builds those), and resolves the rest through
# zainium-rosdep.toml. Writes external-deps.txt and resolve-report.txt and
# prints the report: what to get from zex, what from pip, and what is still
# UNMAPPED (needs a map entry or a zex recipe).

set -euo pipefail

WS="${1:-$HOME/backup/ros2-lyrical}"
MAP="${2:-$HOME/backup/zainium-rosdep.toml}"

[ -f "$WS/deps.txt" ] || { echo "no $WS/deps.txt — run ros2-clone.sh first"; exit 1; }
[ -f "$MAP" ] || { echo "no map: $MAP"; exit 1; }

python3 -I - "$WS" "$MAP" <<'PY'
import sys, os, glob, tomllib
import xml.etree.ElementTree as ET

ws, mapf = sys.argv[1], sys.argv[2]

# package names provided by the cloned workspace (resolved by colcon)
provided = set()
for p in glob.glob(os.path.join(ws, "src", "**", "package.xml"), recursive=True):
    try:
        r = ET.parse(p).getroot()
    except Exception:
        continue
    for e in r.iter():
        if e.tag.split('}')[-1] == "name" and e.text:
            provided.add(e.text.strip())
            break

deps = {l.strip() for l in open(os.path.join(ws, "deps.txt")) if l.strip()}
external = sorted(deps - provided)

m = tomllib.load(open(mapf, "rb")).get("map", {})
zex, pip, skip, unmapped = [], [], [], []
for k in external:
    e = m.get(k)
    if e and e.get("via") == "skip":
        skip.append((k, e.get("reason", "")))
    elif not e or not e.get("pkg"):
        unmapped.append(k)
    elif e.get("via") == "pip":
        pip.append((k, e["pkg"]))
    else:
        zex.append((k, e["pkg"], e.get("source", "")))

open(os.path.join(ws, "external-deps.txt"), "w").write("\n".join(external) + "\n")

lines = []
lines.append(f"external system deps (after dropping cloned ROS pkgs): {len(external)}")
lines.append(f"  zex: {len(zex)}   pip: {len(pip)}   skip: {len(skip)}   UNMAPPED: {len(unmapped)}")
lines.append("")
lines.append("== zex (install / build these packages) ==")
for k, p, s in zex:
    lines.append(f"  {k:28} -> {p}  [{s or 'source TODO'}]")
lines.append("")
lines.append("== pip (into the build venv) ==")
for k, p in pip:
    lines.append(f"  {k:28} -> {p}")
lines.append("")
lines.append("== skip (not needed for core/base) ==")
for k, r in skip:
    lines.append(f"  {k:28} ({r})")
lines.append("")
lines.append("== UNMAPPED (add to zainium-rosdep.toml or write a zex recipe) ==")
for k in unmapped:
    lines.append(f"  {k}")
report = "\n".join(lines) + "\n"
open(os.path.join(ws, "resolve-report.txt"), "w").write(report)
print(report)
print(f">> external-deps.txt and resolve-report.txt written in {ws}")
PY
