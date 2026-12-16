import { existsSync, readFileSync, readdirSync, realpathSync, statSync } from "fs";
import { join, dirname, basename, isAbsolute, resolve as resolvePath } from "path";
import { homedir } from "os";
import * as readline from "readline";

export interface FluxManifest {
  name?: string;
  exec_command?: string;
  exec_fallback?: string | Record<string, string>;
  specialists_root?: string;
  workspace_root?: string;
  vault_root?: string;
  vault_context?: string;
  linear_org?: string;
  no_emdash?: boolean;
  repos?: string[];
  alias_prefix?: string;
  alias_cwd?: string;
  preferred_harness?: string;
  terminal_tab?: Record<string, unknown>;
  [key: string]: unknown;
}

export interface Lens {
  l2_paths: string[];
  l3_paths: string[];
}

export interface ResolvedContext {
  profile: string;
  manifest_path: string | null;
  anchor: string;
  flux_root: string;
  flux_root_source: string;
  exec_command: string;
  exec_fallback: string | null;
  preferred_harness: string | null;
  terminal_tab: Record<string, unknown> | null;
  lenses: Lens;
  warnings: string[];
}

export interface ManifestRecord {
  path: string;
  dir: string;
  manifest: FluxManifest;
}

export function expandHome(p: string): string {
  if (p === "~") return homedir();
  if (p.startsWith("~/")) return join(homedir(), p.slice(2));
  return p;
}

function findManifestUpward(anchor: string): { path: string; dir: string } | null {
  let current = anchor;
  const root = "/";
  while (current !== root) {
    const claudePath = join(current, ".claude", "flux-context.json");
    if (existsSync(claudePath)) return { path: claudePath, dir: current };
    const cursorPath = join(current, ".cursor", "flux-context.json");
    if (existsSync(cursorPath)) return { path: cursorPath, dir: current };
    const parent = dirname(current);
    if (parent === current) break;
    current = parent;
  }
  return null;
}

export function resolveFluxRootHeuristic(homeDir?: string): { root: string; source: string } | null {
  const home = homeDir ?? homedir();

  const basePaths: string[] = [];
  try {
    const entries = readdirSync(home);
    for (const entry of entries) {
      if (/^\.claude/.test(entry) || entry === ".cursor") {
        basePaths.push(join(home, entry, "plugins", "cache", "flux", "flux"));
      }
    }
  } catch {}

  let bestParts: number[] | null = null;
  let bestPath: string | null = null;

  for (const base of basePaths) {
    if (!existsSync(base)) continue;
    try {
      const versions = readdirSync(base);
      const valid = versions.filter((v) => /^\d+\.\d+\.\d+$/.test(v));
      for (const v of valid) {
        const parts = v.split(".").map(Number);
        if (
          !bestParts ||
          parts[0] > bestParts[0] ||
          (parts[0] === bestParts[0] && parts[1] > bestParts[1]) ||
          (parts[0] === bestParts[0] && parts[1] === bestParts[1] && parts[2] > bestParts[2])
        ) {
          bestParts = parts;
          bestPath = join(base, v);
        }
      }
    } catch {}
  }

  if (bestPath) return { root: bestPath, source: "heuristica-cli" };
  return null;
}

function isFluxRoot(dir: string): boolean {
  return existsSync(join(dir, "shared"));
}

export function resolveFluxRootOpenCode(
  homeDir?: string,
  warnings?: string[]
): { root: string; source: string } | null {
  if (!process.env["OPENCODE_SESSION_ID"]) return null;
  if (process.env["CODEX_THREAD_ID"]) return null;
  const configDir =
    process.env["FLUX_OPENCODE_DIR"] ||
    join(process.env["XDG_CONFIG_HOME"] || join(homeDir ?? homedir(), ".config"), "opencode");
  const manifestPath = join(configDir, ".flux-install.json");
  let data: unknown;
  try {
    data = JSON.parse(readFileSync(manifestPath, "utf-8"));
  } catch (e) {
    if ((e as NodeJS.ErrnoException).code !== "ENOENT") {
      warnings?.push(
        `manifesto do OpenCode em ${manifestPath} ilegível (${(e as Error).message}); ` +
          "rode scripts/install-opencode.sh de novo a partir do checkout"
      );
    }
    return null;
  }
  const source = data && typeof data === "object" ? (data as Record<string, unknown>)["source"] : undefined;
  if (typeof source === "string" && isAbsolute(source) && isFluxRoot(source)) {
    return { root: source, source: "opencode-install-manifest" };
  }
  warnings?.push(
    `manifesto do OpenCode em ${manifestPath} aponta para ${JSON.stringify(source ?? null)}, que não é raiz do flux; ` +
      "rode scripts/install-opencode.sh de novo a partir do checkout"
  );
  return null;
}

export function resolveFluxRoot(
  opts: { homeDir?: string; warnings?: string[] } = {}
): { root: string; source: string } {
  const candidateEnvs = [
    ["CLAUDE_PLUGIN_ROOT", "env:CLAUDE_PLUGIN_ROOT"],
    ["CURSOR_PLUGIN_ROOT", "env:CURSOR_PLUGIN_ROOT"],
    ["CODEX_PLUGIN_ROOT", "env:CODEX_PLUGIN_ROOT"],
  ] as const;

  for (const [env, source] of candidateEnvs) {
    const val = process.env[env];
    if (val && existsSync(val)) return { root: val, source };
  }

  const pluginMarker = findCodexPluginMarker();
  if (pluginMarker) return { root: pluginMarker, source: "codex-plugin-marker" };

  const selfPath = import.meta.path ?? __filename;
  let selfDir: string;
  try {
    selfDir = dirname(realpathSync(selfPath));
  } catch {
    selfDir = dirname(selfPath);
  }
  const twoUp = resolvePath(selfDir, "..", "..");
  if (isFluxRoot(twoUp)) return { root: twoUp, source: "two-levels-up" };

  const fluxHome = process.env["FLUX_HOME"];
  if (fluxHome) {
    if (isFluxRoot(fluxHome)) return { root: fluxHome, source: "env:FLUX_HOME" };
    opts.warnings?.push(`FLUX_HOME=${fluxHome} ignorado: não é raiz do flux (falta shared/)`);
  }

  const openCode = resolveFluxRootOpenCode(opts.homeDir, opts.warnings);
  if (openCode) return openCode;

  const heuristic = resolveFluxRootHeuristic(opts.homeDir);
  if (heuristic) return heuristic;

  return { root: "UNAVAILABLE", source: "nenhum" };
}

function findCodexPluginMarker(): string | null {
  try {
    const selfDir = dirname(import.meta.path ?? __filename);
    let current = selfDir;
    const root = "/";
    while (current !== root) {
      if (existsSync(join(current, ".codex-plugin", "plugin.json"))) return current;
      const parent = dirname(current);
      if (parent === current) break;
      current = parent;
    }
  } catch {}
  return null;
}

export function scanForManifests(searchRoots: string[]): ManifestRecord[] {
  const results: ManifestRecord[] = [];
  const seen = new Set<string>();
  const SKIP_ANY_DEPTH = new Set([".git", "node_modules", ".cache", ".npm", ".yarn", ".worktrees"]);
  const SKIP_AT_ROOT = new Set([
    "Library", "Applications", "Pictures", "Movies", "Music", ".Trash", "go", ".local",
  ]);

  const visited = new Map<string, number>();

  function scan(dir: string, depth: number): void {
    if (depth > 4) return;
    let realDir = dir;
    try {
      realDir = realpathSync(dir);
    } catch {}
    const previousDepth = visited.get(realDir);
    if (previousDepth !== undefined && previousDepth <= depth) return;
    visited.set(realDir, depth);
    try {
      for (const configDir of [".claude", ".cursor"]) {
        const manifestPath = join(dir, configDir, "flux-context.json");
        if (existsSync(manifestPath)) {
          let dedupeKey = manifestPath;
          try {
            dedupeKey = realpathSync(manifestPath);
          } catch {}
          if (!seen.has(dedupeKey)) {
            seen.add(dedupeKey);
            try {
              const raw = JSON.parse(readFileSync(manifestPath, "utf-8"));
              if (raw && typeof raw === "object") {
                results.push({ path: manifestPath, dir, manifest: raw as FluxManifest });
              }
            } catch {}
          }
        }
      }
      const entries = readdirSync(dir, { withFileTypes: true });
      for (const entry of entries) {
        if (SKIP_ANY_DEPTH.has(entry.name)) continue;
        if (depth === 0 && SKIP_AT_ROOT.has(entry.name)) continue;
        const child = join(dir, entry.name);
        if (entry.isDirectory()) {
          scan(child, depth + 1);
          continue;
        }
        if (!entry.isSymbolicLink()) continue;
        try {
          if (statSync(child).isDirectory()) scan(child, depth + 1);
        } catch {}
      }
    } catch {}
  }

  for (const root of searchRoots) {
    scan(root, 0);
  }
  return results;
}

export function filterManifestsClaimingSlug(slug: string, records: ManifestRecord[]): ManifestRecord[] {
  return records.filter((r) => {
    const m = r.manifest;
    if (Array.isArray(m.repos) && (m.repos as string[]).includes(slug)) return true;
    if (m.workspace_root) {
      const ws = resolvePath(r.dir, expandHome(m.workspace_root));
      if (existsSync(join(ws, slug, ".git"))) return true;
    }
    return false;
  });
}

function anchorFromManifestRecord(record: ManifestRecord, slug: string): string {
  const m = record.manifest;
  if (m.workspace_root) {
    const ws = resolvePath(record.dir, expandHome(m.workspace_root));
    const candidate = join(ws, slug);
    if (existsSync(join(candidate, ".git"))) return candidate;
  }
  return record.dir;
}

function resolveAnchor(targetArg: string | null, cwd: string, repo: string | null): string {
  if (targetArg) {
    const abs = resolvePath(cwd, targetArg);
    if (existsSync(abs)) return abs;
  }
  if (repo) {
    const candidates = [join(cwd, repo), join(cwd, "..", repo)];
    for (const c of candidates) {
      if (existsSync(join(c, ".git"))) return c;
    }
  }
  return cwd;
}

function manifestFromEnv(warnings: string[] | null): { path: string; dir: string } | null {
  const envPath = process.env["FLUX_MANIFEST"];
  if (!envPath) return null;
  const path = resolvePath(expandHome(envPath));
  try {
    const raw = JSON.parse(readFileSync(path, "utf-8"));
    if (raw && typeof raw === "object" && !Array.isArray(raw)) {
      return { path, dir: dirname(dirname(path)) };
    }
    warnings?.push(`FLUX_MANIFEST=${path} não é um objeto JSON: ignorado, procurando a partir do cwd`);
  } catch (e) {
    warnings?.push(`FLUX_MANIFEST=${path} inválido ou inexistente (${(e as Error).message}): ignorado, procurando a partir do cwd`);
  }
  return null;
}

function resolveManifestFromCandidates(
  anchor: string,
  warnings: string[]
): { manifest: FluxManifest | null; path: string | null; dir: string | null } {
  const found = manifestFromEnv(warnings) ?? findManifestUpward(anchor);
  if (!found) return { manifest: null, path: null, dir: null };

  let raw: unknown;
  try {
    raw = JSON.parse(readFileSync(found.path, "utf-8"));
  } catch (e) {
    warnings.push(`manifesto malformado em ${found.path}: ${(e as Error).message} — usando perfil generico`);
    return { manifest: null, path: found.path, dir: found.dir };
  }

  if (!raw || typeof raw !== "object") {
    warnings.push(`manifesto malformado em ${found.path}: não é objeto JSON — usando perfil generico`);
    return { manifest: null, path: found.path, dir: found.dir };
  }

  return { manifest: raw as FluxManifest, path: found.path, dir: found.dir };
}

function resolveExecFallback(
  raw: FluxManifest | null,
  repoSlug: string | null
): string | null {
  if (!raw?.exec_fallback) return null;
  const fb = raw.exec_fallback;
  if (typeof fb === "string") return fb;
  if (typeof fb === "object") {
    if (repoSlug && fb[repoSlug]) return fb[repoSlug];
    if (fb["default"]) return fb["default"];
  }
  return null;
}

function resolveL2Paths(manifest: FluxManifest | null, repoSlug: string | null): string[] {
  if (!manifest?.specialists_root || !repoSlug) return [];
  const template = expandHome(manifest.specialists_root);
  const resolved = template.replace("{repo}", repoSlug);
  const dir = resolved.endsWith(".md") ? dirname(resolved) : resolved;
  if (existsSync(dir)) return [dir];
  return [];
}

function resolveL3Paths(repoCheckout: string | null): string[] {
  if (!repoCheckout) return [];
  const agentsDir = join(repoCheckout, ".claude", "agents");
  if (existsSync(agentsDir)) return [agentsDir];
  return [];
}

async function promptDisambiguation(candidates: string[]): Promise<number> {
  const MAX_ATTEMPTS = 3;
  const rl = readline.createInterface({ input: process.stdin, output: process.stderr });

  return new Promise((resolve) => {
    let attempt = 0;

    const ask = () => {
      attempt++;
      rl.question(
        `Mais de um manifesto reivindica este slug. Qual contexto usar?\n${candidates.map((c, i) => `  ${i + 1}. ${c}`).join("\n")}\n> `,
        (answer) => {
          const idx = parseInt(answer.trim(), 10) - 1;
          if (idx >= 0 && idx < candidates.length) {
            rl.close();
            resolve(idx);
          } else if (attempt >= MAX_ATTEMPTS) {
            rl.close();
            process.stderr.write(`Entrada inválida após ${MAX_ATTEMPTS} tentativas. Abortando.\n`);
            process.exit(1);
          } else {
            process.stderr.write(`Entrada inválida. Digite um número entre 1 e ${candidates.length}.\n`);
            ask();
          }
        }
      );
    };

    ask();
  });
}

export async function resolveContext(opts: {
  repoSlug?: string | null;
  targetPath?: string | null;
  cwd?: string;
  searchRoots?: string[];
  homeDir?: string;
}): Promise<ResolvedContext> {
  const cwd = opts.cwd ?? process.cwd();
  const repoSlug = opts.repoSlug ?? null;
  const targetPath = opts.targetPath ?? null;
  const searchRoots = opts.searchRoots ?? [homedir()];
  const warnings: string[] = [];

  let anchor = resolveAnchor(targetPath, cwd, repoSlug);

  let unresolvedSlug: string | null = null;
  if (repoSlug) {
    const simpleCandidates = [join(cwd, repoSlug), join(cwd, "..", repoSlug)];
    if (!simpleCandidates.some((c) => existsSync(join(c, ".git")))) {
      unresolvedSlug = repoSlug;
    }
  } else if (targetPath) {
    const abs = resolvePath(cwd, targetPath);
    if (!existsSync(abs)) unresolvedSlug = targetPath;
  }

  if (unresolvedSlug) {
    const slug = unresolvedSlug;

    const nearbyManifest = manifestFromEnv(null) ?? findManifestUpward(cwd);
    if (nearbyManifest) {
      try {
        const raw = JSON.parse(readFileSync(nearbyManifest.path, "utf-8")) as FluxManifest;
        if (raw?.workspace_root) {
          const ws = resolvePath(nearbyManifest.dir, expandHome(raw.workspace_root));
          const candidate = join(ws, slug);
          if (existsSync(join(candidate, ".git"))) {
            anchor = candidate;
            unresolvedSlug = null;
          }
        }
      } catch {}
    }

    if (unresolvedSlug) {
      const allManifests = scanForManifests(searchRoots);
      const claiming = filterManifestsClaimingSlug(slug, allManifests);

      if (claiming.length === 1) {
        warnings.push(`slug "${slug}" resolvido via varredura de manifestos (não por manifesto próximo) — verifique se o contexto está correto`);
        anchor = anchorFromManifestRecord(claiming[0], slug);
        unresolvedSlug = null;
      } else if (claiming.length > 1) {
        const labels = claiming.map((r) => r.manifest.name ?? r.dir);
        const chosenIdx = await promptDisambiguation(labels);
        anchor = anchorFromManifestRecord(claiming[chosenIdx], slug);
        unresolvedSlug = null;
      } else {
        warnings.push(`slug "${slug}" não encontrado em nenhum manifesto — ancorando no cwd`);
      }
    }
  }

  const effectiveRepoSlug = repoSlug ?? (existsSync(join(anchor, ".git")) ? basename(anchor) : null);

  const { manifest, path: manifestPath, dir: manifestDir } = resolveManifestFromCandidates(anchor, warnings);

  const { root: fluxRoot, source: fluxRootSource } = resolveFluxRoot({ homeDir: opts.homeDir, warnings });
  if (fluxRootSource === "heuristica-cli") {
    warnings.push("FLUX_ROOT resolvido por heuristica-cli: instalação formal recomendada");
  }

  const profile = manifest?.name ?? "generico";
  const execCommand = manifest?.exec_command ?? "workflow";
  const execFallback = resolveExecFallback(manifest, effectiveRepoSlug);
  const preferredHarness = typeof manifest?.preferred_harness === "string" ? manifest.preferred_harness : null;

  const terminalTab =
    typeof manifest?.terminal_tab === "object" && manifest.terminal_tab !== null && !Array.isArray(manifest.terminal_tab)
      ? manifest.terminal_tab
      : null;

  const repoCheckout = effectiveRepoSlug
    ? (() => {
        if (!repoSlug && existsSync(join(anchor, ".git"))) return anchor;
        const wsRoot = manifest?.workspace_root ? resolvePath(manifestDir ?? cwd, expandHome(manifest.workspace_root)) : dirname(manifestPath ?? cwd);
        const candidates = [join(cwd, effectiveRepoSlug), join(wsRoot, effectiveRepoSlug)];
        return candidates.find((c) => existsSync(join(c, ".git"))) ?? null;
      })()
    : null;

  const l2Paths = resolveL2Paths(manifest, effectiveRepoSlug);
  const l3Paths = resolveL3Paths(repoCheckout);

  return {
    profile,
    manifest_path: manifestPath,
    anchor,
    flux_root: fluxRoot,
    flux_root_source: fluxRootSource,
    exec_command: execCommand,
    exec_fallback: execFallback,
    preferred_harness: preferredHarness,
    terminal_tab: terminalTab,
    lenses: { l2_paths: l2Paths, l3_paths: l3Paths },
    warnings,
  };
}
