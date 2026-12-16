-- ============================================================================
-- 同期サーバー（Supabase）の一時停止を防ぐための「本物のクエリ」用の箱と関数
--
-- Supabase 無料枠は「1週間ぶんの利用者のデータベース操作（user queries）」が少ないと
-- プロジェクトを一時停止する（公式ドキュメント: free-project-pausing）。
-- これまでの keepalive は anon で6アプリのテーブルを読みに行き、権限で断られる
-- （42501 permission denied）のを「届いた」と見なしていたが、クエリとしては失敗なので
-- 活動に数えられず、2026-12-15 に一時停止された。
--
-- そこで anon からはこの関数だけを呼べるようにし、専用の1行テーブルを更新して
-- 成功するクエリを毎日1回起こす。6アプリのデータには一切触れない。
--
-- Supabase ダッシュボード → SQL Editor に貼って実行する。何度実行しても壊れない。
-- ============================================================================

-- ── 1) 1行だけの記録用テーブル（id は常に 1） ──
create table if not exists public.keepalive_pings (
  id         int primary key default 1 check (id = 1),
  pinged_at  timestamptz not null default now(),
  count      bigint not null default 0
);

-- 直接は誰も触れない（関数の中からだけ書く）
alter table public.keepalive_pings enable row level security;
revoke all on public.keepalive_pings from anon;
revoke all on public.keepalive_pings from authenticated;

-- ── 2) 1行を書き換えて、その時刻を返す関数 ──
-- security definer で所有者の権限で動くので、anon にテーブルの権限は要らない。
-- search_path を空にして、名前はすべて public. 付きで書く。
create or replace function public.keepalive_ping()
returns timestamptz
language sql
security definer
set search_path = ''
as $$
  insert into public.keepalive_pings (id, pinged_at, count)
  values (1, now(), 1)
  on conflict (id) do update
    set pinged_at = excluded.pinged_at,
        count     = public.keepalive_pings.count + 1
  returning pinged_at;
$$;

-- 呼べるのは anon（publishable key）だけ
revoke all on function public.keepalive_ping() from public;
revoke all on function public.keepalive_ping() from anon;
revoke all on function public.keepalive_ping() from authenticated;
grant execute on function public.keepalive_ping() to anon;
