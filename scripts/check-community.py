#!/usr/bin/env python3
import importlib.util
import json
import re
import struct
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("build_community", HERE / "build-community.py")
BUILD = importlib.util.module_from_spec(spec)
spec.loader.exec_module(BUILD)

TEXT_LIMIT = 500 * 1024
def residue():
    source = (Path(__file__).resolve().parent / "check-public-residue.sh").read_text(encoding="utf-8")
    found = re.search(r"^PATTERN='(.+)'$", source, re.M)
    if not found:
        raise SystemExit("check-community: residue pattern not found")
    return found.group(1)


FORBIDDEN = {
    "executable instruction": r"```(?:bash|sh|zsh|shell|console|python|js|javascript|ts)?\s*\n[^\n]*"
    r"\b(?:curl|wget|npx|pip|npm|git|gh) |\b(?:curl|wget|npx|bunx|uvx) |\bpip3? install\b|--dangerously-",
    "environment or home reference": r"\$\{|\$HOME|CLAUDE_PLUGIN_ROOT|~/|/(?:Users|home)/[A-Za-z0-9._-]+",
    "credential": r"gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,}"
    r"|AKIA[0-9A-Z]{16}|xox[abprs]-[0-9]{6,}-[A-Za-z0-9-]{6,}|-----BEGIN [A-Z ]*PRIVATE KEY-----",
    "private residue": residue(),
}
URL = re.compile(r"(?:https?|wss?|ftp)://[^\s)>\"`]+")
ALLOWED_URL = "https://github.com/grippado"
BANNED_KEYS = {
    "hooks", "mcpServers", "lspServers", "commands", "agents", "userConfig", "channels",
    "dependencies", "outputStyles", "experimental", "network", "workflows",
}


def check(folder):
    errors = []
    expected = BUILD.entries()
    present = {}
    for path in sorted(folder.rglob("*")):
        name = path.relative_to(folder).as_posix()
        if path.is_symlink():
            errors.append("symlink: " + name)
        elif path.is_file():
            present[name] = path.read_bytes()
    for name in sorted(set(present) - set(expected)):
        errors.append("not in allowlist: " + name)
    for name in sorted(set(expected) - set(present)):
        errors.append("missing: " + name)
    for name in sorted(set(expected) & set(present)):
        if present[name] != expected[name]:
            errors.append("drift from sources: " + name)

    total = 0
    for name, data in present.items():
        if name == "icon.png":
            square = (
                data[:8] == b"\x89PNG\r\n\x1a\n" and data[-8:-4] == b"IEND"
                and struct.unpack(">II", data[16:24])[0] == struct.unpack(">II", data[16:24])[1]
            )
            if not square:
                errors.append("icon is not a complete square PNG")
            continue
        if not (name.endswith((".md", ".json")) or name == "LICENSE"):
            errors.append("file type not allowed: " + name)
        total += len(data)
        try:
            body = data.decode("utf-8")
        except UnicodeDecodeError:
            errors.append("not UTF-8 text: " + name)
            continue
        for label, pattern in FORBIDDEN.items():
            if re.search(pattern, body):
                errors.append(label + ": " + name)
        for url in URL.findall(body):
            if not (url == ALLOWED_URL or url.startswith(ALLOWED_URL + "/")):
                errors.append("external URL in %s: %s" % (name, url))
        for link in re.findall(r"\]\((?!https://)([^)#]+)\)", body):
            base = (folder / name).parent
            if not (base / link).is_file():
                errors.append("broken link in %s: %s" % (name, link))
        if re.search(r"references/|\{\{", body):
            errors.append("skill must be self-contained: " + name)
    if total > TEXT_LIMIT:
        errors.append("text over 500 KiB: %d" % total)

    try:
        manifest = json.loads(present[".claude-plugin/plugin.json"])
    except (KeyError, ValueError) as exc:
        return errors + ["manifest unreadable: %r" % exc]
    for key in sorted(BANNED_KEYS & set(manifest)):
        errors.append("manifest declares " + key)
    if manifest.get("name") != "flux-drafts":
        errors.append("manifest name changed")

    for skill in BUILD.SKILLS:
        body = present.get("skills/%s/SKILL.md" % skill, b"").decode("utf-8", "replace")
        head = re.match(r"^---\n(.*?)\n---\n", body, re.S)
        keys = re.findall(r"^([A-Za-z-]+):", head.group(1), re.M) if head else []
        if keys != ["name", "description"]:
            errors.append("frontmatter must be name and description only: " + skill)
        if "## Ground rules" not in body:
            errors.append("guardrails missing: " + skill)

    words = len(re.sub(r"```.*?```", "", present.get("README.md", b"").decode("utf-8", "replace"), flags=re.S).split())
    if words < 40:
        errors.append("README under 40 words")
    return errors


if __name__ == "__main__":
    problems = check(Path(sys.argv[1]) if len(sys.argv) > 1 else BUILD.OUTPUT)
    for problem in problems:
        print("check-community: " + problem, file=sys.stderr)
    if problems:
        sys.exit(1)
    print("check-community: ok")
