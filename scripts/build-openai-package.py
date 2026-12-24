#!/usr/bin/env python3
import json
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLUGIN = ROOT / "plugins" / "flux"
STORE = ROOT / "store" / "openai"
STAMP = (2020, 1, 1, 0, 0, 0)
SCRIPTS = ("iterate-watch-gate.sh", "l3-pr.sh", "land-invocation.sh", "run.sh")


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def dump(data):
    return (json.dumps(data, indent=2, ensure_ascii=False) + "\n").encode("utf-8")


def manifests():
    codex = load(PLUGIN / ".codex-plugin" / "plugin.json")
    listing = load(STORE / "listing.json")
    interface = listing["interface"]
    portable = {
        "$schema": "https://agent-plugins.org/schemas/1.0.0/plugin.schema.json",
        "name": codex["name"],
        "version": codex["version"],
        "description": codex["description"],
        "author": codex["author"],
        "homepage": listing["homepage"],
        "repository": codex["repository"],
        "license": codex["license"],
        "keywords": codex["keywords"],
        "extensions": {
            "com.openai": {
                "requires_local_executor": True,
                "interface": interface,
                "publication": {"translations": listing["translations"]},
            }
        },
    }
    legacy = dict(codex)
    legacy["homepage"] = listing["homepage"]
    legacy["requires_local_executor"] = True
    legacy["interface"] = interface
    return portable, legacy


def entries():
    portable, legacy = manifests()
    files = {
        "plugin.json": dump(portable),
        ".codex-plugin/plugin.json": dump(legacy),
        ".claude-plugin/plugin.json": (PLUGIN / ".claude-plugin" / "plugin.json").read_bytes(),
        "README.md": (STORE / "PACKAGE_README.md").read_bytes(),
        "LICENSE": (ROOT / "LICENSE").read_bytes(),
        "assets/icon.png": (STORE / "icon.png").read_bytes(),
    }
    for folder in ("skills", "shared", "agents"):
        for path in sorted((PLUGIN / folder).rglob("*.md")):
            files[path.relative_to(PLUGIN).as_posix()] = path.read_bytes()
    for name in SCRIPTS:
        files["scripts/" + name] = (PLUGIN / "scripts" / name).read_bytes()
    return sanitize(files)


def sanitize(files):
    for rule in load(STORE / "replacements.json"):
        body = files[rule["file"]].decode("utf-8")
        found = body.count(rule["old"])
        if found != rule.get("count", 1):
            raise SystemExit("replacement drift in %s: %r found %d times" % (rule["file"], rule["old"], found))
        files[rule["file"]] = body.replace(rule["old"], rule["new"]).encode("utf-8")
    return files


def build(out):
    files = entries()
    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for name, data in sorted(files.items()):
            info = zipfile.ZipInfo(name, STAMP)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 3
            mode = 0o755 if name.startswith("scripts/") else 0o644
            info.external_attr = (0o100000 | mode) << 16
            archive.writestr(info, data, compresslevel=9)


if __name__ == "__main__":
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "dist" / "flux-openai.zip"
    build(target)
    print("build-openai-package: " + str(target))
