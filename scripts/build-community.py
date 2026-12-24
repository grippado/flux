#!/usr/bin/env python3
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLUGIN = ROOT / "plugins" / "flux"
SOURCE = ROOT / "community" / "src"
OUTPUT = ROOT / "community" / "flux-drafts"
SKILLS = ("issue", "peek", "prospect", "refine", "review")
STATIC = (".claude-plugin/plugin.json", "README.md", "PRIVACY.md", "TERMS.md", "SUPPORT.md", "icon.png")

REVIEW_RULES = (
    ("shared/review-legend.md", "## Os seis badges", (
        ('viola "MUST"/"NEVER" do CLAUDE.md', "viola uma regra obrigatória que o usuário forneceu"),
        ("Fica só no vault", "Não é para publicar"),
    )),
    ("shared/review-legend.md", "## Regras de STATUS", (
        ("Calculadas a partir dos badges presentes (substituem as regras da legenda emoji):",
         "Calculadas a partir dos badges presentes:"),
        ("O STATUS é calculado só com os findings da rodada. A regra normativa de elegibilidade para aprovar — "
         "incluindo bloqueios de rodadas anteriores e a completude da coleta — vive no Passo 4c do "
         "[`flux:review`](../skills/review/SKILL.md). Esta legenda traduz o STATUS e não duplica esse contrato.\n\n",
         ""),
    )),
    ("agents/pr-reviewer.md", "## Checklist de análise", ()),
)

SCOPE_SIGNALS = (
    ("shared/scope-gate.md", "## Os sinais", (
        ("| **motor `autonomo`** (só no `flux:build`) | sem os gates do repo, errar grande custa mais "
         "— herdado da resolução do Step 2, caminho C |\n", ""),
    )),
    ("shared/scope-gate.md", "## Como contar (para os consumidores não divergirem)", (
        ("no sentido do\n  `${FLUX_ROOT}/shared/issue-template.md`: atravessa", "assim: atravessa"),
    )),
    ("shared/scope-gate.md", "## As três faixas", ()),
)

ISSUE_FORMAT = (
    ("shared/issue-template.md", "## Título", (
        ("`[contexto]: [verbo de ação] [assunto]`, em PT-BR.",
         "`[contexto]: [verbo de ação] [assunto]`, no idioma da resposta."),
        ("`backoffice: garantir registro duplo de\ncomponente Gravity`",
         "`acme-web: garantir registro duplo de\ncomponente compartilhado`"),
        ("agendamento de comunicado", "agendamento de convite"),
    )),
    ("shared/issue-template.md", "## Seções por tipo", (
        ("Herdadas do `to-issue` (`.../core/skills/to-issue/references/{tipo}.md`), com a seção de "
         "embasamento\ninserida logo após a principal.",
         "A seção de embasamento entra logo após a principal."),
        (" Mesmo espírito do `## TL;DR` dos boards\n  ([`board-template.md`](board-template.md)), para não "
         "inventar estilo novo.", ""),
    )),
)

REFERENCES = {
    "peek": ("Regras de review", REVIEW_RULES),
    "review": ("Regras de review", REVIEW_RULES),
    "refine": ("Sinais de escopo", SCOPE_SIGNALS),
    "issue": ("Formato de issue", ISSUE_FORMAT),
}


def section(path, heading):
    lines = path.read_text(encoding="utf-8").split("\n")
    fenced = False
    start = None
    for index, line in enumerate(lines):
        if line.startswith("```"):
            fenced = not fenced
        if fenced:
            continue
        if start is None and line == heading:
            start = index
        elif start is not None and line.startswith("## "):
            return "\n".join(lines[start:index]).rstrip() + "\n"
    if start is None:
        raise SystemExit("build-community: heading %r not found in %s" % (heading, path.name))
    return "\n".join(lines[start:]).rstrip() + "\n"


def reference(title, parts):
    blocks = ["## Reference: " + title + "\n"]
    for name, heading, rules in parts:
        body = section(PLUGIN / name, heading)
        for old, new in rules:
            found = body.count(old)
            if found != 1:
                raise SystemExit("build-community: %s %s: %r found %d times" % (name, heading, old[:40], found))
            body = body.replace(old, new)
        blocks.append("#" + body.replace("\n## ", "\n### ").replace("\n### Conteúdo", "\n#### Conteúdo"))
    return "\n".join(blocks).rstrip()


def entries():
    files = {name: (SOURCE / "static" / name).read_bytes() for name in STATIC}
    files["LICENSE"] = (ROOT / "LICENSE").read_bytes()
    guardrails = (SOURCE / "guardrails.md").read_text(encoding="utf-8").rstrip()
    for skill in SKILLS:
        body = (SOURCE / "skills" / skill / "SKILL.md").read_text(encoding="utf-8")
        if body.count("{{guardrails}}") != 1:
            raise SystemExit("build-community: %s must include the guardrails once" % skill)
        if body.count("{{reference}}") != (1 if skill in REFERENCES else 0):
            raise SystemExit("build-community: %s must include its reference once" % skill)
        body = body.replace("{{guardrails}}", guardrails)
        if skill in REFERENCES:
            body = body.replace("{{reference}}", reference(*REFERENCES[skill]))
        files["skills/%s/SKILL.md" % skill] = body.encode("utf-8")
    return files


def build(out):
    files = entries()
    if out.exists():
        shutil.rmtree(out)
    for name, data in sorted(files.items()):
        target = out / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)


if __name__ == "__main__":
    destination = Path(sys.argv[1]) if len(sys.argv) > 1 else OUTPUT
    build(destination)
    print("build-community: " + str(destination))
