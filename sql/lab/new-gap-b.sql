-- LAB ONLY. After the fixes, someone adds a quick export table and forgets RLS again.
-- Used to show "new since the last run" in the report.
create table if not exists public.b_csv_export (id bigint generated always as identity primary key, customer_email text, subject text);
insert into public.b_csv_export (customer_email, subject) select customer_email, subject from public.b_tickets where not exists (select 1 from public.b_csv_export);
select 'new gap planted' as done;
