-- 実験用のみ。「Client A: 営業アプリ」。鍵のかけ忘れを5つ、わざと仕込む。
-- 使い捨てのプロジェクトで実行する。オブジェクトはすべて a_ で始まるので後片付けが簡単。
create table if not exists public.a_customers (id bigint generated always as identity primary key, owner uuid, name text not null);
alter table public.a_customers enable row level security;
drop policy if exists "owners read their customers" on public.a_customers;
create policy "owners read their customers" on public.a_customers for select to authenticated using (owner = (select auth.uid()));

-- 穴1: 一度きりのインポート用テーブル。RLS を一度もオンにしていない
create table if not exists public.a_leads_import (id bigint generated always as identity primary key, email text, phone text, note text);

-- 穴2: RLS はオンだがポリシーがない（API からは誰も読めない: 意図どおりかもしれないし、忘れたのかもしれない）
create table if not exists public.a_invoices (id bigint generated always as identity primary key, customer_id bigint, amount int);
alter table public.a_invoices enable row level security;

-- 穴3: 誰でも書き込めて（これは問題なし）、しかも誰でも読める（これは問題あり）問い合わせフォーム
create table if not exists public.a_contact_form (id bigint generated always as identity primary key, email text, message text, created_at timestamptz default now());
alter table public.a_contact_form enable row level security;
drop policy if exists "anyone can send" on public.a_contact_form;
drop policy if exists "anyone can read" on public.a_contact_form;
create policy "anyone can send" on public.a_contact_form for insert to anon with check (true);
create policy "anyone can read" on public.a_contact_form for select to anon using (true);

-- 穴4: public にある SECURITY DEFINER 関数（自動の権限がまだあるプロジェクトでは、新しい関数に PUBLIC・anon・authenticated の実行権限が付く）
create or replace function public.a_monthly_total() returns bigint language sql security definer set search_path = '' as $$
  select coalesce(sum(amount), 0) from public.a_invoices;
$$;

-- 穴5: RLS のテーブルの上に作った、postgres 所有で security_invoker のないビュー: RLS をすり抜けて読む
create or replace view public.a_customer_summary as select id, name from public.a_customers;

insert into public.a_customers (name) select 'サンプル顧客 ' || g from generate_series(1, 3) g where not exists (select 1 from public.a_customers);
insert into public.a_leads_import (email, phone, note) select 'lead' || g || '@example.com', '090-0000-000' || g, '展示会' from generate_series(1, 3) g where not exists (select 1 from public.a_leads_import);
insert into public.a_invoices (customer_id, amount) select g, 1000 * g from generate_series(1, 3) g where not exists (select 1 from public.a_invoices);
insert into public.a_contact_form (email, message) select 'visitor' || g || '@example.com', '折り返しお電話ください' from generate_series(1, 2) g where not exists (select 1 from public.a_contact_form);
select 'client A planted' as done;
