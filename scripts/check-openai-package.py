#!/usr/bin/env python3
import json
import re
import struct
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SKILLS = {"build", "issue", "iterate", "peek", "prospect", "refine", "review"}
ALLOWED = re.compile(
    r"^(plugin\.json|README\.md|LICENSE|PRIVACY\.md|TERMS\.md|SUPPORT\.md"
    r"|assets/icon\.png|skills/[a-z-]+/SKILL\.md)$"
)


def residue():
    source = (ROOT / "scripts" / "check-public-residue.sh").read_text(encoding="utf-8")
    found = re.search(r"^PATTERN='(.+)'$", source, re.M)
    if not found:
        raise SystemExit("check-openai-package: residue pattern not found")
    return found.group(1)


EVERYWHERE = {
    "credential": r"gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,}"
    r"|AKIA[0-9A-Z]{16}|xox[abprs]-[0-9]{6,}-[A-Za-z0-9-]{6,}|-----BEGIN [A-Z ]*PRIVATE KEY-----",
    "home path": r"/(Users|home)/[A-Za-z0-9._-]+/",
    "private residue": residue(),
}
SKILL_ONLY = {
    "other harness reference": r"(?i)\bclaude\b|\bcursor\b|\banthropic\b|CLAUDE\.md",
    "home directory access": r"(?i)~/|\$HOME\b|home directory",
    "session log access": r"(?i)transcript|chat history|session log",
    "secret access": r"(?i)\.secrets\b|[A-Z]+_TOKEN\b|API[ _]key|keychain",
    "bypass": r"(?i)--dangerously|bypass|--yolo|danger-full-access",
    "history rewrite": r"(?i)--force|force[- ]push",
    "chat posting": r"(?i)slack",
    "full plugin runtime": r"\$\{FLUX_|\.flux/|\bshared/|\bagents/",
}
URLS = ("websiteURL", "supportURL", "privacyPolicyURL", "termsOfServiceURL")


def png_size(data):
    if data[:8] != b"\x89PNG\r\n\x1a\n" or data[-8:-4] != b"IEND":
        return None
    return struct.unpack(">II", data[16:24])


def check(path):
    errors = []
    with zipfile.ZipFile(path) as archive:
        infos = archive.infolist()
        names = [i.filename for i in infos]
        files = {n: archive.read(n) for n in names}
    if len(names) != len(set(names)):
        errors.append("duplicate entry")
    for info in infos:
        if (info.external_attr >> 16) & 0o170000 == 0o120000:
            errors.append("symlink: " + info.filename)
        if not ALLOWED.match(info.filename):
            errors.append("not in allowlist: " + info.filename)
    if sum(len(d) for d in files.values()) > 20 * 1024 * 1024:
        errors.append("package too large")

    text = {}
    for name, data in files.items():
        if name.endswith(".png"):
            continue
        try:
            text[name] = data.decode("utf-8")
        except UnicodeDecodeError:
            errors.append("not UTF-8 text: " + name)
    for label, pattern in EVERYWHERE.items():
        for name, body in text.items():
            if re.search(pattern, body):
                errors.append(label + ": " + name)
    rules = (ROOT / "store" / "openai" / "ground-rules.md").read_text(encoding="utf-8")
    for name, body in text.items():
        if not name.startswith("skills/"):
            continue
        if body.count(rules) != 1:
            errors.append("ground rules missing or altered: " + name)
        rest = body.replace(rules, "")
        for label, pattern in SKILL_ONLY.items():
            if re.search(pattern, rest):
                errors.append(label + ": " + name)

    found = {n.split("/")[1] for n in files if n.startswith("skills/")}
    if found != SKILLS:
        errors.append("skill set differs: %s" % sorted(found ^ SKILLS))
    for skill in sorted(found):
        body = text.get("skills/%s/SKILL.md" % skill, "")
        head = re.match(r"^---\n(.*?)\n---\n", body, re.S)
        if not head:
            errors.append("frontmatter missing: " + skill)
            continue
        name = re.search(r"^name: (.+)$", head.group(1), re.M)
        desc = re.search(r'^description: "(.+)"$', head.group(1), re.M)
        if not name or name.group(1) != skill:
            errors.append("skill name mismatch: " + skill)
        if not desc or len(desc.group(1)) > 1024:
            errors.append("skill description missing or too long: " + skill)

    try:
        root = json.loads(text["plugin.json"])
        ext = root["extensions"]["com.openai"]
        face = ext["interface"]
    except (KeyError, ValueError) as exc:
        return errors + ["manifest unreadable: %r" % exc]

    if root.get("name") != "flux-desktop":
        errors.append("unexpected package name")
    if ext.get("requires_local_executor") is not True:
        errors.append("requires_local_executor must be true")
    for key in ("apps", "hooks", "mcpServers"):
        if key in ext or key in root:
            errors.append("skills-only package declares " + key)
    limits = {"displayName": 30, "shortDescription": 30, "longDescription": 4000, "developerName": 80}
    for key, limit in limits.items():
        if not 0 < len(face.get(key, "")) <= limit:
            errors.append("interface.%s missing or over %d" % (key, limit))
    for key in URLS:
        url = face.get(key, "")
        if not url.startswith("https://") or "@" in url or len(url) > 1024:
            errors.append("interface.%s must be an https URL" % key)
    prompts = face.get("defaultPrompt", [])
    if len(prompts) > 3 or len(set(prompts)) != len(prompts) or any(len(p) > 128 or "\n" in p for p in prompts):
        errors.append("defaultPrompt breaks the limits")
    caps = face.get("capabilities")
    if not isinstance(caps, list) or len(caps) > 20 or any(len(c) > 120 for c in caps):
        errors.append("capabilities breaks the limits")
    if len(root.get("keywords", [])) > 25:
        errors.append("too many keywords")
    for locale, values in ext.get("publication", {}).get("translations", {}).items():
        if len(values.get("subtitle", "")) > 30 or "\n" in values.get("subtitle", ""):
            errors.append("translated subtitle over 30: " + locale)
        if len(values.get("description", "")) > 4000:
            errors.append("translated description over 4000: " + locale)
    for key in ("logo", "composerIcon"):
        target = face.get(key, "")[2:]
        size = png_size(files.get(target, b""))
        if not size or size[0] != size[1] or not 48 <= size[0] <= 4096:
            errors.append("interface.%s is not a valid square PNG" % key)
    return errors


if __name__ == "__main__":
    problems = check(sys.argv[1])
    for problem in problems:
        print("check-openai-package: " + problem, file=sys.stderr)
    if problems:
        sys.exit(1)
    print("check-openai-package: ok")
