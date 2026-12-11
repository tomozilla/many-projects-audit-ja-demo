-- 実験用のみ。new-gap-b.sql が足した穴を閉じる: RLS をオン、担当者だけ（fix-b.sql の b_is_agent() を使う）。
alter table public.b_csv_export enable row level security;
drop policy if exists "agents read export" on public.b_csv_export;
create policy "agents read export" on public.b_csv_export for select to authenticated using ((select public.b_is_agent()));
select 'new gap fixed' as done;
