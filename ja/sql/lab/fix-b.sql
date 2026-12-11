-- 実験用のみ。「Client B」（project-b.sql）の鍵のかけ忘れを閉じる。
-- 「ログインしている人はうちの担当者か?」を1か所にまとめる。SECURITY INVOKER で足りる: b_agents の
-- ポリシー "agents read themselves" で、担当者は自分の行を見られるから。
create or replace function public.b_is_agent() returns boolean language sql stable security invoker set search_path = '' as $$
  select exists (select 1 from public.b_agents where id = (select auth.uid()));
$$;
revoke execute on function public.b_is_agent() from public, anon;

-- 穴1: チケットを読めるのは担当者だけ（以前: ログインした人全員）
drop policy if exists "signed-in users read tickets" on public.b_tickets;
drop policy if exists "agents read tickets" on public.b_tickets;
create policy "agents read tickets" on public.b_tickets for select to authenticated using ((select public.b_is_agent()));
drop policy if exists "agents update tickets" on public.b_tickets;
create policy "agents update tickets" on public.b_tickets for update to authenticated
  using ((select public.b_is_agent())) with check ((select public.b_is_agent()));

-- 穴2: RLS をオン、担当者だけ
alter table public.b_staff_notes enable row level security;
drop policy if exists "agents read notes" on public.b_staff_notes;
create policy "agents read notes" on public.b_staff_notes for select to authenticated using ((select public.b_is_agent()));

-- 穴3: 関数は呼び出した人の権限で動くようにする（上のポリシーが効く）。anon は呼べない。
-- 閉じたチケットの件数も返す: RLS では拒否された update はエラーにならず、0行変わるだけ
-- （以前の "returns void" はどちらでも 204 を返していた）。戻り値の型を変えるには drop + create が必要。
drop function if exists public.b_close_ticket(bigint);
create function public.b_close_ticket(ticket bigint) returns integer language sql security invoker set search_path = '' as $$
  with closed as (update public.b_tickets set status = 'closed' where id = ticket and status <> 'closed' returning 1)
  select count(*)::int from closed;
$$;
revoke execute on function public.b_close_ticket(bigint) from public, anon;
select 'client B fixed' as done;
