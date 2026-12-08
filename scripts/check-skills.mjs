// Zero-dependency repository validator for skills, plugin manifests, links, and portability.
import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import { dirname, join, relative, resolve } from "node:path";

const repoRoot = resolve(dirname(new URL(import.meta.url).pathname), "..");
const failures = [];

function walk(dir, filterFn) {
  const results = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.name === ".git" || entry.name === "node_modules" || entry.name === ".pipeline" || entry.name === ".worktrees") continue;
    const full = join(dir, entry.name);
    if (entry.isDirectory()) {
      results.push(...walk(full, filterFn));
    } else if (filterFn(full, entry.name)) {
      results.push(full);
    }
  }
  return results.sort();
}

function validateFrontmatter(skillFile) {
  const rel = relative(repoRoot, skillFile);
  const text = readFileSync(skillFile, "utf8");
  const match = text.match(/^---\r?\n([\s\S]*?)\r?\n---/);
  if (!match) {
    failures.push(`${rel}: missing YAML frontmatter block`);
    return;
  }
  const block = match[1];
  const nameMatch = block.match(/^name:\s*(.+)$/m);
  const descMatch = block.match(/^description:\s*(.+)$/m);
  if (!nameMatch || !nameMatch[1].trim()) {
    failures.push(`${rel}: frontmatter missing 'name'`);
  }
  if (!descMatch || !descMatch[1].trim()) {
    failures.push(`${rel}: frontmatter missing 'description'`);
  }
  // Catch common YAML hazard: unquoted single-line scalar containing ': '
  for (const line of block.split(/\r?\n/)) {
    const kv = line.match(/^([a-zA-Z0-9_-]+):\s+(.+)$/);
    if (!kv) continue;
    const val = kv[2].trim();
    if (!val.startsWith(">") && !val.startsWith("|") && !val.startsWith('"') && !val.startsWith("'")) {
      if (val.includes(": ")) {
        failures.push(`${rel}: unquoted value containing ': ' in frontmatter key '${kv[1]}'`);
      }
    }
  }
}

function validateMarkdownLinksAndRules(mdFile) {
  const rel = relative(repoRoot, mdFile);
  const raw = readFileSync(mdFile, "utf8");

  if (raw.includes("\u2014")) {
    failures.push(`${rel}: contains em dash character; use '-' instead`);
  }

  // Strip fenced code blocks before scanning markdown links and absolute leak checks
  const lines = raw.split(/\r?\n/);
  let inFence = false;
  for (let idx = 0; idx < lines.length; idx++) {
    const line = lines[idx];
    if (/^\s*```/.test(line)) {
      inFence = !inFence;
      continue;
    }
    if (line.includes("/home/phamhoangthai")) {
      failures.push(`${rel}:${idx + 1}: hardcoded personal home path leaked`);
    }
    if (inFence) continue;

    // Disallow hardcoded personal skill paths inside skill prose
    if (
      rel.startsWith("skills/") &&
      /~\/\.gemini\/config\/skills\//.test(line)
    ) {
      failures.push(`${rel}:${idx + 1}: hardcoded '~/.gemini/config/skills/' path inside skill prose`);
    }

    const withoutComments = line.replace(/<!--[\s\S]*?-->/g, "");
    const linkRegex = /\[[^\]]*\]\(([^)]+)\)/g;
    let m;
    while ((m = linkRegex.exec(withoutComments)) !== null) {
      let target = m[1].trim();
      if (
        !target ||
        target.startsWith("#") ||
        target.startsWith("http://") ||
        target.startsWith("https://") ||
        target.startsWith("mailto:") ||
        target.includes("${") ||
        target.includes("<")
      ) {
        continue;
      }
      target = target.split("#")[0];
      if (!target) continue;
      const resolved = resolve(dirname(mdFile), target);
      if (!existsSync(resolved)) {
        failures.push(`${rel}:${idx + 1}: broken relative link '${m[1]}'`);
      }
    }
  }
}

function validatePluginManifests() {
  const pluginPath = join(repoRoot, ".claude-plugin", "plugin.json");
  const marketPath = join(repoRoot, ".claude-plugin", "marketplace.json");

  for (const manifestPath of [pluginPath, marketPath]) {
    const rel = relative(repoRoot, manifestPath);
    if (!existsSync(manifestPath)) {
      failures.push(`${rel}: missing manifest`);
      continue;
    }
    try {
      const parsed = JSON.parse(readFileSync(manifestPath, "utf8"));
      if (manifestPath === pluginPath) {
        if (!Array.isArray(parsed.skills) || parsed.skills.length === 0) {
          failures.push(`${rel}: 'skills' must be a non-empty array`);
        } else {
          for (const skillDir of parsed.skills) {
            const target = resolve(repoRoot, skillDir);
            if (!existsSync(target) || !statSync(target).isDirectory() || !existsSync(join(target, "SKILL.md"))) {
              failures.push(`${rel}: skill entry '${skillDir}' does not resolve to a directory with SKILL.md`);
            }
          }
        }
      }
    } catch (err) {
      failures.push(`${rel}: invalid JSON (${err.message})`);
    }
  }
}

const skillFiles = walk(join(repoRoot, "skills"), (_p, name) => name === "SKILL.md");
if (skillFiles.length === 0) {
  failures.push("skills/: no SKILL.md files found");
}
for (const sf of skillFiles) {
  validateFrontmatter(sf);
}

const mdFiles = walk(repoRoot, (_p, name) => name.endsWith(".md"));
for (const mf of mdFiles) {
  validateMarkdownLinksAndRules(mf);
}

const scriptFiles = walk(repoRoot, (_p, name) => name.endsWith(".sh"));
for (const sh of scriptFiles) {
  const rel = relative(repoRoot, sh);
  const content = readFileSync(sh, "utf8");
  if (content.includes("/home/phamhoangthai")) {
    failures.push(`${rel}: hardcoded personal home path leaked`);
  }
}

function validateCatalogAndWorkflows(skillFiles) {
  const catalogPath = join(repoRoot, "catalog.json");
  const pkgPath = join(repoRoot, "package.json");
  const pluginPath = join(repoRoot, ".claude-plugin", "plugin.json");

  if (!existsSync(catalogPath)) {
    failures.push("catalog.json: missing pack catalog");
  } else {
    try {
      const catalog = JSON.parse(readFileSync(catalogPath, "utf8"));
      const pkg = JSON.parse(readFileSync(pkgPath, "utf8"));
      const plugin = JSON.parse(readFileSync(pluginPath, "utf8"));

      if (catalog.version !== pkg.version) {
        failures.push(`catalog.json: version '${catalog.version}' does not match package.json '${pkg.version}'`);
      }
      if (catalog.version !== plugin.version) {
        failures.push(`catalog.json: version '${catalog.version}' does not match .claude-plugin/plugin.json '${plugin.version}'`);
      }

      const packs = catalog.packs;
      if (!packs || typeof packs !== "object" || Object.keys(packs).length === 0) {
        failures.push("catalog.json: 'packs' must be a non-empty object");
      } else {
        const seenSkills = new Map();
        const installText = readFileSync(join(repoRoot, "scripts", "install.sh"), "utf8");
        for (const [packName, packDef] of Object.entries(packs)) {
          if (!packDef || !Array.isArray(packDef.skills) || packDef.skills.length === 0) {
            failures.push(`catalog.json: pack '${packName}' must define a non-empty 'skills' array`);
            continue;
          }
          for (const skillName of packDef.skills) {
            if (seenSkills.has(skillName)) {
              failures.push(`catalog.json: skill '${skillName}' overlaps across packs '${seenSkills.get(skillName)}' and '${packName}'`);
            } else {
              seenSkills.set(skillName, packName);
            }
            const target = join(repoRoot, "skills", skillName, "SKILL.md");
            if (!existsSync(target)) {
              failures.push(`catalog.json: pack '${packName}' references missing skill '${skillName}'`);
            }
          }
          const expectedCase = new RegExp(`\\b${packName}\\)\\s+pack_skills=\\(${packDef.skills.join("\\s+")}\\)`);
          if (!expectedCase.test(installText)) {
            failures.push(`scripts/install.sh: pack '${packName}' is out of sync with catalog.json (${packDef.skills.join(" ")})`);
          }
        }

        for (const sf of skillFiles) {
          const skillName = basenameOfParent(sf);
          if (!seenSkills.has(skillName)) {
            failures.push(`catalog.json: skill '${skillName}' exists in skills/ but is not assigned to any pack`);
          }
        }
      }
    } catch (err) {
      failures.push(`catalog.json: invalid JSON (${err.message})`);
    }
  }

  const wfDir = join(repoRoot, "skills", "orchestration", "workflows");
  if (existsSync(wfDir)) {
    const wfFiles = walk(wfDir, (_p, name) => name.endsWith(".md"));
    const seenModes = new Set();
    for (const wf of wfFiles) {
      const rel = relative(repoRoot, wf);
      const text = readFileSync(wf, "utf8");
      const match = text.match(/^---\r?\n([\s\S]*?)\r?\n---/);
      if (!match) {
        failures.push(`${rel}: built-in workflow missing YAML frontmatter (mode, workspace_default, summary)`);
        continue;
      }
      const block = match[1];
      const modeMatch = block.match(/^mode:\s*(.+)$/m);
      const wsMatch = block.match(/^workspace_default:\s*(.+)$/m);
      const sumMatch = block.match(/^summary:\s*(.+)$/m);
      if (!modeMatch || !modeMatch[1].trim()) {
        failures.push(`${rel}: workflow frontmatter missing 'mode'`);
      } else {
        const mode = modeMatch[1].trim();
        if (seenModes.has(mode)) {
          failures.push(`${rel}: duplicate built-in workflow mode '${mode}'`);
        }
        seenModes.add(mode);
      }
      if (!wsMatch || !wsMatch[1].trim()) {
        failures.push(`${rel}: workflow frontmatter missing 'workspace_default'`);
      }
      if (!sumMatch || !sumMatch[1].trim()) {
        failures.push(`${rel}: workflow frontmatter missing 'summary'`);
      }
    }
  }

  const tplWf = join(repoRoot, "skills", "orchestration", "templates", "workflow-template.md");
  if (existsSync(tplWf)) {
    const relTpl = relative(repoRoot, tplWf);
    const tplMatch = readFileSync(tplWf, "utf8").match(/^---\r?\n([\s\S]*?)\r?\n---/);
    if (!tplMatch) {
      failures.push(`${relTpl}: missing YAML frontmatter (mode, workspace_default, summary)`);
    } else {
      const b = tplMatch[1];
      if (!/^mode:\s*\S+/m.test(b)) failures.push(`${relTpl}: frontmatter missing 'mode'`);
      if (!/^workspace_default:\s*\S+/m.test(b)) failures.push(`${relTpl}: frontmatter missing 'workspace_default'`);
      if (!/^summary:\s*\S+/m.test(b)) failures.push(`${relTpl}: frontmatter missing 'summary'`);
    }
  }
}

function basenameOfParent(filePath) {
  const parts = dirname(filePath).split(/[\\/]/);
  return parts[parts.length - 1];
}

validatePluginManifests();
validateCatalogAndWorkflows(skillFiles);

if (failures.length > 0) {
  console.error("Repository validation failed:\n");
  for (const err of failures) {
    console.error(`- ${err}`);
  }
  process.exit(1);
}

console.log(`Validated ${skillFiles.length} SKILL.md files, ${mdFiles.length} Markdown docs, and plugin manifests cleanly.`);
