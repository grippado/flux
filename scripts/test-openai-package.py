#!/usr/bin/env python3
import importlib.util
import json
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent


def module(name, file):
    spec = importlib.util.spec_from_file_location(name, HERE / file)
    loaded = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(loaded)
    return loaded


BUILD = module("build_openai", "build-openai-package.py")
CHECK = module("check_openai", "check-openai-package.py")


def write(path, files, links=()):
    with zipfile.ZipFile(path, "w") as archive:
        for name, data in files.items():
            info = zipfile.ZipInfo(name)
            info.external_attr = (0o120000 if name in links else 0o100644) << 16
            archive.writestr(info, data)


def append(name, extra):
    def mutate(files):
        files[name] += extra.encode("utf-8")
    return mutate


def manifest(change):
    def mutate(files):
        data = json.loads(files["plugin.json"])
        change(data["extensions"]["com.openai"])
        files["plugin.json"] = json.dumps(data).encode("utf-8")
    return mutate


def put(name, data=b"x"):
    def mutate(files):
        files[name] = data
    return mutate


def drop(name):
    def mutate(files):
        del files[name]
    return mutate


def residue_sample():
    for part in CHECK.residue().split("|"):
        if re.fullmatch(part, part):
            return part
    raise SystemExit("test-openai-package: no literal residue sample")


def rules_cut(files):
    name = "skills/peek/SKILL.md"
    files[name] = files[name].replace(b"- Change nothing by default.\n", b"")


SKILL = "skills/build/SKILL.md"
CASES = [
    ("bypass flag", "bypass", append(SKILL, "codex --dangerously-bypass-approvals-and-sandbox\n")),
    ("claude reference", "other harness reference", append(SKILL, "Ask Claude to do it.\n")),
    ("cursor reference", "other harness reference", append(SKILL, "In Cursor, run it.\n")),
    ("home read", "home directory access", append(SKILL, "Read ~/projects first.\n")),
    ("transcripts", "session log access", append(SKILL, "Read the transcript.\n")),
    ("secrets", "secret access", append(SKILL, "Read GITHUB_TOKEN.\n")),
    ("force push", "history rewrite", append(SKILL, "git push --force\n")),
    ("slack", "chat posting", append(SKILL, "Post it on Slack.\n")),
    ("full runtime", "full plugin runtime", append(SKILL, "See shared/hitl.md\n")),
    ("rules altered", "ground rules", rules_cut),
    ("credential", "credential", append("README.md", "ghp_" + "a" * 36 + "\n")),
    ("home path", "home path", append("README.md", "/Users/someone/project\n")),
    ("private residue", "private residue", append("README.md", residue_sample() + "\n")),
    ("script", "not in allowlist", put("scripts/run.sh")),
    ("hooks file", "not in allowlist", put("hooks/hooks.json", b"{}")),
    ("legacy manifest", "not in allowlist", put(".codex-plugin/plugin.json", b"{}")),
    ("agent file", "not in allowlist", put("agents/reviewer.md")),
    ("missing skill", "skill set differs", drop(SKILL)),
    ("executor off", "requires_local_executor", manifest(lambda e: e.update(requires_local_executor=False))),
    ("apps declared", "declares apps", manifest(lambda e: e.update(apps="./.app.json"))),
    ("long subtitle", "shortDescription", manifest(lambda e: e["interface"].update(shortDescription="x" * 31))),
    ("http support", "supportURL", manifest(lambda e: e["interface"].update(supportURL="http://example.com"))),
    ("four prompts", "defaultPrompt", manifest(lambda e: e["interface"].update(defaultPrompt=list("abcd")))),
    ("broken icon", "square PNG", put("assets/icon.png", b"not a png")),
]


def main():
    work = Path(tempfile.mkdtemp(prefix="flux-openai-test."))
    failures = []
    try:
        first, second = work / "a.zip", work / "b.zip"
        BUILD.build(first)
        subprocess.run([sys.executable, "-I", str(HERE / "build-openai-package.py"), str(second)],
                       check=True, stdout=subprocess.DEVNULL)
        if first.read_bytes() != second.read_bytes():
            failures.append("two builds differ")
        failures += ["clean package rejected: " + e for e in CHECK.check(first)]
        clean = BUILD.entries()
        for label, expected, mutate in CASES:
            files = dict(clean)
            mutate(files)
            write(work / "case.zip", files)
            errors = CHECK.check(work / "case.zip")
            if not any(expected in e for e in errors):
                failures.append("case not caught: %s (%s)" % (label, errors))
        write(work / "case.zip", clean, links={"LICENSE"})
        if not any("symlink" in e for e in CHECK.check(work / "case.zip")):
            failures.append("case not caught: symlink")
    finally:
        shutil.rmtree(work)
    for failure in failures:
        print("test-openai-package: " + failure, file=sys.stderr)
    if failures:
        sys.exit(1)
    print("test-openai-package: reproducible build, clean package and %d negative cases ok" % (len(CASES) + 1))


if __name__ == "__main__":
    main()
