#!/usr/bin/env node
// Audit many Supabase projects in one go, read only.
// For each project picked by --prefix (or --all): the Security Advisor lints (supabase db advisors)
// and sql/audit.sql (supabase db query). Writes out/latest.json, out/findings.csv and app/report.html,
// and compares with the previous out/latest.json ("new since last run" / "fixed since last run").
//
// Needs: the Supabase CLI, logged in (`supabase login`) or SUPABASE_ACCESS_TOKEN set to YOUR token.
// Nothing here changes a project: audit.sql only reads the catalog, `db advisors` only reads.
//
//   node scripts/audit-all.mjs --prefix client-        # every project whose name starts with "client-"
//   node scripts/audit-all.mjs --prefix a- --prefix b-  # several prefixes
//   node scripts/audit-all.mjs --all                    # every project your login can see
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { mkdtemp, readFile, writeFile, mkdir, rm, rename } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const run = promisify(execFile);
const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const args = process.argv.slice(2);
const prefixes = args.flatMap((a, i) => (a === '--prefix' ? [args[i + 1]] : [])).filter(Boolean);
const all = args.includes('--all');
if (!all && prefixes.length === 0) {
  console.error('Pick the projects: --prefix <name-prefix> (repeatable) or --all');
  process.exit(2);
}
const sqlFile = join(root, 'sql', 'audit.sql');
const outDir = join(root, 'out');
const LEVEL = { ERROR: 'red', WARN: 'amber', INFO: 'info' };

// The CLI keeps a small state folder (supabase/.temp) in its working directory: give it a throwaway one.
const work = await mkdtemp(join(tmpdir(), 'audit-all-'));
const cli = async (cliArgs) => {
  const { stdout } = await run('supabase', cliArgs, { cwd: work, maxBuffer: 20 * 1024 * 1024 });
  return JSON.parse(stdout);
};

const projects = (await cli(['projects', 'list', '-o', 'json']))
  .filter((p) => all || prefixes.some((pre) => p.name.startsWith(pre)))
  .sort((a, b) => a.name.localeCompare(b.name));
console.log(`${projects.length} project(s): ${projects.map((p) => p.name).join(', ') || '-'}`);

const results = [];
for (const p of projects) {
  const started = Date.now();
  const entry = { project: p.name, status: p.status, findings: [], error: null, seconds: 0 };
  if (p.status !== 'ACTIVE_HEALTHY') {
    entry.error = `skipped: status ${p.status} (paused projects cannot be queried)`;
  } else {
    try {
      const rows = (await cli(['db', 'query', '--linked', '--project-ref', p.ref, '-f', sqlFile, '--output-format', 'json'])).rows ?? [];
      const lints = (await cli(['db', 'advisors', '--linked', '--project-ref', p.ref, '--type', 'security', '--level', 'info', '--output-format', 'json'])).results ?? [];
      // Which objects did the advisor name? Used to mark "advisor also flags this" on our own findings.
      // Some lints are about a table or function (schema + name), others about a service (e.g. entity "Auth").
      const lintObject = (l) => (l.metadata?.schema && l.metadata?.name ? `${l.metadata.schema}.${l.metadata.name}` : l.metadata?.entity ?? l.metadata?.type ?? 'project');
      const advisorObjects = new Set(lints.map(lintObject));
      for (const r of rows) {
        const base = r.object.split(/[ (]/)[0]; // "public.t / "policy"" or "public.fn(args)" -> "public.t" / "public.fn"
        entry.findings.push({ source: 'audit.sql', check: r.check, severity: r.severity, object: r.object, detail: r.detail, fix: r.fix, advisorToo: advisorObjects.has(base) });
      }
      // Advisor lints on objects audit.sql has no row for. A different lint on an object we already list is not shown separately.
      const ours = new Set(rows.map((r) => r.object.split(/[ (]/)[0]));
      for (const l of lints) {
        const obj = lintObject(l);
        if (ours.has(obj)) continue;
        entry.findings.push({ source: 'advisor', check: l.name, severity: LEVEL[l.level] ?? 'info', object: obj, detail: l.detail.replaceAll('\\`', '`'), fix: `-- see ${l.remediation}`, advisorToo: true });
      }
    } catch (e) {
      entry.error = String(e.stderr || e.message).trim().split('\n').slice(-1)[0];
    }
  }
  entry.seconds = Math.round((Date.now() - started) / 100) / 10;
  const count = (s) => entry.findings.filter((f) => f.severity === s).length;
  console.log(`${p.name.padEnd(28)} red ${count('red')}  amber ${count('amber')}  info ${count('info')}  ${entry.seconds}s${entry.error ? '  ' + entry.error : ''}`);
  results.push(entry);
}
await rm(work, { recursive: true, force: true });

// Compare with the previous run.
const key = (proj, f) => `${proj}|${f.check}|${f.object}`;
const latestPath = join(outDir, 'latest.json');
const previous = existsSync(latestPath) ? JSON.parse(await readFile(latestPath, 'utf8')) : null;
const prevKeys = new Set(previous ? previous.results.flatMap((r) => r.findings.map((f) => key(r.project, f))) : []);
const nowKeys = new Set(results.flatMap((r) => r.findings.map((f) => key(r.project, f))));
const audited = new Set(results.filter((r) => !r.error).map((r) => r.project));
for (const r of results) for (const f of r.findings) f.isNew = previous ? !prevKeys.has(key(r.project, f)) : false;
const fixed = previous
  ? previous.results.flatMap((r) => (audited.has(r.project) ? r.findings.filter((f) => !nowKeys.has(key(r.project, f))).map((f) => ({ project: r.project, ...f })) : []))
  : [];

const report = { ranAt: new Date().toISOString(), previousRanAt: previous?.ranAt ?? null, results, fixed };
await mkdir(outDir, { recursive: true });
if (previous) await rename(latestPath, join(outDir, 'previous.json'));
await writeFile(latestPath, JSON.stringify(report, null, 2));
const csvCell = (v) => `"${String(v ?? '').replaceAll('"', '""')}"`;
const csv = [['project', 'severity', 'check', 'object', 'source', 'advisor_too', 'new', 'detail', 'fix'].join(',')]
  .concat(results.flatMap((r) => r.findings.map((f) => [r.project, f.severity, f.check, f.object, f.source, f.advisorToo, f.isNew, f.detail, f.fix].map(csvCell).join(','))))
  .join('\n');
await writeFile(join(outDir, 'findings.csv'), csv + '\n');

// The page: the template with the data put in. No server, no keys, project refs are not included.
const template = await readFile(join(root, 'app', 'report.template.html'), 'utf8');
const data = JSON.stringify(report).replaceAll('<', '\\u003c');
await writeFile(join(root, 'app', 'report.html'), template.replace('/*DATA*/null', () => data));
console.log(`wrote out/latest.json, out/findings.csv, app/report.html${previous ? ` (compared with the run of ${previous.ranAt})` : ''}`);
