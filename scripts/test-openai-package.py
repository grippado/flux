#!/usr/bin/env python3
import importlib.util
import json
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


CASES = [
    ("bypass flag", "permission bypass flag", append("README.md", "claude --dangerously-skip-permissions\n")),
    ("credential", "credential", append("README.md", "ghp_" + "a" * 36 + "\n")),
    ("home path", "home path", append("README.md", "/Users/someone/project\n")),
    ("private residue", "private residue", append("README.md", "~/.notes/x\n")),
    ("employer name", "private residue", append("shared/hitl.md", "rf-monorepo\n")),
    ("cli file", "not in allowlist", put("cli/src/index.ts")),
    ("hooks file", "not in allowlist", put("hooks/hooks.json", b"{}")),
    ("missing shared", "unresolved reference", drop("shared/hitl.md")),
    ("missing skill", "skill set differs", drop("skills/land/SKILL.md")),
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
        sources = {r["file"]: (BUILD.PLUGIN / r["file"]).read_bytes() for r in BUILD.load(BUILD.STORE / "replacements.json")}
        sources["skills/build/SKILL.md"] = b"changed"
        try:
            BUILD.sanitize(sources)
            failures.append("case not caught: replacement drift")
        except SystemExit:
            pass
        write(work / "case.zip", clean, links={"LICENSE"})
        if not any("symlink" in e for e in CHECK.check(work / "case.zip")):
            failures.append("case not caught: symlink")
    finally:
        shutil.rmtree(work)
    for failure in failures:
        print("test-openai-package: " + failure, file=sys.stderr)
    if failures:
        sys.exit(1)
    print("test-openai-package: reproducible build, clean package and %d negative cases ok" % (len(CASES) + 2))


if __name__ == "__main__":
    main()
