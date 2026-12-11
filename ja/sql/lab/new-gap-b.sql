-- 実験用のみ。修正のあとで、誰かが急ぎのエクスポート用テーブルを足し、また RLS を忘れる。
-- レポートの「前回から新しく出たもの」を見せるために使う。
create table if not exists public.b_csv_export (id bigint generated always as identity primary key, customer_email text, subject text);
insert into public.b_csv_export (customer_email, subject) select customer_email, subject from public.b_tickets where not exists (select 1 from public.b_csv_export);
select 'new gap planted' as done;
