-- Forgotten-lock audit for ONE project. Read only: it looks at the catalog, it changes nothing.
-- Checks the schemas the Data API exposes by default (public). Add yours to the array below if you
-- exposed more (Project Settings -> Data API -> Exposed schemas).
-- severity: red = reachable with the publishable key alone, amber = any signed-in user, info = check by eye.
with exposed(schema) as (select unnest(array['public'])),
tables as (
  select c.oid, n.nspname as schema, c.relname as name, c.relrowsecurity as rls
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where c.relkind in ('r', 'p') and n.nspname in (select schema from exposed)
),
policies as (
  select p.schemaname as schema, p.tablename as name, p.policyname, p.cmd, p.roles::text[] as roles,
         coalesce(p.qual, '') as qual, coalesce(p.with_check, '') as with_check
  from pg_policies p where p.schemaname in (select schema from exposed)
),
findings as (
-- 1) RLS off on a table the API can reach
select 'rls_off' as check, case when has_table_privilege('anon', t.oid, 'select') then 'red' else 'amber' end as severity,
       t.schema || '.' || t.name as object,
       'RLS is off: ' || case when has_table_privilege('anon', t.oid, 'select') then 'anyone with the publishable key can read it' else 'signed-in users can read it' end as detail,
       format('alter table %I.%I enable row level security;  -- then add the policies you need', t.schema, t.name) as fix
from tables t where not t.rls
  and (has_table_privilege('anon', t.oid, 'select') or has_table_privilege('authenticated', t.oid, 'select'))
union all
-- 2) RLS on but no policy at all (the API returns nothing: fine if intended)
select 'rls_no_policy', 'info', t.schema || '.' || t.name, 'RLS is on and there is no policy: nobody reads it through the API',
       '-- intended? if not: create policy ... on ' || quote_ident(t.schema) || '.' || quote_ident(t.name) || ' ...'
from tables t where t.rls and not exists (select 1 from policies p where p.schema = t.schema and p.name = t.name)
union all
-- 3) a policy that lets anyone through (using/with check is just "true")
select 'open_policy', case when p.roles && array['anon', 'public'] then (case when p.cmd in ('SELECT', 'ALL', 'UPDATE', 'DELETE') then 'red' else 'info' end) else 'amber' end,
       p.schema || '.' || p.name || ' / "' || p.policyname || '"',
       p.cmd || ' for ' || array_to_string(p.roles, ',') || ' with ' || case when p.qual = 'true' then 'using (true)' else 'with check (true)' end,
       '-- narrow it, e.g. using (owner = (select auth.uid())), or drop it'
from policies p where (p.qual = 'true' or (p.qual = '' and p.with_check = 'true'))
union all
-- 4) SECURITY DEFINER function that anon may execute (it runs with its owner's rights)
select 'definer_fn_anon', 'red', n.nspname || '.' || pr.proname || '(' || pg_get_function_identity_arguments(pr.oid) || ')',
       'SECURITY DEFINER and executable by anon (on projects that still have the automatic grants, a new function is granted to PUBLIC, anon and authenticated)',
       format('revoke execute on function %I.%I(%s) from public, anon, authenticated;  -- then grant it to the role that needs it', n.nspname, pr.proname, pg_get_function_identity_arguments(pr.oid))
from pg_proc pr join pg_namespace n on n.oid = pr.pronamespace
where n.nspname in (select schema from exposed) and pr.prosecdef and has_function_privilege('anon', pr.oid, 'execute')
  and not exists (select 1 from pg_depend d where d.objid = pr.oid and d.deptype = 'e')
union all
-- 4b) the same, but only signed-in users may execute it (any account, including a fresh sign-up)
select 'definer_fn_authenticated', 'amber', n.nspname || '.' || pr.proname || '(' || pg_get_function_identity_arguments(pr.oid) || ')',
       'SECURITY DEFINER and executable by every signed-in user',
       format('revoke execute on function %I.%I(%s) from public, authenticated;  -- grant it back to the role that needs it', n.nspname, pr.proname, pg_get_function_identity_arguments(pr.oid))
from pg_proc pr join pg_namespace n on n.oid = pr.pronamespace
where n.nspname in (select schema from exposed) and pr.prosecdef
  and not has_function_privilege('anon', pr.oid, 'execute') and has_function_privilege('authenticated', pr.oid, 'execute')
  and not exists (select 1 from pg_depend d where d.objid = pr.oid and d.deptype = 'e')
union all
-- 5) a view that reads with its owner's rights (no security_invoker), so RLS of the tables under it is skipped
select 'view_bypass', case when has_table_privilege('anon', c.oid, 'select') then 'red' else 'amber' end, n.nspname || '.' || c.relname,
       'view without security_invoker: it reads the tables as its owner, past their RLS',
       format('alter view %I.%I set (security_invoker = true);', n.nspname, c.relname)
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where c.relkind = 'v' and n.nspname in (select schema from exposed)
  and not coalesce(c.reloptions @> array['security_invoker=true'] or c.reloptions @> array['security_invoker=on'], false)
  and (has_table_privilege('anon', c.oid, 'select') or has_table_privilege('authenticated', c.oid, 'select'))
  and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')
)
select * from findings
order by case severity when 'red' then 1 when 'amber' then 2 else 3 end, "check", object;
