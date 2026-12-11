-- 1つのプロジェクトの「鍵のかけ忘れ」監査。読み取りのみ: カタログを見るだけで、何も変更しない。
-- Data API が既定で公開するスキーマ（public）を調べる。ほかにも公開しているなら下の配列に足す
-- （Project Settings -> Data API -> Exposed schemas）。
-- severity: red = 公開キー（publishable key）だけで届く、amber = ログインした人なら誰でも、info = 目で確認。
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
-- 1) API から届くテーブルで RLS がオフ
select 'rls_off' as check, case when has_table_privilege('anon', t.oid, 'select') then 'red' else 'amber' end as severity,
       t.schema || '.' || t.name as object,
       'RLS がオフ: ' || case when has_table_privilege('anon', t.oid, 'select') then '公開キーを持っていれば誰でも読める' else 'ログインした人なら読める' end as detail,
       format('alter table %I.%I enable row level security;  -- そのあと必要なポリシーを追加する', t.schema, t.name) as fix
from tables t where not t.rls
  and (has_table_privilege('anon', t.oid, 'select') or has_table_privilege('authenticated', t.oid, 'select'))
union all
-- 2) RLS はオンだがポリシーが1つもない（API は何も返さない: 意図どおりなら問題なし）
select 'rls_no_policy', 'info', t.schema || '.' || t.name, 'RLS はオンでポリシーがない: API からは誰も読めない',
       '-- 意図どおり? 違うなら: create policy ... on ' || quote_ident(t.schema) || '.' || quote_ident(t.name) || ' ...'
from tables t where t.rls and not exists (select 1 from policies p where p.schema = t.schema and p.name = t.name)
union all
-- 3) 誰でも通すポリシー（using / with check がただの "true"）
select 'open_policy', case when p.roles && array['anon', 'public'] then (case when p.cmd in ('SELECT', 'ALL', 'UPDATE', 'DELETE') then 'red' else 'info' end) else 'amber' end,
       p.schema || '.' || p.name || ' / "' || p.policyname || '"',
       p.cmd || '（対象: ' || array_to_string(p.roles, ',') || '）が ' || case when p.qual = 'true' then 'using (true)' else 'with check (true)' end || ' のまま',
       '-- 条件を絞る（例: using (owner = (select auth.uid()))）か、削除する'
from policies p where (p.qual = 'true' or (p.qual = '' and p.with_check = 'true'))
union all
-- 4) anon が実行できる SECURITY DEFINER 関数（所有者の権限で動く）
select 'definer_fn_anon', 'red', n.nspname || '.' || pr.proname || '(' || pg_get_function_identity_arguments(pr.oid) || ')',
       'SECURITY DEFINER で anon が実行できる（自動の権限がまだあるプロジェクトでは、新しい関数に PUBLIC・anon・authenticated の実行権限が付く）',
       format('revoke execute on function %I.%I(%s) from public, anon, authenticated;  -- そのあと必要なロールにだけ grant する', n.nspname, pr.proname, pg_get_function_identity_arguments(pr.oid))
from pg_proc pr join pg_namespace n on n.oid = pr.pronamespace
where n.nspname in (select schema from exposed) and pr.prosecdef and has_function_privilege('anon', pr.oid, 'execute')
  and not exists (select 1 from pg_depend d where d.objid = pr.oid and d.deptype = 'e')
union all
-- 4b) 同じものだが、実行できるのはログインした人だけ（登録したばかりのアカウントも含め、誰でも）
select 'definer_fn_authenticated', 'amber', n.nspname || '.' || pr.proname || '(' || pg_get_function_identity_arguments(pr.oid) || ')',
       'SECURITY DEFINER でログインした人なら誰でも実行できる',
       format('revoke execute on function %I.%I(%s) from public, authenticated;  -- 必要なロールにだけ grant し直す', n.nspname, pr.proname, pg_get_function_identity_arguments(pr.oid))
from pg_proc pr join pg_namespace n on n.oid = pr.pronamespace
where n.nspname in (select schema from exposed) and pr.prosecdef
  and not has_function_privilege('anon', pr.oid, 'execute') and has_function_privilege('authenticated', pr.oid, 'execute')
  and not exists (select 1 from pg_depend d where d.objid = pr.oid and d.deptype = 'e')
union all
-- 5) 所有者の権限で読むビュー（security_invoker なし）。下のテーブルの RLS が飛ばされる
select 'view_bypass', case when has_table_privilege('anon', c.oid, 'select') then 'red' else 'amber' end, n.nspname || '.' || c.relname,
       'security_invoker のないビュー: 所有者としてテーブルを読むので RLS をすり抜ける',
       format('alter view %I.%I set (security_invoker = true);', n.nspname, c.relname)
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where c.relkind = 'v' and n.nspname in (select schema from exposed)
  and not coalesce(c.reloptions @> array['security_invoker=true'] or c.reloptions @> array['security_invoker=on'], false)
  and (has_table_privilege('anon', c.oid, 'select') or has_table_privilege('authenticated', c.oid, 'select'))
  and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')
)
select * from findings
order by case severity when 'red' then 1 when 'amber' then 2 else 3 end, "check", object;
