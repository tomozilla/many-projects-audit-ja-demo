-- 実験用のみ。「Client B: サポート窓口」。別の種類の鍵のかけ忘れを、わざと仕込む。
create table if not exists public.b_agents (id uuid primary key, name text not null);
alter table public.b_agents enable row level security;
drop policy if exists "agents read themselves" on public.b_agents;
create policy "agents read themselves" on public.b_agents for select to authenticated using (id = (select auth.uid()));

-- 穴1: ログインした人なら誰でも全チケットを読める（「authenticated = 信頼できる」ポリシー）
create table if not exists public.b_tickets (id bigint generated always as identity primary key, customer_email text, subject text, status text default 'open');
alter table public.b_tickets enable row level security;
drop policy if exists "signed-in users read tickets" on public.b_tickets;
create policy "signed-in users read tickets" on public.b_tickets for select to authenticated using (true);

-- 穴2: 社内メモ。RLS を一度もオンにしていない
create table if not exists public.b_staff_notes (id bigint generated always as identity primary key, ticket_id bigint, note text);

-- 穴3: データを変更する SECURITY DEFINER 関数。公開キーを持っていれば誰でも呼べる
create or replace function public.b_close_ticket(ticket bigint) returns void language sql security definer set search_path = '' as $$
  update public.b_tickets set status = 'closed' where id = ticket;
$$;

insert into public.b_tickets (customer_email, subject) select 'customer' || g || '@example.com', 'ログインできません' from generate_series(1, 3) g where not exists (select 1 from public.b_tickets);
insert into public.b_staff_notes (ticket_id, note) select g, '折り返し済み、スクリーンショット待ち' from generate_series(1, 2) g where not exists (select 1 from public.b_staff_notes);
select 'client B planted' as done;
