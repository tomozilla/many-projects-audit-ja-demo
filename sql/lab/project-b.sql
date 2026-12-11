-- LAB ONLY. "Client B: support desk" with different forgotten locks planted on purpose.
create table if not exists public.b_agents (id uuid primary key, name text not null);
alter table public.b_agents enable row level security;
drop policy if exists "agents read themselves" on public.b_agents;
create policy "agents read themselves" on public.b_agents for select to authenticated using (id = (select auth.uid()));

-- gap 1: every signed-in user reads every ticket (an "authenticated = trusted" policy)
create table if not exists public.b_tickets (id bigint generated always as identity primary key, customer_email text, subject text, status text default 'open');
alter table public.b_tickets enable row level security;
drop policy if exists "signed-in users read tickets" on public.b_tickets;
create policy "signed-in users read tickets" on public.b_tickets for select to authenticated using (true);

-- gap 2: internal notes, RLS never switched on
create table if not exists public.b_staff_notes (id bigint generated always as identity primary key, ticket_id bigint, note text);

-- gap 3: a SECURITY DEFINER function that changes data, callable by anyone with the publishable key
create or replace function public.b_close_ticket(ticket bigint) returns void language sql security definer set search_path = '' as $$
  update public.b_tickets set status = 'closed' where id = ticket;
$$;

insert into public.b_tickets (customer_email, subject) select 'customer' || g || '@example.com', 'Cannot log in' from generate_series(1, 3) g where not exists (select 1 from public.b_tickets);
insert into public.b_staff_notes (ticket_id, note) select g, 'Called back, waiting for a screenshot' from generate_series(1, 2) g where not exists (select 1 from public.b_staff_notes);
select 'client B planted' as done;
