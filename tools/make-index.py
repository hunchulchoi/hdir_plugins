#!/usr/bin/env python3
"""Writes index.json from catalog.toml and the plugin folders.

    python3 tools/make-index.py          # write index.json (serial goes up if anything changed)
    python3 tools/make-index.py --check  # exit 1 if index.json does not match the folders

The index lists every file of a plugin with its size, SHA-256 and whether it is
executable (raw downloads and zip archives do not keep the mode). hdir installs
only the files listed here and only if their hashes match.
"""
import hashlib
import json
import os
import re
import stat
import sys
import time
import tomllib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VERSION = re.compile(r"^(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})$")
NAME = re.compile(r"^[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9])?$")
FILE = re.compile(r"^[A-Za-z0-9._-]{1,64}$")
OS = {"linux", "macos", "windows"}
MAX_FILES = 32
MAX_FILE = 1024 * 1024


def fail(msg):
    sys.exit(f"make-index: {msg}")


def files_of(entry):
    folder = os.path.join(ROOT, entry["dir"])
    out = []
    for name in sorted(os.listdir(folder)):
        path = os.path.join(folder, name)
        st = os.lstat(path)
        if not stat.S_ISREG(st.st_mode):
            fail(f"{entry['dir']}/{name}: not a plain file")
        if not FILE.match(name) or name in (".", ".."):
            fail(f"{entry['dir']}/{name}: a name hdir does not take")
        if name.lower().endswith((".bat", ".cmd")):
            fail(f"{entry['dir']}/{name}: .bat and .cmd are not taken")
        if st.st_size > MAX_FILE:
            fail(f"{entry['dir']}/{name}: larger than 1 MiB")
        with open(path, "rb") as f:
            digest = hashlib.sha256(f.read()).hexdigest()
        out.append({
            "path": name,
            "size": st.st_size,
            "sha256": digest,
            "exec": bool(st.st_mode & stat.S_IXUSR),
        })
    if not any(f["path"] == "plugin.toml" for f in out):
        fail(f"{entry['dir']}: no plugin.toml")
    if len(out) > MAX_FILES:
        fail(f"{entry['dir']}: more than {MAX_FILES} files")
    return out


def build():
    with open(os.path.join(ROOT, "catalog.toml"), "rb") as f:
        catalog = tomllib.load(f)
    plugins = []
    seen = set()
    for e in catalog["plugins"]:
        if not NAME.match(e["name"]):
            fail(f"{e['name']}: not a plugin name")
        bad = set(e["os"]) - OS
        if bad or not e["os"]:
            fail(f"{e['name']}: os {sorted(bad)}")
        for o in e["os"]:
            if (e["name"], o) in seen:
                fail(f"{e['name']}: twice for {o}")
            seen.add((e["name"], o))
        for key in ("version", "min_hdir"):
            if key in e and not VERSION.match(e[key]):
                fail(f"{e['name']}: {key} is not N.N.N")
        entry = {
            "name": e["name"],
            "os": e["os"],
            "version": e["version"],
            "plugin_api": e.get("plugin_api", 1),
            "title": e["title"],
            "about": {"ko": e["about"]["ko"], "en": e["about"]["en"]},
            "needs": e.get("needs", []),
            "dir": e["dir"],
            "files": files_of(e),
            "withdrawn": e.get("withdrawn"),
        }
        for key in ("min_hdir", "homepage", "license"):
            if key in e:
                entry[key] = e[key]
        plugins.append(entry)
    return plugins


def dump(serial, plugins):
    index = {"format": 1, "serial": serial, "plugins": plugins}
    return json.dumps(index, ensure_ascii=False, indent=1) + "\n"


def old_index(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        return None


def main():
    plugins = build()
    path = os.path.join(ROOT, "index.json")
    old = old_index(path)
    if "--check" in sys.argv[1:]:
        if old is None or old.get("plugins") != plugins:
            fail("index.json does not match the folders: run python3 tools/make-index.py")
        return
    if old is not None and old.get("plugins") == plugins:
        return  # nothing changed: the same serial, the same signature
    # (a number that only goes up: the date and a count)
    serial = int(time.strftime("%Y%m%d", time.gmtime())) * 100 + 1
    if old is not None:
        serial = max(serial, int(old.get("serial", 0)) + 1)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(dump(serial, plugins))


if __name__ == "__main__":
    main()
