-- LAB ONLY. Close the forgotten locks of "Client A" (project-a.sql).
-- gap 1: switch RLS on. No policy = nothing through the API; the import is read in the SQL editor only.
alter table public.a_leads_import enable row level security;

-- gap 3: visitors may still send the form, but nobody reads it through the API any more.
drop policy if exists "anyone can read" on public.a_contact_form;
-- and the insert policy checks something instead of "true"
drop policy if exists "anyone can send" on public.a_contact_form;
create policy "anyone can send" on public.a_contact_form for insert to anon
  with check (char_length(message) between 1 and 2000 and email like '%_@_%');

-- gap 4: "revoke ... from public" alone is NOT enough: anon and authenticated have their own grants.
revoke execute on function public.a_monthly_total() from public, anon, authenticated;

-- gap 5: the view now reads with the caller's rights, so the RLS of a_customers applies.
alter view public.a_customer_summary set (security_invoker = true);

-- gap 2 (a_invoices, RLS on, no policy) stays on purpose: only the back office reads it.
select 'client A fixed' as done;
