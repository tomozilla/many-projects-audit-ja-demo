#!/usr/bin/env node
// たくさんの Supabase プロジェクトをまとめて監査する。読み取りのみ。
// --prefix（または --all）で選んだプロジェクトごとに: Security Advisor の lint（supabase db advisors）
// と sql/audit.sql（supabase db query）を実行する。out/latest.json・out/findings.csv・app/report.html を書き出し、
// 前回の out/latest.json と比べる（「前回から新しく出たもの」/「前回から直ったもの」）。
//
// 必要なもの: Supabase CLI にログイン済み（`supabase login`）、または SUPABASE_ACCESS_TOKEN に「自分の」トークンを設定。
// ここではプロジェクトを何も変更しない: audit.sql はカタログを読むだけ、`db advisors` も読むだけ。
//
//   node scripts/audit-all.mjs --prefix client-        # 名前が "client-" で始まるプロジェクトすべて
//   node scripts/audit-all.mjs --prefix a- --prefix b-  # プレフィックスを複数指定
//   node scripts/audit-all.mjs --all                    # ログインで見えるプロジェクトすべて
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
  console.error('対象のプロジェクトを選んでください: --prefix <名前の先頭>（複数指定可）または --all');
  process.exit(2);
}
const sqlFile = join(root, 'sql', 'audit.sql');
const outDir = join(root, 'out');
const LEVEL = { ERROR: 'red', WARN: 'amber', INFO: 'info' };

// CLI は作業ディレクトリに小さな状態フォルダ（supabase/.temp）を作る: 使い捨てのフォルダを渡す。
const work = await mkdtemp(join(tmpdir(), 'audit-all-'));
const cli = async (cliArgs) => {
  const { stdout } = await run('supabase', cliArgs, { cwd: work, maxBuffer: 20 * 1024 * 1024 });
  return JSON.parse(stdout);
};

const projects = (await cli(['projects', 'list', '-o', 'json']))
  .filter((p) => all || prefixes.some((pre) => p.name.startsWith(pre)))
  .sort((a, b) => a.name.localeCompare(b.name));
console.log(`対象 ${projects.length} 件: ${projects.map((p) => p.name).join(', ') || '-'}`);

const results = [];
for (const p of projects) {
  const started = Date.now();
  const entry = { project: p.name, status: p.status, findings: [], error: null, seconds: 0 };
  if (p.status !== 'ACTIVE_HEALTHY') {
    entry.error = `スキップ: 状態 ${p.status}（一時停止中のプロジェクトには問い合わせできません）`;
  } else {
    try {
      const rows = (await cli(['db', 'query', '--linked', '--project-ref', p.ref, '-f', sqlFile, '--output-format', 'json'])).rows ?? [];
      const lints = (await cli(['db', 'advisors', '--linked', '--project-ref', p.ref, '--type', 'security', '--level', 'info', '--output-format', 'json'])).results ?? [];
      // アドバイザーはどのオブジェクトを挙げたか? 自前の検出に「アドバイザーも指摘している」の印を付けるのに使う。
      // lint にはテーブルや関数についてのもの（schema + name）と、サービスについてのもの（例: entity "Auth"）がある。
      const lintObject = (l) => (l.metadata?.schema && l.metadata?.name ? `${l.metadata.schema}.${l.metadata.name}` : l.metadata?.entity ?? l.metadata?.type ?? 'project');
      const advisorObjects = new Set(lints.map(lintObject));
      for (const r of rows) {
        const base = r.object.split(/[ (]/)[0]; // "public.t / "policy"" や "public.fn(args)" -> "public.t" / "public.fn"
        entry.findings.push({ source: 'audit.sql', check: r.check, severity: r.severity, object: r.object, detail: r.detail, fix: r.fix, advisorToo: advisorObjects.has(base) });
      }
      // audit.sql に行がない対象についてのアドバイザーの lint。すでに出ている対象についての別の lint は、別の行としては出さない。
      const ours = new Set(rows.map((r) => r.object.split(/[ (]/)[0]));
      for (const l of lints) {
        const obj = lintObject(l);
        if (ours.has(obj)) continue;
        entry.findings.push({ source: 'advisor', check: l.name, severity: LEVEL[l.level] ?? 'info', object: obj, detail: l.detail.replaceAll('\\`', '`'), fix: `-- 参照: ${l.remediation}`, advisorToo: true });
      }
    } catch (e) {
      entry.error = String(e.stderr || e.message).trim().split('\n').slice(-1)[0];
    }
  }
  entry.seconds = Math.round((Date.now() - started) / 100) / 10;
  const count = (s) => entry.findings.filter((f) => f.severity === s).length;
  console.log(`${p.name.padEnd(28)} red ${count('red')}  amber ${count('amber')}  info ${count('info')}  ${entry.seconds}秒${entry.error ? '  ' + entry.error : ''}`);
  results.push(entry);
}
await rm(work, { recursive: true, force: true });

// 前回の実行と比べる。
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

// ページ: テンプレートにデータを埋め込む。サーバーなし、キーなし、プロジェクト ref は含めない。
const template = await readFile(join(root, 'app', 'report.template.html'), 'utf8');
const data = JSON.stringify(report).replaceAll('<', '\\u003c');
await writeFile(join(root, 'app', 'report.html'), template.replace('/*DATA*/null', () => data));
console.log(`out/latest.json・out/findings.csv・app/report.html を書き出しました${previous ? `（${previous.ranAt} の実行結果と比較）` : ''}`);
