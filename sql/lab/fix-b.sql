-- LAB ONLY. Close the forgotten locks of "Client B" (project-b.sql).
-- "Is the signed-in user one of our agents?" in one place. SECURITY INVOKER is enough: the policy
-- "agents read themselves" on b_agents already lets each agent see their own row.
create or replace function public.b_is_agent() returns boolean language sql stable security invoker set search_path = '' as $$
  select exists (select 1 from public.b_agents where id = (select auth.uid()));
$$;
revoke execute on function public.b_is_agent() from public, anon;

-- gap 1: only agents read tickets (was: every signed-in user)
drop policy if exists "signed-in users read tickets" on public.b_tickets;
drop policy if exists "agents read tickets" on public.b_tickets;
create policy "agents read tickets" on public.b_tickets for select to authenticated using ((select public.b_is_agent()));
drop policy if exists "agents update tickets" on public.b_tickets;
create policy "agents update tickets" on public.b_tickets for update to authenticated
  using ((select public.b_is_agent())) with check ((select public.b_is_agent()));

-- gap 2: RLS on, agents only
alter table public.b_staff_notes enable row level security;
drop policy if exists "agents read notes" on public.b_staff_notes;
create policy "agents read notes" on public.b_staff_notes for select to authenticated using ((select public.b_is_agent()));

-- gap 3: the function runs with the caller's rights now (so the policies above apply) and anon may not call it.
-- It also returns how many tickets it closed: with RLS a refused update is not an error, it just changes 0 rows
-- (the old "returns void" answered 204 either way). A new return type needs drop + create.
drop function if exists public.b_close_ticket(bigint);
create function public.b_close_ticket(ticket bigint) returns integer language sql security invoker set search_path = '' as $$
  with closed as (update public.b_tickets set status = 'closed' where id = ticket and status <> 'closed' returning 1)
  select count(*)::int from closed;
$$;
revoke execute on function public.b_close_ticket(bigint) from public, anon;
select 'client B fixed' as done;
