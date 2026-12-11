-- LAB ONLY. Remove everything project-a.sql / project-b.sql / the fix files created. Run in each lab project.
drop view if exists public.a_customer_summary;
drop function if exists public.a_monthly_total();
drop table if exists public.a_customers, public.a_leads_import, public.a_invoices, public.a_contact_form;
drop function if exists public.b_close_ticket(bigint);
drop table if exists public.b_tickets, public.b_staff_notes, public.b_csv_export;
drop function if exists public.b_is_agent();
drop table if exists public.b_agents;
select 'lab objects removed' as done;
