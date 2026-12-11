-- LAB ONLY. "Client A: sales app" with five forgotten locks planted on purpose.
-- Run in a throwaway project. Every object starts with a_ so cleanup is easy.
create table if not exists public.a_customers (id bigint generated always as identity primary key, owner uuid, name text not null);
alter table public.a_customers enable row level security;
drop policy if exists "owners read their customers" on public.a_customers;
create policy "owners read their customers" on public.a_customers for select to authenticated using (owner = (select auth.uid()));

-- gap 1: a table for a one-off import, RLS never switched on
create table if not exists public.a_leads_import (id bigint generated always as identity primary key, email text, phone text, note text);

-- gap 2: RLS on, but no policy (nobody can read it through the API: maybe intended, maybe forgotten)
create table if not exists public.a_invoices (id bigint generated always as identity primary key, customer_id bigint, amount int);
alter table public.a_invoices enable row level security;

-- gap 3: a contact form that anyone may write (fine) AND anyone may read (not fine)
create table if not exists public.a_contact_form (id bigint generated always as identity primary key, email text, message text, created_at timestamptz default now());
alter table public.a_contact_form enable row level security;
drop policy if exists "anyone can send" on public.a_contact_form;
drop policy if exists "anyone can read" on public.a_contact_form;
create policy "anyone can send" on public.a_contact_form for insert to anon with check (true);
create policy "anyone can read" on public.a_contact_form for select to anon using (true);

-- gap 4: a SECURITY DEFINER function in public (on projects that still have the automatic grants, a new function is granted to PUBLIC, anon and authenticated)
create or replace function public.a_monthly_total() returns bigint language sql security definer set search_path = '' as $$
  select coalesce(sum(amount), 0) from public.a_invoices;
$$;

-- gap 5: a view over the RLS table, owned by postgres, without security_invoker: it reads past RLS
create or replace view public.a_customer_summary as select id, name from public.a_customers;

insert into public.a_customers (name) select 'Sample customer ' || g from generate_series(1, 3) g where not exists (select 1 from public.a_customers);
insert into public.a_leads_import (email, phone, note) select 'lead' || g || '@example.com', '090-0000-000' || g, 'trade fair' from generate_series(1, 3) g where not exists (select 1 from public.a_leads_import);
insert into public.a_invoices (customer_id, amount) select g, 1000 * g from generate_series(1, 3) g where not exists (select 1 from public.a_invoices);
insert into public.a_contact_form (email, message) select 'visitor' || g || '@example.com', 'Please call me back' from generate_series(1, 2) g where not exists (select 1 from public.a_contact_form);
select 'client A planted' as done;
