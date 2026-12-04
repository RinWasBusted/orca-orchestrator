// Zero-dependency repository validator for skills, plugin manifests, links, and portability.
import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import { dirname, join, relative, resolve } from "node:path";

const repoRoot = resolve(dirname(new URL(import.meta.url).pathname), "..");
const failures = [];

function walk(dir, filterFn) {
  const results = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.name === ".git" || entry.name === "node_modules") continue;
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

    // Disallow hardcoded personal skill paths outside harness-compatibility documentation
    if (
      rel.startsWith("skills/") &&
      rel !== "skills/orchestration/references/harness-compatibility.md" &&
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

validatePluginManifests();

if (failures.length > 0) {
  console.error("Repository validation failed:\n");
  for (const err of failures) {
    console.error(`- ${err}`);
  }
  process.exit(1);
}

console.log(`Validated ${skillFiles.length} SKILL.md files, ${mdFiles.length} Markdown docs, and plugin manifests cleanly.`);
