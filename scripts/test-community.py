#!/usr/bin/env python3
import importlib.util
import json
import re
import shutil
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent


def module(name, file):
    spec = importlib.util.spec_from_file_location(name, HERE / file)
    loaded = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(loaded)
    return loaded


CHECK = module("check_community", "check-community.py")
BUILD = CHECK.BUILD


def append(name, extra):
    def mutate(root):
        with open(root / name, "a", encoding="utf-8") as handle:
            handle.write(extra)
    return mutate


def put(name, data):
    def mutate(root):
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_bytes(data)
    return mutate


def manifest(change):
    def mutate(root):
        path = root / ".claude-plugin" / "plugin.json"
        data = json.loads(path.read_text(encoding="utf-8"))
        change(data)
        path.write_text(json.dumps(data), encoding="utf-8")
    return mutate


def residue_sample():
    for part in CHECK.residue().split("|"):
        if re.fullmatch(part, part):
            return part
    raise SystemExit("test-community: no literal residue sample")


CASES = [
    ("script file", "not in allowlist", put("scripts/run.sh", b"echo\n")),
    ("hooks file", "not in allowlist", put("hooks/hooks.json", b"{}")),
    ("missing skill", "missing", lambda root: (root / "skills/issue/SKILL.md").unlink()),
    ("hand edit", "drift from sources", append("skills/peek/SKILL.md", "extra\n")),
    ("command", "executable instruction", append("README.md", "curl https://github.com/grippado/x\n")),
    ("home", "environment or home reference", append("README.md", "~/.claude/projects\n")),
    ("credential", "credential", append("README.md", "ghp_" + "a" * 36 + "\n")),
    ("shared residue pattern", "private residue", append("README.md", residue_sample() + "\n")),
    ("external url", "external URL", append("README.md", "https://example.com/rules\n")),
    ("broken link", "broken link", append("README.md", "[x](NOPE.md)\n")),
    ("reference file", "self-contained", append("skills/peek/SKILL.md", "Read references/x.md\n")),
    ("too large", "over 500 KiB", append("README.md", "a " * 300000)),
    ("bad icon", "square PNG", put("icon.png", b"nope")),
    ("hooks key", "declares hooks", manifest(lambda d: d.update(hooks={}))),
    ("extra frontmatter", "frontmatter must be", lambda root: (root / "skills/peek/SKILL.md").write_text(
        (root / "skills/peek/SKILL.md").read_text().replace("name: peek", "name: peek\nallowed-tools: Bash"))),
    ("symlink", "symlink", lambda root: (root / "link.md").symlink_to(root / "README.md")),
]


def main():
    work = Path(tempfile.mkdtemp(prefix="flux-community-test."))
    failures = ["committed bundle rejected: " + e for e in CHECK.check(BUILD.OUTPUT)]
    try:
        for index, (label, expected, mutate) in enumerate(CASES):
            root = work / str(index)
            BUILD.build(root)
            mutate(root)
            errors = CHECK.check(root)
            if not any(expected in e for e in errors):
                failures.append("case not caught: %s (%s)" % (label, errors))
        original = BUILD.PLUGIN
        changed = work / "plugin"
        shutil.copytree(original, changed)
        legend = changed / "shared" / "review-legend.md"
        legend.write_text(legend.read_text(encoding="utf-8").replace("## Os seis badges", "## Badges"), encoding="utf-8")
        BUILD.PLUGIN = changed
        try:
            BUILD.entries()
            failures.append("case not caught: canonical section moved")
        except SystemExit:
            pass
        finally:
            BUILD.PLUGIN = original
    finally:
        shutil.rmtree(work)
    for failure in failures:
        print("test-community: " + failure, file=sys.stderr)
    if failures:
        sys.exit(1)
    print("test-community: committed bundle clean and %d negative cases ok" % (len(CASES) + 1))


if __name__ == "__main__":
    main()
