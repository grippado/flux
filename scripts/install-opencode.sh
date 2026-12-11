#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$REPO_ROOT/plugins/flux"
DEST="${FLUX_OPENCODE_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/opencode}"

if [ ! -f "$SRC/.claude-plugin/plugin.json" ] || [ ! -d "$SRC/skills" ]; then
  echo "erro: $SRC não parece o plugin do flux." >&2
  echo "rode este script de dentro do checkout do flux." >&2
  exit 1
fi

if command -v opencode >/dev/null 2>&1; then
  OC_VERSION="$(opencode --version 2>/dev/null | head -n 1 || true)"
  OC_MAJOR="$(printf '%s\n' "$OC_VERSION" | sed -n 's/^[^0-9]*\([0-9][0-9]*\)\..*/\1/p')"
  if [ -z "$OC_MAJOR" ]; then
    echo "aviso: não consegui ler a versão do OpenCode ('$OC_VERSION'); o flux exige OpenCode 2.x." >&2
  elif [ "$OC_MAJOR" -lt 2 ]; then
    echo "erro: OpenCode $OC_VERSION detectado. O flux só suporta OpenCode 2.x (V2)." >&2
    echo "atualize o OpenCode e rode este script de novo. Nada foi instalado." >&2
    exit 1
  fi
else
  echo "aviso: binário 'opencode' não encontrado no PATH; instalando mesmo assim (o flux exige OpenCode 2.x)." >&2
fi

PYTHON=""
for candidate in python3 python; do
  if command -v "$candidate" >/dev/null 2>&1; then PYTHON="$candidate"; break; fi
done
[ -n "$PYTHON" ] || { echo "erro: python3 não encontrado (necessário para gerar commands e agents)." >&2; exit 2; }

"$PYTHON" - "$SRC" "$DEST" "$HOME" <<'PY'
import glob, json, os, re, shutil, sys, tempfile

src, dest, home = sys.argv[1], sys.argv[2], sys.argv[3]
MANIFEST = '.flux-install.json'
STAGING_PREFIX = '.flux-install-'
OWNED_PATTERNS = {
    'skills': re.compile(r'^skills/flux-[^/]+$'),
    'commands': re.compile(r'^commands/flux/[^/]+\.md$'),
    'agents': re.compile(r'^agents/flux-[^/]+\.md$'),
}
KEY_LINE = re.compile(r'^([A-Za-z_][A-Za-z0-9_-]*):(?:[ \t]+(.*?))?[ \t]*$')
BLOCK_SCALAR = re.compile(r'^[>|][-+0-9]*[ \t]*(#.*)?$')
NAME_RE = re.compile(r'^[a-z0-9][a-z0-9-]*$')
warnings = []

YAML_BOOL = re.compile(r'^(?:yes|Yes|YES|no|No|NO|true|True|TRUE|false|False|FALSE|on|On|ON|off|Off|OFF)$')
YAML_NULL = re.compile(r'^(?:~|null|Null|NULL)$')
YAML_INT = re.compile(r'''^(?:[-+]?0b[0-1_]+
                    |[-+]?0[0-7_]+
                    |[-+]?(?:0|[1-9][0-9_]*)
                    |[-+]?0x[0-9a-fA-F_]+
                    |[-+]?[1-9][0-9_]*(?::[0-5]?[0-9])+)$''', re.X)
YAML_FLOAT = re.compile(r'''^(?:[-+]?(?:[0-9][0-9_]*)\.[0-9_]*(?:[eE][-+][0-9]+)?
                    |\.[0-9][0-9_]*(?:[eE][-+][0-9]+)?
                    |[-+]?[0-9][0-9_]*(?::[0-5]?[0-9])+\.[0-9_]*
                    |[-+]?\.(?:inf|Inf|INF)
                    |\.(?:nan|NaN|NAN))$''', re.X)
YAML_TIMESTAMP = re.compile(r'''^(?:[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]
                    |[0-9][0-9][0-9][0-9]-[0-9][0-9]?-[0-9][0-9]?
                     (?:[Tt]|[ \t]+)[0-9][0-9]?
                     :[0-9][0-9]:[0-9][0-9](?:\.[0-9]*)?
                     (?:[ \t]*(?:Z|[-+][0-9][0-9]?(?::[0-9][0-9])?))?)$''', re.X)


def yaml_printable(char):
    codepoint = ord(char)
    if codepoint in (0x85, 0x2028, 0x2029):
        return False
    return (
        codepoint in (0x09, 0x0A, 0x0D)
        or 0x20 <= codepoint <= 0x7E
        or 0xA0 <= codepoint <= 0xD7FF
        or 0xE000 <= codepoint <= 0xFFFD
        or 0x10000 <= codepoint <= 0x10FFFF
    )


def validate_frontmatter_chars(path, lines):
    for number, line in enumerate(lines, start=2):
        for column, char in enumerate(line, start=1):
            # CRLF is normalized before this check; a remaining CR can also
            # split a YAML comment into a hidden line.
            if char == '\r' or not yaml_printable(char):
                raise Refused(
                    f'{path}:{number}:{column}: caractere fora do conjunto imprimível do YAML '
                    f'(U+{ord(char):04X})'
                )


def implicit_yaml_type(raw):
    # PyYAML 6.x uses YAML 1.1 implicit resolvers for these core scalar types.
    for kind, pattern in (
        ('nulo', YAML_NULL),
        ('booleano', YAML_BOOL),
        ('inteiro', YAML_INT),
        ('float', YAML_FLOAT),
        ('timestamp', YAML_TIMESTAMP),
    ):
        if pattern.match(raw):
            return kind
    return None


class Refused(Exception):
    pass


def parse_frontmatter(path):
    try:
        with open(path, encoding='utf-8') as handle:
            text = handle.read()
    except UnicodeDecodeError as exc:
        raise Refused(f'{path}: arquivo que não é UTF-8 válido ({exc.reason}, byte {exc.start})')
    text = text.replace('\r\n', '\n')
    lines = text.split('\n')
    if not lines or lines[0] != '---':
        raise Refused(f'{path}: não começa com frontmatter (---)')
    try:
        close = lines.index('---', 1)
    except ValueError:
        raise Refused(f'{path}: frontmatter sem a linha --- de fechamento')
    head = lines[1:close]
    validate_frontmatter_chars(path, head)
    body = '\n'.join(lines[close + 1:]).lstrip('\n')
    fields = {}
    stack = [(0, 'map', False)]
    pending = None
    for number, line in enumerate(head, start=2):
        if not line.strip(' \t'):
            continue
        indent = line[:len(line) - len(line.lstrip(' \t'))]
        if '\t' in indent:
            raise Refused(f'{path}:{number}: tab na indentação de bloco aninhado; use espaços')
        if line.lstrip(' \t').startswith('#'):
            continue
        content = line.lstrip(' \t').rstrip(' ')
        if content.endswith('\t'):
            raise Refused(f'{path}:{number}: tab no fim da linha; use espaços')
        pending = block_line(f'{path}:{number}', number, len(indent), content, stack, pending, fields)
    return fields, body


def is_item(content):
    return content == '-' or content.startswith('- ')


def block_line(where, number, depth, content, stack, pending, fields):
    item = is_item(content)
    if pending is not None:
        owner, column = pending
        if depth > column and not item and not KEY_LINE.match(content):
            top_value(f'{where}: valor', content)
            return None
        if depth > column or (owner == 'key' and depth == column and item):
            stack.append((depth, 'seq' if item else 'map', depth == column))
            return node_line(where, number, depth, content, stack, fields)
    while stack[-1][0] > depth or (stack[-1][2] and stack[-1][0] == depth and not item):
        stack.pop()
    if stack[-1][0] != depth:
        if len(stack) == 1:
            raise Refused(f'{where}: linha indentada fora de um bloco aninhado; o parser só entende escalar em uma linha')
        raise Refused(f'{where}: indentação que não casa com nenhum nível aberto do bloco aninhado')
    if stack[-1][1] == 'seq' and not item:
        raise Refused(f'{where}: chave ou escalar no nível de uma lista; esperava um item "- "')
    if stack[-1][1] == 'map' and item:
        raise Refused(f'{where}: item "- " no nível de um mapa; esperava chave: valor')
    return node_line(where, number, depth, content, stack, fields)


def node_line(where, number, depth, content, stack, fields):
    column = depth
    while is_item(content):
        rest = content[1:].lstrip(' ')
        if rest == '' or rest.startswith('#'):
            return ('dash', column)
        column += len(content) - len(rest)
        content = rest
        if is_item(content):
            stack.append((column, 'seq', False))
        elif KEY_LINE.match(content):
            stack.append((column, 'map', False))
    match = KEY_LINE.match(content)
    if not match:
        if column == depth:
            raise Refused(f'{where}: linha de frontmatter que o parser não entende: {content!r}')
        top_value(f'{where}: item', content)
        return None
    key, value = match.group(1), match.group(2) or ''
    if '\t' in content[len(key) + 1:len(content) - len(value)]:
        raise Refused(f'{where}: tab entre {key}: e o valor; use espaço')
    if value.startswith('#'):
        value = ''
    if len(stack) == 1:
        if key in fields:
            raise Refused(f'{where}: chave {key} repetida')
        fields[key] = (number, value)
    if BLOCK_SCALAR.match(value):
        raise Refused(f'{where}: {key} em bloco > ou | não é suportado; use escalar entre aspas numa linha')
    if value == '':
        return ('key', column)
    top_value(f'{where}: {key}', value)
    return None


def top_value(where, raw):
    if raw.startswith('['):
        if not raw.endswith(']') and re.search(r'\][ \t]+#', raw):
            raise Refused(f'{where} com comentário inline; tire o comentário ou ponha o valor entre aspas')
        if not raw.endswith(']'):
            raise Refused(f'{where} lista entre colchetes sem fechamento na mesma linha')
        inner = raw[1:-1].strip(' \t')
        if any(char in inner for char in '[]{}'):
            raise Refused(f'{where} lista entre colchetes aninhada ou com colchete solto; ponha o valor entre aspas')
        if inner:
            for item in inner.split(','):
                item = item.strip(' \t')
                quoted = item.startswith('"') or item.startswith("'")
                if item.startswith(':') or ('?' in item and not quoted):
                    raise Refused(f'{where} item de lista entre colchetes contém indicador YAML; ponha o valor entre aspas')
                scalar_value(where, item)
        return
    scalar_value(where, raw)


def unquoted_colon(where, raw):
    if ': ' in raw or ':\t' in raw or raw.endswith(':'):
        raise Refused(f'{where} sem aspas contém dois-pontos seguido de espaço; ponha o valor entre aspas')


def utf8(where, value):
    try:
        value.encode('utf-8')
    except UnicodeEncodeError as exc:
        raise Refused(f'{where} com caractere que não é UTF-8 válido ({exc.reason})')
    for char in value:
        if not yaml_printable(char):
            raise Refused(f'{where} com caractere fora do conjunto imprimível do YAML (U+{ord(char):04X})')
    return value


def scalar(path, fields, key):
    if key not in fields:
        return None
    number, raw = fields[key]
    where = f'{path}:{number}: {key}'
    value = scalar_value(where, raw)
    if key in ('name', 'description') and not raw.startswith(("'", '"')):
        resolved = implicit_yaml_type(raw)
        if resolved:
            raise Refused(f'{where} sem aspas é resolvido pelo YAML como {resolved}; ponha o valor entre aspas')
    return value


def scalar_value(where, raw):
    if raw == '':
        raise Refused(f'{where} não é um escalar em uma linha')
    if raw.startswith('"'):
        if len(raw) < 2 or not raw.endswith('"'):
            raise Refused(f'{where} entre aspas duplas sem fechamento, ou com algo depois das aspas')
        try:
            value = json.loads(raw)
        except ValueError as exc:
            raise Refused(f'{where} com escape inválido ({exc})')
        if not isinstance(value, str):
            raise Refused(f'{where} não é uma string')
        return utf8(where, value)
    if raw.startswith("'"):
        inner = raw[1:-1]
        if len(raw) < 2 or not raw.endswith("'") or "'" in inner.replace("''", ''):
            raise Refused(f'{where} entre aspas simples malformado')
        return inner.replace("''", "'")
    if raw[0] in '#:':
        raise Refused(f'{where} começa com indicador YAML, forma que o parser não entende; ponha o valor entre aspas')
    if raw[0] in '[]{},&*!%@`|>-?' or raw.startswith('<<'):
        raise Refused(f'{where} começa com {raw[:2] if raw.startswith("<<") else raw[0]!r}, forma YAML que o parser não entende; ponha o valor entre aspas')
    if ' #' in raw or '\t#' in raw:
        raise Refused(f'{where} com comentário inline; tire o comentário ou ponha o valor entre aspas')
    if '\t' in raw:
        raise Refused(f'{where} sem aspas contém tab; ponha o valor entre aspas')
    unquoted_colon(where, raw)
    return raw


def flag(path, fields, key):
    if key not in fields:
        return False
    number, raw = fields[key]
    if raw not in ('true', 'false'):
        raise Refused(f'{path}:{number}: {key} precisa ser true ou false, sem comentário (recebi {raw!r})')
    return raw == 'true'


def command_template(skill_id):
    return (
        f'Carregue a skill `{skill_id}` com a tool `skill` e siga-a integralmente.\n\n'
        'Argumentos do usuário: $ARGUMENTS\n'
    )


def command_content(skill_id, description):
    return (
        '---\n'
        'description: ' + json.dumps(description, ensure_ascii=False) + '\n'
        '---\n\n' + command_template(skill_id)
    )


readonly_rules = [
    ('*', 'deny'),
    ('read', 'allow'),
    ('grep', 'allow'),
    ('glob', 'allow'),
    ('shell', 'allow'),
    ('external_directory', 'allow'),
]


def agent_content(description, readonly, body):
    out = ['---\n', 'description: ' + json.dumps(description, ensure_ascii=False) + '\n', 'mode: subagent\n']
    if readonly:
        out.append('permissions:\n')
        for action, effect in readonly_rules:
            out.append(f'  - action: {json.dumps(action)}\n')
            out.append('    resource: "*"\n')
            out.append(f'    effect: {effect}\n')
    out.append('---\n\n')
    out.append(body)
    return ''.join(out)


def skill_link_is_ours(abs_path, verb):
    if not os.path.islink(abs_path):
        return False
    target = os.readlink(abs_path).rstrip('/')
    return target.endswith(os.path.join('plugins', 'flux', 'skills', verb))


def read_text(abs_path):
    try:
        with open(abs_path, encoding='utf-8') as handle:
            return handle.read()
    except (OSError, UnicodeDecodeError):
        return None


def load_manifest():
    path = os.path.join(dest, MANIFEST)
    if not os.path.lexists(path):
        return None
    try:
        with open(path, encoding='utf-8') as handle:
            data = json.load(handle)
    except (OSError, ValueError) as exc:
        raise Refused(f'{path}: manifesto de instalação ilegível ({exc}); corrija ou remova o arquivo e rode de novo')
    if not isinstance(data, dict):
        raise Refused(f'{path}: manifesto de instalação não é um objeto JSON')
    listed = set()
    for kind, pattern in OWNED_PATTERNS.items():
        entries = data.get(kind, [])
        if not isinstance(entries, list):
            raise Refused(f'{path}: campo {kind} não é uma lista')
        for rel in entries:
            if (not isinstance(rel, str) or os.path.isabs(rel) or '..' in rel.split('/')
                    or os.path.normpath(rel) != rel or not pattern.match(rel)):
                warnings.append(f'entrada {rel!r} do manifesto ignorada: fora dos caminhos que o instalador gera')
                continue
            listed.add(rel)
    return listed


try:
    verbs = sorted(
        os.path.basename(d) for d in glob.glob(os.path.join(src, 'skills', '*'))
        if os.path.isfile(os.path.join(d, 'SKILL.md'))
    )
    desired = {}
    skill_of_command = {}
    for verb in verbs:
        skill_id = 'flux-' + verb
        skill_md = os.path.join(src, 'skills', verb, 'SKILL.md')
        fields, _ = parse_frontmatter(skill_md)
        skill_name = scalar(skill_md, fields, 'name')
        if skill_name != verb:
            raise Refused(f'{skill_md}: name {skill_name!r} precisa existir e ser igual ao diretório do verbo ({verb!r})')
        if not flag(skill_md, fields, 'user-invocable'):
            raise Refused(f'{skill_md}: user-invocable precisa ser true para o verbo virar command')
        description = scalar(skill_md, fields, 'description') or f'flux {verb}'
        link_rel = 'skills/' + skill_id
        command_rel = f'commands/flux/{verb}.md'
        desired[link_rel] = ('link', os.path.join(src, 'skills', verb))
        desired[command_rel] = ('file', command_content(skill_id, description))
        skill_of_command[command_rel] = link_rel
    for agent_file in sorted(glob.glob(os.path.join(src, 'agents', '*.md'))):
        fields, body = parse_frontmatter(agent_file)
        name = scalar(agent_file, fields, 'name') or os.path.splitext(os.path.basename(agent_file))[0]
        if not NAME_RE.match(name):
            raise Refused(f'{agent_file}: name {name!r} não serve como nome de arquivo de agent')
        description = scalar(agent_file, fields, 'description') or name
        readonly = flag(agent_file, fields, 'readonly')
        desired[f'agents/flux-{name}.md'] = ('file', agent_content(description, readonly, body))
    listed = load_manifest()
except Refused as exc:
    print(f'erro: {exc}', file=sys.stderr)
    print(f'nada foi alterado em {dest}.', file=sys.stderr)
    sys.exit(1)


def existing_namespace():
    found = set()
    for entry in glob.glob(os.path.join(dest, 'skills', 'flux-*')):
        found.add('skills/' + os.path.basename(entry))
    for entry in glob.glob(os.path.join(dest, 'commands', 'flux', '*.md')):
        found.add('commands/flux/' + os.path.basename(entry))
    for entry in glob.glob(os.path.join(dest, 'agents', 'flux-*.md')):
        found.add('agents/' + os.path.basename(entry))
    return found


def already_current(rel):
    kind, payload = desired[rel]
    abs_path = os.path.join(dest, rel)
    if kind == 'link':
        return os.path.islink(abs_path) and os.readlink(abs_path) == payload
    return not os.path.islink(abs_path) and os.path.isfile(abs_path) and read_text(abs_path) == payload


def is_ours(rel):
    if listed is None or rel not in listed:
        return False
    abs_path = os.path.join(dest, rel)
    if not os.path.lexists(abs_path):
        return False
    if rel.startswith('skills/'):
        return skill_link_is_ours(abs_path, rel[len('skills/flux-'):])
    return not os.path.islink(abs_path) and os.path.isfile(abs_path)


foreign_items = []


def foreign(abs_path):
    foreign_items.append(abs_path)
    if listed is None:
        return (f'{abs_path} já existe e não há manifesto de instalação em {dest} para provar que é do flux; '
                'tratado como de terceiro')
    return f'{abs_path} já existe e não consta do manifesto de instalação; tratado como de terceiro'


present = existing_namespace()
writes, kept, blocked, orphans = [], [], set(), []
for rel in sorted(desired, key=lambda item: (not item.startswith('skills/'), item)):
    if rel in skill_of_command and skill_of_command[rel] in blocked:
        abs_path = os.path.join(dest, rel)
        if is_ours(rel):
            orphans.append(rel)
        elif os.path.lexists(abs_path):
            skill_id = skill_of_command[rel][len('skills/'):]
            warnings.append(f'{foreign(abs_path)}; mantido sem sobrescrever, porque a skill {skill_id} também é de terceiro')
        continue
    abs_path = os.path.join(dest, rel)
    if not os.path.lexists(abs_path) or (is_ours(rel) and not already_current(rel)):
        writes.append(rel)
    elif already_current(rel):
        kept.append(rel)
    else:
        blocked.add(rel)
        if rel.startswith('skills/'):
            verb = rel[len('skills/flux-'):]
            warnings.append(f'{foreign(abs_path)}; mantido, /flux/{verb} não instalado')
        else:
            warnings.append(f'{foreign(abs_path)}; mantido sem sobrescrever')

for verb in verbs:
    skill_id = 'flux-' + verb
    for other in (os.path.join(home, '.claude', 'skills', skill_id), os.path.join(home, '.agents', 'skills', skill_id)):
        if os.path.lexists(other):
            warnings.append(f'skill {skill_id} também existe em {other}; no OpenCode a última carregada vence')

for rel in sorted(present - set(desired)):
    if is_ours(rel):
        orphans.append(rel)
    else:
        warnings.append(f'{foreign(os.path.join(dest, rel))}; mantido')
if listed is not None:
    for rel in sorted(listed - present - set(desired)):
        warnings.append(f'{rel} consta do manifesto mas não existe mais; esquecido')

for sub in ('skills', os.path.join('commands', 'flux'), 'agents'):
    os.makedirs(os.path.join(dest, sub), exist_ok=True)
for stale in glob.glob(os.path.join(dest, STAGING_PREFIX + '*')):
    if os.path.isdir(stale) and not os.path.islink(stale):
        shutil.rmtree(stale, ignore_errors=True)

staging = tempfile.mkdtemp(prefix=STAGING_PREFIX, dir=dest)
try:
    for index, rel in enumerate(writes):
        kind, payload = desired[rel]
        staged = os.path.join(staging, str(index))
        if kind == 'link':
            os.symlink(payload, staged)
        else:
            with open(staged, 'w', encoding='utf-8') as out:
                out.write(payload)
        os.replace(staged, os.path.join(dest, rel))
    for rel in orphans:
        os.remove(os.path.join(dest, rel))
    installed = set(writes) | set(kept)
    record = {
        'generated_by': 'scripts/install-opencode.sh',
        'source': src,
    }
    for kind in OWNED_PATTERNS:
        record[kind] = sorted(rel for rel in installed if rel.startswith(kind + '/'))
    staged = os.path.join(staging, MANIFEST)
    with open(staged, 'w', encoding='utf-8') as out:
        json.dump(record, out, ensure_ascii=False, indent=2)
        out.write('\n')
    os.replace(staged, os.path.join(dest, MANIFEST))
finally:
    shutil.rmtree(staging, ignore_errors=True)

if listed is None and foreign_items:
    warnings.append(
        f'{dest} não tinha manifesto de instalação, e {len(foreign_items)} item(ns) flux-* que já estavam lá ficaram '
        'como de terceiro. Se vieram de uma instalação anterior do flux, apague-os e rode este script de novo'
    )
for message in warnings:
    print('aviso: ' + message, file=sys.stderr)
if listed is not None:
    origin = 'pelo manifesto anterior'
elif present:
    origin = 'sem manifesto anterior: só o que já era idêntico ao gerado foi adotado'
else:
    origin = 'instalação nova'
print(f'{len(writes)} itens escritos, {len(kept)} já atualizados, {len(orphans)} removidos por não serem mais gerados ({origin})')
print(f"{len(record['skills'])} skills ligadas por symlink, {len(record['commands'])} commands, {len(record['agents'])} agents")
print(f'manifesto de instalação: {os.path.join(dest, MANIFEST)}')
installed_verbs = ['/flux/' + os.path.splitext(os.path.basename(rel))[0] for rel in record['commands']]
if installed_verbs:
    print('verbos instalados: ' + ', '.join(installed_verbs))
else:
    print('nenhum command de verbo instalado')
PY

if [ -n "${FLUX_OPENCODE_DIR:-}" ]; then
  DEST_VAR="FLUX_OPENCODE_DIR"
elif [ -n "${XDG_CONFIG_HOME:-}" ]; then
  DEST_VAR="XDG_CONFIG_HOME"
else
  DEST_VAR=""
fi
if [ -n "$DEST_VAR" ] && [ "$DEST" != "$HOME/.config/opencode" ]; then
  echo "aviso: o destino veio de $DEST_VAR; a sessão do OpenCode precisa ver $DEST_VAR com o mesmo valor, senão a CLI do flux procura o manifesto em outro lugar. Alternativa: exportar FLUX_HOME na sessão." >&2
fi
case "$DEST" in
  /*) ;;
  *) echo "aviso: destino relativo ($DEST); a CLI do flux resolve o mesmo valor contra o diretório da sessão, não contra o desta instalação. Prefira um caminho absoluto." >&2 ;;
esac
if [ -n "${OPENCODE_CONFIG_DIR:-}" ] && [ "$OPENCODE_CONFIG_DIR" != "$DEST" ]; then
  echo "aviso: OPENCODE_CONFIG_DIR está definida e o flux não a consulta; para instalar onde o OpenCode lê, rode de novo com FLUX_OPENCODE_DIR=\"$OPENCODE_CONFIG_DIR\" e exporte a mesma variável na sessão." >&2
fi

cat <<EOF

flux instalado em: $DEST
origem:            $SRC

Fallback de raiz, se a sessão não resolver FLUX_ROOT pelo symlink:
  export FLUX_HOME="$SRC"

Reinicie o OpenCode. Se mover o checkout, rode este script de novo.
EOF
