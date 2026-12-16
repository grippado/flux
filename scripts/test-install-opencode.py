#!/usr/bin/env python3
"""Regression checks for the OpenCode installer frontmatter subset."""

import os
import pathlib
import shutil
import subprocess
import tempfile

try:
    import yaml
except ImportError:
    yaml = None


REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
INSTALLER = REPO_ROOT / "scripts/install-opencode.sh"


def fixture(
    root,
    name,
    description,
    extra="",
    agent_fields=None,
    destination_source="flux",
    opencode_config_dir=None,
    opencode_config_same_as_dest=False,
):
    case = root / name
    plugin = case / "repo/plugins/flux"
    (plugin / ".claude-plugin").mkdir(parents=True)
    (plugin / "skills/case").mkdir(parents=True)
    (plugin / "agents").mkdir(parents=True)
    (case / "repo/scripts").mkdir(parents=True)
    shutil.copy2(INSTALLER, case / "repo/scripts/install-opencode.sh")
    (plugin / ".claude-plugin/plugin.json").write_text('{"name":"flux"}', encoding="utf-8")

    skill_frontmatter = (
        "name: case\n"
        f"description: {description}\n"
        "user-invocable: true\n"
        f"{extra}"
    )
    skill = plugin / "skills/case/SKILL.md"
    skill.write_text(f"---\n{skill_frontmatter}---\nbody\n", encoding="utf-8")

    agent = None
    if agent_fields is not None:
        agent = plugin / "agents/case-agent.md"
        agent.write_text(f"---\n{agent_fields}---\nbody\n", encoding="utf-8")

    fake_bin = case / "bin"
    fake_bin.mkdir()
    opencode = fake_bin / "opencode"
    opencode.write_text("#!/bin/sh\nprintf '%s\\n' '2.3.2'\n", encoding="utf-8")
    opencode.chmod(0o755)

    destination = case / "config/opencode"
    environment = os.environ.copy()
    environment.pop("FLUX_OPENCODE_DIR", None)
    environment.pop("XDG_CONFIG_HOME", None)
    environment.pop("OPENCODE_CONFIG_DIR", None)
    if destination_source == "flux":
        environment["FLUX_OPENCODE_DIR"] = str(destination)
    elif destination_source == "xdg":
        environment["XDG_CONFIG_HOME"] = str(destination.parent)
    else:
        raise AssertionError(f"unknown destination source: {destination_source}")
    if opencode_config_same_as_dest:
        environment["OPENCODE_CONFIG_DIR"] = str(destination)
    elif opencode_config_dir is not None:
        environment["OPENCODE_CONFIG_DIR"] = str(opencode_config_dir)
    environment["PATH"] = str(fake_bin) + os.pathsep + environment["PATH"]
    result = subprocess.run(
        [str(case / "repo/scripts/install-opencode.sh")],
        env=environment,
        capture_output=True,
        text=True,
    )
    return result, destination, skill, agent


def refused(root, name, description, extra="", agent_fields=None, message=None):
    result, destination, _, _ = fixture(root, name, description, extra, agent_fields)
    assert result.returncode != 0, f"{name}: installer accepted invalid frontmatter"
    assert not destination.exists(), f"{name}: installer created the destination on refusal"
    if message:
        assert message in result.stderr, f"{name}: missing diagnostic {message!r}: {result.stderr}"


def installed_description(destination, path):
    document = path.read_text(encoding="utf-8")
    frontmatter = document.split("---", 2)[1]
    return yaml.safe_load(frontmatter) if yaml else frontmatter


def main():
    with tempfile.TemporaryDirectory(prefix="flux-opencode-installer-") as temporary:
        root = pathlib.Path(temporary)

        for name, character, codepoint in (
            ("nul", "\x00", "U+0000"),
            ("del", "\x7f", "U+007F"),
            ("c1", "\u0090", "U+0090"),
            ("nel", "\u0085", "U+0085"),
            ("line-separator", "\u2028", "U+2028"),
            ("paragraph-separator", "\u2029", "U+2029"),
            ("noncharacter", "\ufffe", "U+FFFE"),
        ):
            refused(root, name, f"safe # {character}", message=codepoint)

        for name, whitespace in (
            ("nbsp-line", "\u00a0"),
            ("ideographic-space-line", "\u3000"),
        ):
            refused(root, name, f"safe\n{whitespace}\n", message="linha de frontmatter")

        for name, flow_value in (
            ("flow-hash", "[#a]"),
            ("flow-comment", "[a, #b]"),
            ("flow-open-brace", "[a{]"),
            ("flow-close-brace", "[a}b]"),
            ("flow-question", "[a?]"),
            ("flow-colon", "[:a]"),
        ):
            refused(root, name, "safe", f"requires: {flow_value}\n")

        for value in ("null", "~", "true", "yes", "on", "123", "0x1f", ".inf", "2026-01-01"):
            parsed = yaml.safe_load(f"description: {value}\n") if yaml else None
            assert yaml is None or not isinstance(parsed["description"], str)
            refused(root, "typed-" + value.replace("/", "-"), value, message="resolvido pelo YAML")

        refused(
            root,
            "typed-agent-name",
            "safe",
            agent_fields="name: on\ndescription: safe\nreadonly: true\n",
            message="resolvido pelo YAML como booleano",
        )

        value = "2026-1-2"
        parsed = yaml.safe_load(f"description: {value}\n") if yaml else None
        assert yaml is None or parsed["description"] == value
        result, destination, skill, agent = fixture(
            root,
            "plain-string-values",
            value,
            "requires: [a]\n",
            'name: case-agent\ndescription: "on"\nreadonly: true\n',
        )
        assert result.returncode == 0, result.stderr
        command = installed_description(destination, destination / "commands/flux/case.md")
        generated_agent = installed_description(destination, destination / "agents/flux-case-agent.md")
        if yaml:
            skill_source = yaml.safe_load(skill.read_text(encoding="utf-8").split("---", 2)[1])
            agent_source = yaml.safe_load(agent.read_text(encoding="utf-8").split("---", 2)[1])
            assert command["description"] == skill_source["description"] == parsed["description"]
            assert generated_agent["description"] == agent_source["description"] == "on"
            assert generated_agent["permissions"][0]["effect"] == "deny"
            assert generated_agent["permissions"][1]["effect"] == "allow"
        else:
            assert '"2026-1-2"' in command
            assert '"on"' in generated_agent

        result, _, _, _ = fixture(
            root,
            "opencode-config-same",
            "safe",
            opencode_config_same_as_dest=True,
        )
        assert result.returncode == 0, result.stderr
        assert "OPENCODE_CONFIG_DIR está definida" not in result.stderr

        result, _, _, _ = fixture(
            root,
            "opencode-config-different",
            "safe",
            opencode_config_dir=root / "different-config",
        )
        assert result.returncode == 0, result.stderr
        assert "OPENCODE_CONFIG_DIR está definida" in result.stderr

        result, _, _, _ = fixture(
            root,
            "xdg-custom",
            "safe",
            destination_source="xdg",
        )
        assert result.returncode == 0, result.stderr
        assert "o destino veio de XDG_CONFIG_HOME" in result.stderr

    print("OpenCode installer frontmatter regression checks passed.")
    if yaml:
        print(f"Value differential checked with PyYAML {yaml.__version__}.")
    else:
        print("PyYAML unavailable; fixed-value comparisons ran without the optional differential oracle.")


if __name__ == "__main__":
    main()
