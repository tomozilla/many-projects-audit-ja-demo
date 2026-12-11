# many-projects-audit-ja-demo

[English](README.md) | 日本語

**Supabaseの複数のプロジェクトで、「鍵のかけ忘れ」をまとめて探す**ための、小さな学習用デモです（架空の2人の開発会社。お客さんごとに1プロジェクト）。

- 使い捨てのプロジェクト2つに、よくあるかけ忘れを**仕込みます**：RLSのない表、中身が `true` だけのルール、ログインなしで呼べる `SECURITY DEFINER` 関数（1つはデータを書き換える）、RLSを飛び越えるビュー、RLSはオンでルールなしの表。
- **公開鍵だけで、外から**どう見えるか確かめます。
- Security Advisor（ダッシュボードと `supabase db advisors`）と、読み取りだけの短いチェックSQL `sql/audit.sql` で**探します**。`audit.sql` は、Advisorがわざと対象外にしているもの（`SELECT ... using (true)`）も出します。
- 名前の先頭で絞った**全プロジェクトにループ**でかけるか（`scripts/check-loop.sh`）、赤・黄・灰と直し方の例、前回からの増減が見られる**レポートのページ**を作ります（`scripts/audit-all.mjs` → `app/report.html`）。
- **直して**、もう一度確かめます（`sql/lab/fix-*.sql`）。

> **個人の学習記録で、非公式です。** どの会社の公式ツールでもありません。ダッシュボード、CLIの出力、料金、機能は変わります。内容はすべて2026-12-11に確かめたものです。

Qiitaの日本語の記事2本（手順編と、レポートのページの記事）のコードです。

画面の文字とコードのコメントは英語です。日本語のコメントと日本語の画面のコピーは [`ja/`](ja/) にあります。サンプルのデータはすべて架空です（メールは `@example.com`）。

## ファイル

| ファイル | 中身 |
|---|---|
| `sql/audit.sql` | 1プロジェクト分の点検。読み取りだけ（カタログを読む）。`public` スキーマを見ます（ほかに公開しているスキーマは先頭に足す）。列：`check`、`severity`、`object`、`detail`、`fix`（直し方の例。実行はしない） |
| `scripts/check-loop.sh` | `bash scripts/check-loop.sh <名前の先頭>`：一致するプロジェクトごとに、Security Advisorの結果と `audit.sql` の結果をターミナルに出す |
| `scripts/audit-all.mjs` | `node scripts/audit-all.mjs --prefix <名前の先頭>`（複数可）または `--all`：プロジェクトごとに同じ2つを読み、まとめて前回と比べる。`out/latest.json`・`out/previous.json`・`out/findings.csv`・`app/report.html` を書き出す |
| `app/report.template.html` | レポートのページのひな形（サーバーなし・鍵なし）。スクリプトがデータを入れて `app/report.html` を作る |
| `sql/lab/project-a.sql` | 検証専用。「お客さんA：営業アプリ」。かけ忘れ5つ（`a_*`） |
| `sql/lab/project-b.sql` | 検証専用。「お客さんB：問い合わせ窓口」。かけ忘れ3つ（`b_*`） |
| `sql/lab/fix-a.sql`、`sql/lab/fix-b.sql` | 検証専用。直すSQL。2回流しても大丈夫 |
| `sql/lab/new-gap-b.sql`、`sql/lab/fix-new-gap-b.sql` | 検証専用。直したあとに、RLSのない表を1つ足す（「前回から増えた」を見るため）と、その直し |
| `sql/lab/cleanup.sql` | 検証専用。検証用のファイルが作ったものを全部消す |
| `ja/` | 同じファイルの、日本語のコメント・日本語の画面版 |

## 必要なもの

- **自分が管理していて、点検してよいプロジェクト**。`sql/lab/` のファイルは使い捨てのプロジェクトでだけ流してください。私は1つの組織のProプロジェクト2つ（Micro）を使いました。下に書いた「漏えいしたパスワードの確認」以外は、Proでなくても動くはずです。
- Supabase CLI（`supabase login` 済み）、または `SUPABASE_ACCESS_TOKEN` に**自分の**個人アクセストークン。私はCLI 2.117.0を使いました。
- Node.js 18以上（標準の機能だけ）。
- 私の検証用プロジェクトには、`public` の新しい表・関数に自動でつく権限（`anon`・`authenticated`・`service_role`）がまだありました。ドキュメント（[Securing your API](https://supabase.com/docs/guides/api/securing-your-api)）によると、Supabaseはこの自動の権限をやめる方向に切り替えを進めています。切り替え済みのプロジェクトでは、`sql/lab/` のファイルは `grant` を足さないとそのままでは再現しないはずです（試していません）。

## 手順（手順編）

1. 使い捨てのプロジェクトの片方に `sql/lab/project-a.sql`、もう片方に `sql/lab/project-b.sql`（SQLエディタ、または `supabase db query --linked --project-ref <PROJECT_REF> -f <ファイル>`）。
2. 外から、公開鍵だけで：
   ```bash
   curl "https://<PROJECT_REF>.supabase.co/rest/v1/a_leads_import" -H "apikey: <PUBLISHABLE_KEY>"
   curl -X POST "https://<PROJECT_REF>.supabase.co/rest/v1/rpc/b_close_ticket" -H "apikey: <PUBLISHABLE_KEY>" -H "content-type: application/json" -d '{"ticket":1}'
   ```
3. ダッシュボード：各プロジェクトの **Advisors → Security Advisor**。
4. ターミナル：`bash scripts/check-loop.sh <名前の先頭>`。
5. 直す：`sql/lab/fix-a.sql`、`sql/lab/fix-b.sql`。そのあと手順2と4をもう一度。

CLIについて：`--project-ref` だけでは断られました（「`--linked` と一緒のときだけ」）。`--linked --project-ref <ref>` なら `supabase link` なしで動きました。CLIは実行した場所に小さな `supabase/.temp` フォルダを作るので、2つのスクリプトは一時フォルダの中でCLIを動かします。いまの[CLIリファレンス](https://supabase.com/docs/reference/cli/supabase-db-advisors)では、`--linked` / `--project-ref` は非推奨で `--remote=<ref>` を使うように書かれていて（v4で削除予定）、`db advisors` も将来廃止の予定とのことです。私は 2.117.0 でここに書いた形しか試していません。

## レポート（`app/`）

```bash
node scripts/audit-all.mjs --prefix <名前の先頭>
open app/report.html
```

- `--prefix` か `--all` がないと動きません。うっかり他のプロジェクトを点検しないためです。
- 一時停止中のプロジェクトは、問い合わせずに「skipped」と出します。
- 各項目に、Advisorも同じ対象を出しているかを書きます。`audit.sql` に行がない対象についてのAdvisorの指摘（Authの設定など）は「Advisor only」の列に入ります。すでに出ている対象についての別のAdvisorの指摘は、別の行としては出しません。
- 「New」と「前回から消えたもの」は、前回の `out/latest.json` と「プロジェクト＋チェック＋対象」で比べます。
- ページにはプロジェクト名・表や関数の名前・直し方の例が入りますが、プロジェクトの ref と鍵は入れていません。それでも「どこが開いているか」の一覧なので、**`out/` と `app/report.html` は外に出さないでください**（どちらも git の対象外にしてあります）。

私の2プロジェクトでの実行時間：1プロジェクト約6秒（Advisor 1回とSQL 1回）、1回の実行で約13秒。

## 分かったこと（2026-12-11）

- ダッシュボードのSecurity Advisorと `supabase db advisors` は、RLSのない表、ビュー、definer関数を出しました。**出さなかった**のは、問い合わせフォームの anon 向け `SELECT ... using (true)` と、「ログインした人ならだれでも全部の問い合わせを読める」ルールです。ダッシュボードの「RLS Policy Always True」は、`USING (true)` の `SELECT` はわざと対象外だと書いていて、出したのは `INSERT ... with check (true)` だけでした。このチェックはCLIの結果には出ませんでした。
- 公開鍵だけで、仕込んだ `b_close_ticket()` が問い合わせを「完了」にしました（204）。
- 私の検証用プロジェクト（自動の権限がまだあるもの）では、`public` の新しい関数には、`PUBLIC` の `EXECUTE` に**加えて** `anon`・`authenticated`・`service_role` への個別の実行権がありました。`revoke ... from public` だけでは anon はまだ呼べました。直し方は `from public, anon, authenticated`（必要な役割に grant し直す）。
- デフォルトの権限：ドキュメント「Securing your API」の `alter default privileges ... in schema public` 4行で、新しい**表**は anon から閉じましたが、新しい**関数**は anon もログインした人もまだ呼べました（スキーマごとの設定は全体の設定に足すもので、全体の初期値は `PUBLIC` に `EXECUTE` を与えるため）。私の試験で新しい関数が閉じたのは、`alter default privileges for role postgres revoke execute on functions from public;`（`in schema` なし。全スキーマに効く）と `alter default privileges for role postgres in schema public revoke execute on functions from anon, authenticated;` の組み合わせです。試したあと元に戻しました。
- 以前の別の検証の残り物の関数が、点検で見つかりました（`drop schema ... cascade` では、そのスキーマを読む `public` のSQL関数は消えませんでした）。
- 直したあと、担当者でない人が古い `returns void` の完了関数を呼ぶと、何も変わらないのに204が返りました（RLSで止められた更新はエラーではなく「0件」）。`fix-b.sql` では、完了にした件数を返すようにしています。
- 2つ目のプロジェクトでは、パスワードありのデモユーザーを作ったあとから、Advisorが `auth_leaked_password_protection` を出すようになりました（それまでの実行では出ていません。理由は確かめていません）。**Authentication → Sign In / Providers → Email → Prevent use of leaked passwords**（Proプラン以上）をオンにすると消えました。

## 確かめたこと

2026-12-11 07:16〜07:18 UTC に、このリポジトリのファイルで、きれいなコピーからゼロからやり直しました：両方のプロジェクトで `cleanup.sql`、`project-a.sql` / `project-b.sql`、`check-loop.sh`（出力は記事のとおり）、`audit-all.mjs` の1回目（A：赤4・灰2、B：赤2・黄1）、公開鍵だけの確認（3件・2件・3件、definer関数は6000、完了関数は204）、`fix-a.sql`、`fix-b.sql` を2回、`new-gap-b.sql`、2回目（消えた8件、新しい赤1件 `b_csv_export`）、`fix-new-gap-b.sql`、3回目（意図どおりの灰2件だけ）。直したあと：公開鍵だけの確認はすべて0件か `permission denied`。ログインした会員は `a_monthly_total()` で `permission denied`。担当者でない人は問い合わせ0件、完了0件。担当者は3件読めて、完了1件、もう一度で0件。問い合わせフォームは正しい送信を受け付け（201）、空のメッセージと `@` のないアドレスは断りました（RLS）。一時停止中のプロジェクトは飛ばし、`--prefix` なしは断りました。 `ja/` の日本語版（`audit-all.mjs`、`check-loop.sh`、`audit.sql`、レポートのページ）も、直したあとの同じ2プロジェクトに、読み取りだけで1回実行しました。

## 費用

2026-12-11のSupabaseの料金ページとドキュメントより。使う前にもう一度確かめてください。

- 点検そのもの（CLI／Management API経由のプロジェクト一覧、Advisor、読み取りのSQL）：**呼び出しごとの料金は見当たりませんでした**。回数の制限はあります（数は調べていませんし、当たってもいません）。
- お金がかかるのはプロジェクトです：Proプランは組織あたり月$25から（月$10分の計算資源の割引を含む）、Microの計算資源は1時間あたり約$0.01344（月およそ$10）。2つ目の使い捨てプロジェクトは数時間で削除しました：計算上は数セント（実測ではありません）。
- 漏えいしたパスワードの確認はProプラン以上で使えます。追加の料金の記載はありませんでした。

## セキュリティの注意

- **CLIのログイン・アクセストークンは、あなたの組織の全プロジェクトに届きます。** コミットしない、共有のPCに置きっぱなしにしない。CIではCIのシークレットに入れる。ドキュメントによると、組織のMFA必須化は個人のアクセストークンには効きません。
- `audit.sql` は読むだけです。`fix` 列は例なので、読んでから流してください。意図どおりの「指摘」もあります（公開のデータの公開読み取り、社内だけが見る表など）。1件ずつ判断してください。
- `audit.sql` が見るのは `public` スキーマの、表・ルール・`SECURITY DEFINER` 関数・ビューだけです。Storageのルール、Edge Functions、Authの設定（Advisorが一部を見ます）、ほかの公開スキーマ（足さない限り）は見ません。
- 全体の `alter default privileges ... revoke execute on functions from public` は全スキーマに効きます。別のスキーマに置いた、RLSのルールから呼ぶ補助の関数には、`grant execute` が必要になるはずです（試していません）。
- `out/` と `app/report.html` は外に出さない。

## 確かめていないこと

- 3つ以上のプロジェクト、回数制限、定期実行（cron／CI）。
- ほかの公開スキーマ、Branchingのプロジェクト、無料プラン。
- 漏えいしたパスワードの指摘が、デモユーザーを作ったあとにだけ出た理由。

## 片付け

1. 各検証用プロジェクトで `sql/lab/cleanup.sql`。
2. デモ用のユーザーを削除（**Authentication → Users**）。
3. 使い捨てのプロジェクトを削除（**Project Settings → General → Delete project**）。
4. デフォルトの権限を試した場合は、元に戻して `pg_default_acl` で確かめる。
5. 終わったら `out/` と `app/report.html` を消す。

## ライセンス

MIT（[LICENSE](LICENSE) を参照）。
