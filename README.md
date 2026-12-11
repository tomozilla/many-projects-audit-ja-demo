# many-projects-audit-ja-demo

English | [日本語](README.ja.md)

A small learning demo for **finding forgotten locks in many Supabase projects at once** (a fictional two-person dev shop with one project per client):

- **Plant** typical gaps in two throwaway projects: a table without RLS, policies that are just `true`, `SECURITY DEFINER` functions callable without signing in (one of them changes data), a view that reads past RLS, RLS on with no policy.
- **See them from outside** with only the publishable key.
- **Look for them** with the Security Advisor (dashboard and `supabase db advisors`) and with a short read-only catalog query, `sql/audit.sql`, that also lists what the Advisor leaves out on purpose (`SELECT ... using (true)`).
- **Loop over every project** whose name starts with a prefix (`scripts/check-loop.sh`), or build a **report page** with red / amber / info, the fix hint per finding, and what is new or fixed since the last run (`scripts/audit-all.mjs` -> `app/report.html`).
- **Fix** and check again (`sql/lab/fix-*.sql`).

> **A personal learning project.** Not an official tool of any company. Dashboards, CLI output, prices and features change; everything here was checked on 2026-12-11.

This is the code for two Japanese articles on Qiita: a how-to and an article about the report page.

Page/UI texts and code comments are English. Japanese copies (Japanese comments and UI) are in [`ja/`](ja/). All sample data is fictional (emails `@example.com`).

## Files

| File | What it is |
|---|---|
| `sql/audit.sql` | The audit for ONE project. Read only (catalog queries). Checks the `public` schema (add your other exposed schemas at the top). Columns: `check`, `severity`, `object`, `detail`, `fix` (a hint, not run) |
| `scripts/check-loop.sh` | `bash scripts/check-loop.sh <name-prefix>`: for each matching project, the Security Advisor lints and the rows of `audit.sql`, printed in the terminal |
| `scripts/audit-all.mjs` | `node scripts/audit-all.mjs --prefix <name-prefix>` (repeatable) or `--all`: the same two reads per project, merged, compared with the last run; writes `out/latest.json`, `out/previous.json`, `out/findings.csv`, `app/report.html` |
| `app/report.template.html` | The report page template (no server, no keys); the script writes `app/report.html` with the data inside |
| `sql/lab/project-a.sql` | LAB ONLY. "Client A: sales app" with five planted gaps (objects `a_*`) |
| `sql/lab/project-b.sql` | LAB ONLY. "Client B: support desk" with three planted gaps (objects `b_*`) |
| `sql/lab/fix-a.sql`, `sql/lab/fix-b.sql` | LAB ONLY. The fixes. Safe to run twice |
| `sql/lab/new-gap-b.sql`, `sql/lab/fix-new-gap-b.sql` | LAB ONLY. A new table without RLS after the fixes (to see "new since the last run"), and its fix |
| `sql/lab/cleanup.sql` | LAB ONLY. Drops everything the lab files created |
| `ja/` | The same files with Japanese comments and Japanese UI |

## Prerequisites

- **Projects you own and may audit.** Run the `sql/lab/` files only in throwaway projects. I used two Pro projects (Micro compute) in one organization; nothing here needs Pro except the leaked-password setting mentioned below.
- The Supabase CLI, logged in (`supabase login`), or `SUPABASE_ACCESS_TOKEN` set to **your own** personal access token. I used CLI 2.117.0.
- Node.js 18+ (built-in modules only).
- My lab projects still had the automatic grants for new tables and functions in `public` (`anon`, `authenticated`, `service_role`). Per the docs ([Securing your API](https://supabase.com/docs/guides/api/securing-your-api)), Supabase is moving the platform default to revoke them. On a project with the new default, the `sql/lab/` files will not reproduce as written until you add `grant` statements (not tested).

## Steps (how-to)

1. In each throwaway project: `sql/lab/project-a.sql` in one, `sql/lab/project-b.sql` in the other (SQL Editor, or `supabase db query --linked --project-ref <PROJECT_REF> -f <file>`).
2. From outside, with only the publishable key:
   ```bash
   curl "https://<PROJECT_REF>.supabase.co/rest/v1/a_leads_import" -H "apikey: <PUBLISHABLE_KEY>"
   curl -X POST "https://<PROJECT_REF>.supabase.co/rest/v1/rpc/b_close_ticket" -H "apikey: <PUBLISHABLE_KEY>" -H "content-type: application/json" -d '{"ticket":1}'
   ```
3. Dashboard: **Advisors -> Security Advisor** in each project.
4. Terminal: `bash scripts/check-loop.sh <name-prefix>`.
5. Fix: `sql/lab/fix-a.sql`, `sql/lab/fix-b.sql`. Then steps 2 and 4 again.

Note for the CLI: `--project-ref` alone was refused ("only applies ... with --linked"); `--linked --project-ref <ref>` worked without `supabase link`. The CLI writes a small `supabase/.temp` folder in the folder you run it from; both scripts run it in a temporary folder. The current [CLI reference](https://supabase.com/docs/reference/cli/supabase-db-advisors) marks `--linked` / `--project-ref` as deprecated in favour of `--remote=<ref>` (removed in v4) and says `db advisors` is planned for deprecation; I only ran the form used here, on 2.117.0.

## The report (`app/`)

```bash
node scripts/audit-all.mjs --prefix <name-prefix>
open app/report.html
```

- It refuses to run without `--prefix` or `--all`, so you do not audit a project by accident.
- Paused projects are listed as skipped and not queried.
- Each finding says whether the Advisor flags the same object; Advisor lints on objects that `audit.sql` has no row for (for example Auth settings) go to the "Advisor only" column. A different Advisor lint on an object that is already listed is not shown separately.
- "New" and "Fixed since the last run" compare project + check + object with `out/latest.json` of the previous run.
- The page contains project names, object names and fix hints, but no project refs and no keys. Still, it is a list of what is open where: **keep `out/` and `app/report.html` private** (both are git-ignored).

Run time on my two projects: about 6 seconds per project (one advisor call and one query each), about 13 seconds for a run.

## What I found (2026-12-11)

- The dashboard Security Advisor and `supabase db advisors` flagged the table without RLS, the view, and the definer functions. They did **not** flag the anon `SELECT ... using (true)` policy on the contact form, nor the "every signed-in user reads every ticket" policy. The dashboard lint "RLS Policy Always True" says that `SELECT` policies with `USING (true)` are excluded on purpose; it flagged only the `INSERT ... with check (true)`, and that lint did not appear in the CLI output.
- With only the publishable key, the planted `b_close_ticket()` closed a ticket (204).
- In my lab projects (which still had the automatic grants), a new function in `public` had `EXECUTE` for `PUBLIC` **and** separate grants for `anon`, `authenticated`, `service_role`. `revoke ... from public` alone left anon able to call it; the fix is `from public, anon, authenticated` (then grant to the role that needs it).
- Default privileges: the four `alter default privileges ... in schema public` lines from the docs page "Securing your API" closed new **tables** for anon, but a new **function** was still callable by anon and signed-in users (per-schema defaults add to the global ones, and the global default gives `EXECUTE` to `PUBLIC`). This closed new functions in my test: `alter default privileges for role postgres revoke execute on functions from public;` (no `in schema`, applies to every schema) plus `alter default privileges for role postgres in schema public revoke execute on functions from anon, authenticated;`. I put the defaults back afterwards.
- A function that had been left behind by an earlier, unrelated experiment showed up in the audit (`drop schema ... cascade` had not removed a SQL function in `public` that read from that schema).
- After the fixes, a non-agent calling the old `returns void` close function got 204 while nothing changed (RLS makes a refused update "0 rows", not an error). `fix-b.sql` makes it return the number of tickets it closed.
- In the second project, the advisor started to report `auth_leaked_password_protection` after I had created demo users with passwords (it was not in the earlier runs; I did not find out why). Turning on **Authentication -> Sign In / Providers -> Email -> Prevent use of leaked passwords** (Pro plan and above) cleared it.

## Verified

Re-run from scratch on 2026-12-11 07:16-07:18 UTC with the files in this repo, from a clean copy: `cleanup.sql` in both projects, `project-a.sql` / `project-b.sql`, `check-loop.sh` (output as in the article), `audit-all.mjs` run 1 (A: 4 red, 2 info; B: 2 red, 1 amber), publishable-key probes (3 / 2 / 3 rows, the definer function answered 6000, the close function 204), `fix-a.sql`, `fix-b.sql` twice, `new-gap-b.sql`, run 2 (8 fixed, 1 new red `b_csv_export`), `fix-new-gap-b.sql`, run 3 (only the 2 intended info rows). After the fixes: every probe with the publishable key 0 rows or `permission denied`; a signed-in member got `permission denied` for `a_monthly_total()`; a signed-in non-agent read 0 tickets and closed 0; an agent read 3 tickets, closed 1, then 0. The contact form took a valid post (201) and refused an empty message and an address without `@` (RLS). A paused project was skipped; no `--prefix` -> refused. The Japanese copies in `ja/` (`audit-all.mjs`, `check-loop.sh`, `audit.sql`, the report page) were run once, read only, on the same two projects after the fixes.

## Cost

From the Supabase pricing page and docs on 2026-12-11; check them again before you rely on them.

- The audit itself (project list, advisors, a read-only query through the CLI / Management API): I found **no per-call price**. There are rate limits; I did not look up or hit the numbers.
- What costs money is the projects: Pro plan from $25/month per organization (includes $10 of compute credits), Micro compute about $0.01344 per hour (about $10/month). My second throwaway project existed for a few hours and was deleted: a few cents, calculated, not measured.
- Leaked password protection is available on the Pro plan and above; no extra price listed.

## Security notes

- **The CLI login / access token reaches every project of your organizations.** Do not commit it, do not leave it on a shared machine. In CI, keep it in the CI secret store. Per the docs, organization-wide MFA enforcement does not apply to personal access tokens.
- `audit.sql` only reads. The `fix` column is a hint; read it before you run anything. Some "findings" are intended (a public read policy for public data, a table that only the back office reads): decide per finding.
- `audit.sql` looks at the `public` schema only, at tables, policies, `SECURITY DEFINER` functions and views. It does not check Storage policies, Edge Functions, Auth settings (the Advisor does some), or other exposed schemas unless you add them.
- The global `alter default privileges ... revoke execute on functions from public` affects every schema. Helper functions you call from RLS policies in another schema then need an explicit `grant execute` (not tested).
- Keep `out/` and `app/report.html` private.

## Not verified

- More than two projects; rate limits; a schedule (cron / CI).
- Other exposed schemas; Branching projects; the Free plan.
- Why the leaked-password lint appeared only after demo users existed.

## Cleanup

1. `sql/lab/cleanup.sql` in each lab project.
2. Delete the demo users (**Authentication -> Users**).
3. Delete throwaway projects (**Project Settings -> General -> Delete project**).
4. If you tried the default privileges, put them back and check `pg_default_acl`.
5. Delete `out/` and `app/report.html` when you are done.

## License

MIT (see [LICENSE](LICENSE)).
