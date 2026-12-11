-- LAB ONLY. Close the gap that new-gap-b.sql added: RLS on, agents only (uses b_is_agent() from fix-b.sql).
alter table public.b_csv_export enable row level security;
drop policy if exists "agents read export" on public.b_csv_export;
create policy "agents read export" on public.b_csv_export for select to authenticated using ((select public.b_is_agent()));
select 'new gap fixed' as done;
