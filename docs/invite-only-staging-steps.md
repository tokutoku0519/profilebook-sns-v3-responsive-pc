# 招待制の登録：検証用（miri-staging）での確認手順（案）

**この手順の実行には、オーナーの承認が必要（0004 の適用・フックの登録・設定の変更）。本番では行わない。**

## 0. 事前の確認（読み取りだけ）

1. `/api/env-check` が `markerCheck: staging`・`dataAccess: allowed`
2. 下の SQL で、0004 の表・関数がまだないこと、登録時のトリガーが本番と同じ定義であることを確認

```sql
-- 【読み取りだけ】0004 を入れる前の状態
select 'signup_settings の表' as item, (to_regclass('public.signup_settings') is not null)::text as value, 'false（まだない）' as expected
union all select '登録時の確定トリガー', exists (select 1 from pg_trigger where tgname = 'miri_enforce_signup')::text, 'false（まだない）'
union all select 'handle_new_user がメールアドレスから名前を作る（本番と同じ）',
  (pg_get_functiondef('public.handle_new_user()'::regprocedure) like '%split_part(new.email%')::text, 'true'
union all select 'アカウントの数', (select count(*) from auth.users)::text, '4';
```

## 1. 0004 の適用（承認後）
- `supabase/migrations/0004_invitations.sql` の全文を SQL Editor で Run → 「Success. No rows returned」
- この時点から、検証用では招待なしの新規登録ができなくなる（ダッシュボードの「Add user」も招待が必要）

## 2. フックの登録（承認後）
- Authentication → Auth Hooks → Add hook → **Before User Created** → 種類 **Postgres**、スキーマ `public`、関数 `hook_before_user_created` → 保存・有効化

## 3. 検証用だけの設定
- テスト用のメール（@example.com）は受信できないため、次のどちらか：
  - Authentication → Providers（または Sign In / Up）→ Email → **Confirm email をオフ**（検証用だけ）
  - オンのまま、登録後にダッシュボードの Users でそのアカウントを確認済みにする

## 4. 招待の発行（SQL Editor）
```sql
select * from public.issue_invitation('miri-test-erin@example.com', 14, 'staging test');
```
- 表示された `code` を控える（1 回だけ表示。DB にはハッシュだけ）
- 招待リンク：`<プレビューの URL>/invite?code=<コード>`

## 5. 確認すること

| # | 操作 | 期待 |
|---|---|---|
| T1 | プレビューのトップ・`/login` | 「アカウントを作成する」がなく、招待ページへの案内だけ |
| T2 | 招待リンクから、erin のメール＋パスワード＋同意で登録 | 登録でき、`/setup` → 同意の欄なし（登録時に記録済み）→ ID・表示名 → アプリ |
| T3 | 同じ招待リンクで、もう一度別のブラウザから登録 | 「招待コードを確認できませんでした…」 |
| T4 | 招待なしで、別のメール（例：miri-test-frank@example.com）を招待ページに入れて登録 | 同じメッセージで拒否 |
| T5 | 招待されていないメールを、ブラウザの開発者ツールから Supabase の登録 API に直接送る（手順は別途） | 拒否 |
| T6 | 既存の 4 アカウント（alice〜dave）でログイン | 今までどおり |
| T7 | 47 項目の確認・行数・`inspect_access_anomalies.sql` | 変わらない（アカウントが 1 つ増えるだけ） |
| T8 | 読み取りだけの確認：erin のアカウントの記録に招待コードがない、使用記録・同意の記録が 1 件ずつ、表示名が「なまえ未設定」→ /setup で決めた名前 | すべて期待どおり |
| T9 | Supabase の Logs（Auth・Postgres）で、控えた招待コードを検索 | 見つからない（平文が記録に残らない） |

## 6. 終わったら
- 招待制のまま残す（回帰テスト用）。招待制をやめる確認をするときだけ `update public.signup_settings set mode = 'open';`（すぐ `invite` に戻す）
- 取り消し：先にフックを外す → `0004_invitations_rollback.sql`
