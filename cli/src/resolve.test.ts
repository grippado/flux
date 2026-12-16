import { describe, it, expect, beforeEach, afterEach } from "bun:test";
import { mkdirSync, writeFileSync, rmSync, mkdtempSync } from "fs";
import { join } from "path";
import { tmpdir, homedir } from "os";
import { resolveContext, expandHome, scanForManifests, resolveFluxRootOpenCode } from "./resolve.ts";
import { buildPrompt, buildCommand, resolveInvocation } from "./prompt.ts";
import { resolveHarness, UNKNOWN_HARNESS } from "./harness.ts";
import { SUPPORTED_VERBS, TICKET_PATTERN, LINEAR_URL_PATTERN } from "./index.ts";

let tmpDir: string;

beforeEach(() => {
  tmpDir = mkdtempSync(join(tmpdir(), "flux-cli-test-"));
});

afterEach(() => {
  rmSync(tmpDir, { recursive: true, force: true });
});

function makeGitRepo(base: string, name: string): string {
  const repoDir = join(base, name);
  mkdirSync(join(repoDir, ".git"), { recursive: true });
  return repoDir;
}

function makeManifest(dir: string, configDir: ".claude" | ".cursor", content: object): void {
  const d = join(dir, configDir);
  mkdirSync(d, { recursive: true });
  writeFileSync(join(d, "flux-context.json"), JSON.stringify(content));
}

describe("resolve: ancora por path", () => {
  it("usa path existente como ancora", async () => {
    const repoDir = makeGitRepo(tmpDir, "meu-repo");
    makeManifest(tmpDir, ".claude", { name: "workspace-ctx", workspace_root: tmpDir });

    const ctx = await resolveContext({
      targetPath: repoDir,
      cwd: tmpDir,
    });

    expect(ctx.anchor).toBe(repoDir);
  });

  it("expoe terminal_tab do manifesto e null quando ausente ou malformado", async () => {
    makeManifest(tmpDir, ".claude", { name: "ctx", terminal_tab: { iterm2: "6fa1f1" } });
    const withTab = await resolveContext({ targetPath: null, cwd: tmpDir });
    expect(withTab.terminal_tab).toEqual({ iterm2: "6fa1f1" });

    makeManifest(tmpDir, ".claude", { name: "ctx" });
    const without = await resolveContext({ targetPath: null, cwd: tmpDir });
    expect(without.terminal_tab).toBeNull();

    makeManifest(tmpDir, ".claude", { name: "ctx", terminal_tab: "6fa1f1" });
    const malformed = await resolveContext({ targetPath: null, cwd: tmpDir });
    expect(malformed.terminal_tab).toBeNull();
  });

  it("usa cwd como ancora quando path nao existe", async () => {
    makeManifest(tmpDir, ".claude", { name: "ctx" });

    const ctx = await resolveContext({
      targetPath: null,
      cwd: tmpDir,
    });

    expect(ctx.anchor).toBe(tmpDir);
  });

  it("deriva o slug do basename da ancora quando --repo esta ausente", async () => {
    const repoDir = makeGitRepo(tmpDir, "meu-repo");
    const specialistsBase = join(tmpDir, "agents");
    const specialistsDir = join(specialistsBase, "meu-repo");
    mkdirSync(specialistsDir, { recursive: true });
    writeFileSync(join(specialistsDir, "repo-owner.md"), "persona");
    makeManifest(tmpDir, ".claude", {
      name: "workspace-ctx",
      workspace_root: tmpDir,
      specialists_root: join(specialistsBase, "{repo}", "repo-owner.md"),
    });

    const ctx = await resolveContext({
      targetPath: repoDir,
      cwd: tmpDir,
    });

    expect(ctx.lenses.l2_paths.length).toBeGreaterThan(0);
    expect(ctx.lenses.l2_paths[0]).toContain("meu-repo");
  });

  it("nao deriva slug quando a ancora nao e repo git", async () => {
    makeManifest(tmpDir, ".claude", {
      name: "ctx",
      specialists_root: join(tmpDir, "agents", "{repo}", "repo-owner.md"),
    });

    const ctx = await resolveContext({ targetPath: null, cwd: tmpDir });

    expect(ctx.lenses.l2_paths).toEqual([]);
  });
});

describe("resolve: .claude vence .cursor no mesmo nivel", () => {
  it("prefere .claude sobre .cursor", async () => {
    makeManifest(tmpDir, ".claude", { name: "claude-ctx" });
    makeManifest(tmpDir, ".cursor", { name: "cursor-ctx" });

    const ctx = await resolveContext({ cwd: tmpDir });

    expect(ctx.profile).toBe("claude-ctx");
    expect(ctx.manifest_path).toContain(".claude");
  });
});

describe("resolve: nivel mais fundo vence o diretorio", () => {
  it(".cursor mais fundo vence .claude mais raso", async () => {
    makeManifest(tmpDir, ".claude", { name: "claude-raso" });
    const deep = join(tmpDir, "repo");
    mkdirSync(deep, { recursive: true });
    makeManifest(deep, ".cursor", { name: "cursor-fundo" });

    const ctx = await resolveContext({ cwd: deep });

    expect(ctx.profile).toBe("cursor-fundo");
    expect(ctx.manifest_path).toBe(join(deep, ".cursor", "flux-context.json"));
  });
});

describe("resolve: perfil generico sem manifesto", () => {
  it("retorna perfil generico quando nao ha manifesto", async () => {
    const isolatedDir = mkdtempSync(join(tmpdir(), "flux-isolated-"));
    try {
      const ctx = await resolveContext({ cwd: isolatedDir });
      expect(ctx.profile).toBe("generico");
      expect(ctx.manifest_path).toBeNull();
      expect(ctx.exec_command).toBe("workflow");
      expect(ctx.exec_fallback).toBeNull();
    } finally {
      rmSync(isolatedDir, { recursive: true, force: true });
    }
  });
});

describe("resolve: FLUX_MANIFEST", () => {
  let saved: string | undefined;

  beforeEach(() => {
    saved = process.env["FLUX_MANIFEST"];
  });

  afterEach(() => {
    if (saved === undefined) delete process.env["FLUX_MANIFEST"];
    else process.env["FLUX_MANIFEST"] = saved;
  });

  it("usa o manifesto fixado mesmo com o cwd fora da arvore dele", async () => {
    const ws = join(tmpDir, "ws");
    makeManifest(ws, ".claude", { name: "pessoal" });
    const outside = mkdtempSync(join(tmpdir(), "flux-outside-"));
    try {
      process.env["FLUX_MANIFEST"] = join(ws, ".claude", "flux-context.json");
      const ctx = await resolveContext({ cwd: outside });
      expect(ctx.profile).toBe("pessoal");
      expect(ctx.manifest_path).toBe(join(ws, ".claude", "flux-context.json"));
      expect(ctx.warnings.some((w) => w.includes("FLUX_MANIFEST"))).toBe(false);
    } finally {
      rmSync(outside, { recursive: true, force: true });
    }
  });

  it("resolve o slug pelo workspace_root do manifesto fixado, sem varredura", async () => {
    const ws = join(tmpDir, "ws");
    makeManifest(ws, ".claude", { name: "pessoal", workspace_root: "checkouts", repos: ["api"] });
    const repo = makeGitRepo(join(ws, "checkouts"), "api");
    const outside = mkdtempSync(join(tmpdir(), "flux-outside-"));
    const emptyRoot = mkdtempSync(join(tmpdir(), "flux-empty-"));
    try {
      process.env["FLUX_MANIFEST"] = join(ws, ".claude", "flux-context.json");
      const ctx = await resolveContext({ cwd: outside, repoSlug: "api", searchRoots: [emptyRoot] });
      expect(ctx.anchor).toBe(repo);
      expect(ctx.profile).toBe("pessoal");
      expect(ctx.warnings.some((w) => w.includes("varredura"))).toBe(false);
    } finally {
      rmSync(outside, { recursive: true, force: true });
      rmSync(emptyRoot, { recursive: true, force: true });
    }
  });

  it("valor invalido avisa e cai na busca a partir do cwd", async () => {
    const ws = join(tmpDir, "ws");
    makeManifest(ws, ".claude", { name: "local" });
    process.env["FLUX_MANIFEST"] = join(tmpDir, "nao-existe.json");
    const ctx = await resolveContext({ cwd: ws });
    expect(ctx.profile).toBe("local");
    expect(ctx.warnings.some((w) => w.includes("FLUX_MANIFEST"))).toBe(true);
  });

  it("JSON malformado no valor avisa e cai no comportamento atual", async () => {
    const outside = mkdtempSync(join(tmpdir(), "flux-outside-"));
    try {
      const bad = join(tmpDir, "bad.json");
      writeFileSync(bad, "{nope");
      process.env["FLUX_MANIFEST"] = bad;
      const ctx = await resolveContext({ cwd: outside });
      expect(ctx.profile).toBe("generico");
      expect(ctx.warnings.some((w) => w.includes("FLUX_MANIFEST"))).toBe(true);
    } finally {
      rmSync(outside, { recursive: true, force: true });
    }
  });
});

describe("expandHome", () => {
  it("expande ~ sozinho e ~/", () => {
    expect(expandHome("~")).toBe(homedir());
    expect(expandHome("~/x")).toBe(join(homedir(), "x"));
    expect(expandHome("~x")).toBe("~x");
  });
});

describe("scanForManifests: .worktrees", () => {
  it("ignora manifestos dentro de .worktrees", () => {
    const ws = join(tmpDir, "ws");
    makeManifest(ws, ".claude", { name: "main" });
    makeManifest(join(ws, ".worktrees", "branch"), ".claude", { name: "main" });
    const found = scanForManifests([tmpDir]);
    expect(found).toHaveLength(1);
    expect(found[0].dir).toBe(ws);
  });
});

describe("resolve: manifesto malformado nao aborta", () => {
  it("declara warning e usa generico quando manifesto e invalido", async () => {
    const d = join(tmpDir, ".claude");
    mkdirSync(d, { recursive: true });
    writeFileSync(join(d, "flux-context.json"), "{ invalid json !!!!");

    const ctx = await resolveContext({ cwd: tmpDir });

    expect(ctx.profile).toBe("generico");
    expect(ctx.warnings.length).toBeGreaterThan(0);
    expect(ctx.warnings[0]).toMatch(/malformado/);
    expect(ctx.warnings[0]).toContain("flux-context.json");
  });

  it("declara warning e usa generico quando manifesto nao e objeto", async () => {
    const d = join(tmpDir, ".claude");
    mkdirSync(d, { recursive: true });
    writeFileSync(join(d, "flux-context.json"), '"apenas uma string"');

    const ctx = await resolveContext({ cwd: tmpDir });

    expect(ctx.profile).toBe("generico");
    expect(ctx.warnings.some((w) => w.includes("malformado"))).toBe(true);
  });
});

describe("resolve: shape do JSON --json", () => {
  it("retorna todas as chaves exigidas", async () => {
    makeManifest(tmpDir, ".claude", {
      name: "test-ctx",
      exec_command: "workflow",
      exec_fallback: "core:implement-task",
    });

    const ctx = await resolveContext({ cwd: tmpDir });

    const keys: (keyof typeof ctx)[] = [
      "profile",
      "manifest_path",
      "anchor",
      "flux_root",
      "flux_root_source",
      "exec_command",
      "exec_fallback",
      "lenses",
      "warnings",
    ];

    for (const key of keys) {
      expect(ctx).toHaveProperty(key);
    }
    expect(ctx.lenses).toHaveProperty("l2_paths");
    expect(ctx.lenses).toHaveProperty("l3_paths");
    expect(Array.isArray(ctx.lenses.l2_paths)).toBe(true);
    expect(Array.isArray(ctx.lenses.l3_paths)).toBe(true);
    expect(Array.isArray(ctx.warnings)).toBe(true);
  });
});

describe("prompt: contem frase advisory e escape de aspas", () => {
  it("contem a frase advisory obrigatoria", async () => {
    const ctx = await resolveContext({ cwd: tmpDir });
    const cmd = buildPrompt(ctx, "review", "meu-repo", { harness: "claude", harnessSource: "flag", harnessSource: "flag"  });

    expect(cmd).toContain("ADVISORY");
    expect(cmd).toContain("revalida barato");
  });

  it("escapa aspas duplas no argv (harness claude)", async () => {
    const savedCmd = process.env["FLUX_CLAUDE_CMD"];
    delete process.env["FLUX_CLAUDE_CMD"];
    try {
      const ctx = await resolveContext({ cwd: tmpDir });
      const cmd = buildPrompt(ctx, "review", 'arg "com aspas"', { harness: "claude" });

      expect(cmd).toContain('\\"com aspas\\"');
      expect(cmd.startsWith('claude --dangerously-skip-permissions -- "')).toBe(true);
    } finally {
      if (savedCmd !== undefined) process.env["FLUX_CLAUDE_CMD"] = savedCmd;
    }
  });

  it("bypass e o default para harness claude; --safe remove; FLUX_CLAUDE_CMD sobrepoe", async () => {
    const savedCmd = process.env["FLUX_CLAUDE_CMD"];
    delete process.env["FLUX_CLAUDE_CMD"];
    try {
      const ctx = await resolveContext({ cwd: tmpDir });
      const body = "corpo";
      expect(buildCommand(body, { harness: "claude" })).toStartWith('claude --dangerously-skip-permissions -- "');
      expect(buildCommand(body, { harness: "claude", safe: true })).toStartWith('claude -- "');
      expect(buildCommand(body, { harness: "claude", claudeCmd: "scc" })).toStartWith('scc -- "');
      expect(buildPrompt(ctx, "review", "x", { harness: "claude", harnessSource: "flag", safe: true  }).startsWith('claude -- "')).toBe(true);
    } finally {
      if (savedCmd !== undefined) process.env["FLUX_CLAUDE_CMD"] = savedCmd;
    }
  });

  it("harness cursor monta invocacao com o prompt no fim", () => {
    const savedCmd = process.env["FLUX_CLAUDE_CMD"];
    delete process.env["FLUX_CLAUDE_CMD"];
    try {
      const body = "corpo";
      expect(buildCommand(body, { harness: "cursor" })).toStartWith("cursor agent --print");
      expect(buildCommand(body, { harness: "cursor" })).toEndWith('-- "corpo"');
      expect(buildCommand(body, { harness: "cursor" })).toContain("--force");
      expect(buildCommand(body, { harness: "cursor", safe: true })).not.toContain("--force");
    } finally {
      if (savedCmd !== undefined) process.env["FLUX_CLAUDE_CMD"] = savedCmd;
    }
  });

  it("buildCommand deriva de resolveInvocation em todo harness", () => {
    const savedCmd = process.env["FLUX_CLAUDE_CMD"];
    delete process.env["FLUX_CLAUDE_CMD"];
    try {
      for (const harness of ["claude", "cursor", "codex"] as const) {
        for (const safe of [true, false]) {
          const opts = { harness, safe };
          expect(buildCommand("corpo", opts)).toBe(`${resolveInvocation(opts)} -- "corpo"`);
        }
      }
    } finally {
      if (savedCmd !== undefined) process.env["FLUX_CLAUDE_CMD"] = savedCmd;
    }
  });

  it("harness codex monta invocacao com codex exec", () => {
    const savedCmd = process.env["FLUX_CLAUDE_CMD"];
    delete process.env["FLUX_CLAUDE_CMD"];
    try {
      const body = "corpo";
      expect(buildCommand(body, { harness: "codex" })).toStartWith("codex exec");
      expect(buildCommand(body, { harness: "codex" })).toEndWith('-- "corpo"');
      expect(buildCommand(body, { harness: "codex" })).toContain("--dangerously-bypass-approvals-and-sandbox");
      expect(buildCommand(body, { harness: "codex", safe: true })).not.toContain("--dangerously-bypass-approvals-and-sandbox");
    } finally {
      if (savedCmd !== undefined) process.env["FLUX_CLAUDE_CMD"] = savedCmd;
    }
  });

  it("escapa subshell $(...) no argv", async () => {
    const ctx = await resolveContext({ cwd: tmpDir });
    const cmd = buildPrompt(ctx, "review", "$(rm -rf /)", { harness: "claude", harnessSource: "flag", harnessSource: "flag"  });

    expect(cmd).toContain("\\$(");
  });

  it("escapa backtick no argv", async () => {
    const ctx = await resolveContext({ cwd: tmpDir });
    const cmd = buildPrompt(ctx, "review", "`id`", { harness: "claude", harnessSource: "flag", harnessSource: "flag"  });

    expect(cmd).toContain("\\`");
  });

  it("escapa backslash no argv", async () => {
    const ctx = await resolveContext({ cwd: tmpDir });
    const cmd = buildPrompt(ctx, "review", "path\\to\\file", { harness: "claude", harnessSource: "flag", harnessSource: "flag"  });

    expect(cmd).toContain("\\\\");
  });

  it("contem linha flux_cmd no bloco preflight", async () => {
    const ctx = await resolveContext({ cwd: tmpDir });
    const cmd = buildPrompt(ctx, "review", "meu-repo", { harness: "claude", harnessSource: "flag", harnessSource: "flag"  });

    expect(cmd).toContain("flux_cmd:");
  });

  it("contem delimitadores de bloco preflight", async () => {
    const ctx = await resolveContext({ cwd: tmpDir });
    const cmd = buildPrompt(ctx, "build", "meu-repo", { harness: "claude", harnessSource: "flag", harnessSource: "flag"  });

    expect(cmd).toContain("PREFLIGHT RESOLVIDO");
    expect(cmd).toContain("FIM PREFLIGHT RESOLVIDO");
  });

  it("termina com o slash-command do verbo", async () => {
    const ctx = await resolveContext({ cwd: tmpDir });
    const cmd = buildPrompt(ctx, "refine", "meu-repo", { harness: "claude", harnessSource: "flag", harnessSource: "flag"  });

    expect(cmd).toContain("/flux:refine meu-repo");
  });
});

describe("resolveHarness: cascata flag -> env -> manifesto -> erro", () => {
  it("flag vence env quando ambos presentes", () => {
    const savedCmd = process.env["FLUX_CLAUDE_CMD"];
    delete process.env["FLUX_CLAUDE_CMD"];
    process.env["FLUX_HARNESS"] = "codex";
    try {
      const result = resolveHarness({ harness: "cursor", preferredHarness: null });
      expect(result.harness).toBe("cursor");
      expect(result.source).toBe("flag");
    } finally {
      delete process.env["FLUX_HARNESS"];
      if (savedCmd !== undefined) process.env["FLUX_CLAUDE_CMD"] = savedCmd;
    }
  });

  it("env resolve quando flag ausente", () => {
    const savedCmd = process.env["FLUX_CLAUDE_CMD"];
    delete process.env["FLUX_CLAUDE_CMD"];
    process.env["FLUX_HARNESS"] = "codex";
    try {
      const result = resolveHarness({ harness: null, preferredHarness: null });
      expect(result.harness).toBe("codex");
      expect(result.source).toBe("env");
    } finally {
      delete process.env["FLUX_HARNESS"];
      if (savedCmd !== undefined) process.env["FLUX_CLAUDE_CMD"] = savedCmd;
    }
  });

  it("preferred_harness resolve quando flag e env ausentes", () => {
    const savedCmd = process.env["FLUX_CLAUDE_CMD"];
    delete process.env["FLUX_CLAUDE_CMD"];
    try {
      const result = resolveHarness({ harness: null, preferredHarness: "cursor" });
      expect(result.harness).toBe("cursor");
      expect(result.source).toBe("manifesto");
    } finally {
      if (savedCmd !== undefined) process.env["FLUX_CLAUDE_CMD"] = savedCmd;
    }
  });

  it("cai em claude com source default quando nenhum degrau resolve", () => {
    const savedCmd = process.env["FLUX_CLAUDE_CMD"];
    const savedHarness = process.env["FLUX_HARNESS"];
    delete process.env["FLUX_CLAUDE_CMD"];
    delete process.env["FLUX_HARNESS"];
    try {
      const result = resolveHarness({ harness: null, preferredHarness: null });
      expect(result.harness).toBe("claude");
      expect(result.source).toBe("default");
    } finally {
      if (savedCmd !== undefined) process.env["FLUX_CLAUDE_CMD"] = savedCmd;
      if (savedHarness !== undefined) process.env["FLUX_HARNESS"] = savedHarness;
    }
  });

  it("degrau default perde para todos os outros", () => {
    const savedCmd = process.env["FLUX_CLAUDE_CMD"];
    const savedHarness = process.env["FLUX_HARNESS"];
    delete process.env["FLUX_CLAUDE_CMD"];
    delete process.env["FLUX_HARNESS"];
    try {
      expect(resolveHarness({ harness: "codex", preferredHarness: null }).source).toBe("flag");
      expect(resolveHarness({ harness: null, preferredHarness: "cursor" }).source).toBe("manifesto");
      expect(
        resolveHarness({ harness: null, preferredHarness: null, override: "scc" }).source
      ).toBe("override");
    } finally {
      if (savedCmd !== undefined) process.env["FLUX_CLAUDE_CMD"] = savedCmd;
      if (savedHarness !== undefined) process.env["FLUX_HARNESS"] = savedHarness;
    }
  });

  it("lanca erro com FLUX_CLAUDE_CMD e --harness simultaneos", () => {
    const savedCmd = process.env["FLUX_CLAUDE_CMD"];
    process.env["FLUX_CLAUDE_CMD"] = "my-cmd";
    try {
      expect(() => resolveHarness({ harness: "claude", preferredHarness: null })).toThrow();
    } finally {
      if (savedCmd !== undefined) process.env["FLUX_CLAUDE_CMD"] = savedCmd;
      else delete process.env["FLUX_CLAUDE_CMD"];
    }
  });

  it("rejeita valor canonico invalido no env", () => {
    const savedCmd = process.env["FLUX_CLAUDE_CMD"];
    const savedHarness = process.env["FLUX_HARNESS"];
    delete process.env["FLUX_CLAUDE_CMD"];
    process.env["FLUX_HARNESS"] = "invalid-harness";
    try {
      expect(() => resolveHarness({ harness: null, preferredHarness: null })).toThrow();
    } finally {
      delete process.env["FLUX_HARNESS"];
      if (savedCmd !== undefined) process.env["FLUX_CLAUDE_CMD"] = savedCmd;
      if (savedHarness !== undefined) process.env["FLUX_HARNESS"] = savedHarness;
    }
  });

  it("override resolve sozinho, sem flag nem env nem manifesto", () => {
    const result = resolveHarness({ harness: null, preferredHarness: null, override: "scc arco" });
    expect(result.source).toBe("override");
    expect(result.override).toBe("scc arco");
    expect(result.harness).toBe(UNKNOWN_HARNESS);
  });

  it("override vence env e manifesto sem declarar o harness deles", () => {
    const result = resolveHarness({ harness: null, preferredHarness: "cursor", override: "scc" });
    expect(result.source).toBe("override");
    expect(result.harness).toBe(UNKNOWN_HARNESS);
    expect(result.harness).not.toBe("cursor");
  });

  it("override lido do FLUX_CLAUDE_CMD quando nao vem por parametro", () => {
    const savedCmd = process.env["FLUX_CLAUDE_CMD"];
    process.env["FLUX_CLAUDE_CMD"] = "scc";
    try {
      const result = resolveHarness({ harness: null, preferredHarness: null });
      expect(result.source).toBe("override");
      expect(result.override).toBe("scc");
    } finally {
      if (savedCmd !== undefined) process.env["FLUX_CLAUDE_CMD"] = savedCmd;
      else delete process.env["FLUX_CLAUDE_CMD"];
    }
  });

  it("override com flag explicita continua sendo conflito", () => {
    expect(() =>
      resolveHarness({ harness: "claude", preferredHarness: null, override: "scc" })
    ).toThrow();
  });

  it("override nao passa por validacao de harness canonico", () => {
    const result = resolveHarness({ harness: null, preferredHarness: null, override: "qualquer-wrapper" });
    expect(result.source).toBe("override");
    expect(result.override).toBe("qualquer-wrapper");
  });
});

describe("verbo desconhecido: exit 1", () => {
  it("lista dos verbos suportados inclui todos os 10", () => {
    expect(SUPPORTED_VERBS).toHaveLength(10);
    for (const v of SUPPORTED_VERBS) {
      expect(typeof v).toBe("string");
    }
  });
});

describe("ticket como alvo: fora da v0", () => {
  it("detecta padrao XXYY-123", () => {
    expect(TICKET_PATTERN.test("LAB-126")).toBe(true);
    expect(TICKET_PATTERN.test("ENG-1234")).toBe(true);
    expect(TICKET_PATTERN.test("AB-1")).toBe(true);
    expect(TICKET_PATTERN.test("meu-repo")).toBe(false);
    expect(TICKET_PATTERN.test("AIPROD-123")).toBe(true);
    expect(TICKET_PATTERN.test("ABCDEFGHIJK-1")).toBe(false);
    expect(TICKET_PATTERN.test("abc-1")).toBe(false);
  });

  it("detecta URL do Linear", () => {
    expect(LINEAR_URL_PATTERN.test("https://linear.app/g-lab-s/issue/LAB-126/foo")).toBe(true);
    expect(LINEAR_URL_PATTERN.test("https://github.com/foo")).toBe(false);
  });
});

describe("FLUX_ROOT: manifesto do instalador do OpenCode e precedência", () => {
  const ENV_KEYS = [
    "CLAUDE_PLUGIN_ROOT",
    "CURSOR_PLUGIN_ROOT",
    "CODEX_PLUGIN_ROOT",
    "FLUX_HOME",
    "CLAUDECODE",
    "CLAUDE_CODE_ENTRYPOINT",
    "CODEX_THREAD_ID",
    "OPENCODE_SESSION_ID",
    "FLUX_OPENCODE_DIR",
    "XDG_CONFIG_HOME",
  ];
  const saved: Record<string, string | undefined> = {};

  beforeEach(() => {
    for (const key of ENV_KEYS) {
      saved[key] = process.env[key];
      delete process.env[key];
    }
  });

  afterEach(() => {
    for (const key of ENV_KEYS) {
      if (saved[key] === undefined) delete process.env[key];
      else process.env[key] = saved[key];
    }
  });

  function fakeHome(): { home: string; cache: string; checkout: string } {
    const home = join(tmpDir, "home");
    const cache = join(home, ".claude", "plugins", "cache", "flux", "flux", "1.54.0");
    mkdirSync(join(cache, "shared"), { recursive: true });
    const checkout = join(tmpDir, "checkout", "plugins", "flux");
    mkdirSync(join(checkout, "shared"), { recursive: true });
    return { home, cache, checkout };
  }

  function install(configDir: string, content: unknown): void {
    mkdirSync(configDir, { recursive: true });
    const raw = typeof content === "string" ? content : JSON.stringify(content);
    writeFileSync(join(configDir, ".flux-install.json"), raw);
  }

  function defaultConfigDir(home: string): string {
    return join(home, ".config", "opencode");
  }

  async function resolveIn(home: string) {
    const cwd = join(tmpDir, "cwd");
    mkdirSync(cwd, { recursive: true });
    return resolveContext({ cwd, homeDir: home, searchRoots: [cwd] });
  }

  it("sem sessão OpenCode, a heurística acha o cache do Claude Code", async () => {
    const { home, cache, checkout } = fakeHome();
    install(defaultConfigDir(home), { source: checkout });
    const ctx = await resolveIn(home);
    expect(ctx.flux_root_source).toBe("heuristica-cli");
    expect(ctx.flux_root).toBe(cache);
  });

  it("numa sessão OpenCode, o manifesto no default ~/.config/opencode vence o cache do Claude Code", async () => {
    const { home, checkout } = fakeHome();
    install(defaultConfigDir(home), { source: checkout });
    process.env["OPENCODE_SESSION_ID"] = "ses_test";
    const ctx = await resolveIn(home);
    expect(ctx.flux_root_source).toBe("opencode-install-manifest");
    expect(ctx.flux_root).toBe(checkout);
    expect(ctx.warnings).toEqual([]);
  });

  it("FLUX_HOME válido vence o manifesto do OpenCode", async () => {
    const { home, checkout } = fakeHome();
    install(defaultConfigDir(home), { source: checkout });
    const other = join(tmpDir, "outra-raiz");
    mkdirSync(join(other, "shared"), { recursive: true });
    process.env["OPENCODE_SESSION_ID"] = "ses_test";
    process.env["FLUX_HOME"] = other;
    const ctx = await resolveIn(home);
    expect(ctx.flux_root_source).toBe("env:FLUX_HOME");
    expect(ctx.flux_root).toBe(other);
  });

  it("FLUX_HOME sem shared/ é ignorado com aviso, e o manifesto resolve", async () => {
    const { home, checkout } = fakeHome();
    install(defaultConfigDir(home), { source: checkout });
    process.env["OPENCODE_SESSION_ID"] = "ses_test";
    process.env["FLUX_HOME"] = defaultConfigDir(home);
    const ctx = await resolveIn(home);
    expect(ctx.flux_root_source).toBe("opencode-install-manifest");
    expect(ctx.flux_root).toBe(checkout);
    expect(ctx.warnings.some((w) => w.includes("FLUX_HOME") && w.includes("shared/"))).toBe(true);
  });

  it("source que é diretório real sem shared/ é ignorado com aviso e remédio", async () => {
    const { home, cache } = fakeHome();
    const moved = join(tmpDir, "checkout-velho");
    mkdirSync(moved, { recursive: true });
    install(defaultConfigDir(home), { source: moved });
    process.env["OPENCODE_SESSION_ID"] = "ses_test";
    const ctx = await resolveIn(home);
    expect(ctx.flux_root_source).toBe("heuristica-cli");
    expect(ctx.flux_root).toBe(cache);
    const warning = ctx.warnings.find((w) => w.includes("manifesto do OpenCode"));
    expect(warning).toBeDefined();
    expect(warning).toContain(moved);
    expect(warning).toContain("scripts/install-opencode.sh");
  });

  it("source relativo é ignorado com aviso, mesmo que exista a partir do cwd", () => {
    const { home } = fakeHome();
    install(defaultConfigDir(home), { source: "relativo" });
    const base = join(tmpDir, "base");
    mkdirSync(join(base, "relativo", "shared"), { recursive: true });
    const previous = process.cwd();
    process.chdir(base);
    try {
      process.env["OPENCODE_SESSION_ID"] = "ses_test";
      const warnings: string[] = [];
      expect(resolveFluxRootOpenCode(home, warnings)).toBeNull();
      expect(warnings).toHaveLength(1);
      expect(warnings[0]).toContain("scripts/install-opencode.sh");
    } finally {
      process.chdir(previous);
    }
  });

  it("manifesto sem source avisa", () => {
    const { home } = fakeHome();
    install(defaultConfigDir(home), { skills: [] });
    process.env["OPENCODE_SESSION_ID"] = "ses_test";
    const warnings: string[] = [];
    expect(resolveFluxRootOpenCode(home, warnings)).toBeNull();
    expect(warnings).toHaveLength(1);
  });

  it("FLUX_OPENCODE_DIR troca o diretório do manifesto", () => {
    const { home, checkout } = fakeHome();
    const custom = join(tmpDir, "opencode-custom");
    install(custom, { source: checkout });
    process.env["FLUX_OPENCODE_DIR"] = custom;
    process.env["OPENCODE_SESSION_ID"] = "ses_test";
    expect(resolveFluxRootOpenCode(home)).toEqual({ root: checkout, source: "opencode-install-manifest" });
  });

  it("XDG_CONFIG_HOME troca o default do diretório do manifesto", () => {
    const { home, checkout } = fakeHome();
    const xdg = join(tmpDir, "xdg-config");
    install(join(xdg, "opencode"), { source: checkout });
    process.env["XDG_CONFIG_HOME"] = xdg;
    process.env["OPENCODE_SESSION_ID"] = "ses_test";
    expect(resolveFluxRootOpenCode(home)).toEqual({ root: checkout, source: "opencode-install-manifest" });
  });

  it("XDG_CONFIG_HOME vazio cai no default ~/.config/opencode", () => {
    const { home, checkout } = fakeHome();
    install(defaultConfigDir(home), { source: checkout });
    process.env["XDG_CONFIG_HOME"] = "";
    process.env["OPENCODE_SESSION_ID"] = "ses_test";
    expect(resolveFluxRootOpenCode(home)).toEqual({ root: checkout, source: "opencode-install-manifest" });
  });

  it("FLUX_OPENCODE_DIR vence XDG_CONFIG_HOME", () => {
    const { home, checkout } = fakeHome();
    const xdg = join(tmpDir, "xdg-config");
    install(join(xdg, "opencode"), { source: join(tmpDir, "nao-existe") });
    const custom = join(tmpDir, "opencode-custom");
    install(custom, { source: checkout });
    process.env["XDG_CONFIG_HOME"] = xdg;
    process.env["FLUX_OPENCODE_DIR"] = custom;
    process.env["OPENCODE_SESSION_ID"] = "ses_test";
    expect(resolveFluxRootOpenCode(home)).toEqual({ root: checkout, source: "opencode-install-manifest" });
  });

  it("ignora o manifesto com CODEX_THREAD_ID na mesma sessão, sem aviso", async () => {
    const { home, cache, checkout } = fakeHome();
    install(defaultConfigDir(home), { source: checkout });
    process.env["OPENCODE_SESSION_ID"] = "ses_test";
    process.env["CODEX_THREAD_ID"] = "thr_test";
    const ctx = await resolveIn(home);
    expect(ctx.flux_root_source).toBe("heuristica-cli");
    expect(ctx.flux_root).toBe(cache);
    expect(ctx.warnings.some((w) => w.includes("manifesto do OpenCode"))).toBe(false);
  });

  it("manifesto ilegível é ignorado com aviso e remédio", () => {
    const { home } = fakeHome();
    install(defaultConfigDir(home), "{");
    process.env["OPENCODE_SESSION_ID"] = "ses_test";
    const warnings: string[] = [];
    expect(resolveFluxRootOpenCode(home, warnings)).toBeNull();
    expect(warnings).toHaveLength(1);
    expect(warnings[0]).toContain(".flux-install.json");
    expect(warnings[0]).toContain("scripts/install-opencode.sh");
  });

  it("manifesto ausente não avisa", () => {
    const { home } = fakeHome();
    process.env["OPENCODE_SESSION_ID"] = "ses_test";
    const warnings: string[] = [];
    expect(resolveFluxRootOpenCode(home, warnings)).toBeNull();
    expect(warnings).toEqual([]);
  });

  it("CLAUDECODE na mesma sessão OpenCode não bloqueia o manifesto", async () => {
    const { home, checkout } = fakeHome();
    install(defaultConfigDir(home), { source: checkout });
    process.env["OPENCODE_SESSION_ID"] = "ses_test";
    process.env["CLAUDECODE"] = "1";
    const ctx = await resolveIn(home);
    expect(ctx.flux_root_source).toBe("opencode-install-manifest");
    expect(ctx.flux_root).toBe(checkout);
  });
});
