-- 実験用のみ。「Client A」（project-a.sql）の鍵のかけ忘れを閉じる。
-- 穴1: RLS をオンにする。ポリシーなし = API からは何も読めない。インポート分は SQL エディタでだけ読む。
alter table public.a_leads_import enable row level security;

-- 穴3: 訪問者はこれまでどおりフォームを送れるが、API から読める人はもういない。
drop policy if exists "anyone can read" on public.a_contact_form;
-- insert のポリシーも "true" ではなく中身を確かめる
drop policy if exists "anyone can send" on public.a_contact_form;
create policy "anyone can send" on public.a_contact_form for insert to anon
  with check (char_length(message) between 1 and 2000 and email like '%_@_%');

-- 穴4: "revoke ... from public" だけでは足りない: anon と authenticated にはそれぞれ専用の権限が付いている。
revoke execute on function public.a_monthly_total() from public, anon, authenticated;

-- 穴5: ビューが呼び出した人の権限で読むようになり、a_customers の RLS が効く。
alter view public.a_customer_summary set (security_invoker = true);

-- 穴2（a_invoices、RLS オン・ポリシーなし）はわざと残す: 読むのはバックオフィスだけ。
select 'client A fixed' as done;
