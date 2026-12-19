-- Nuddle+ — schema thật đã chạy trên project Supabase "ThongFamliy's Project".
-- Dùng tiền tố nuddle_ để không đụng bảng profiles / user_roles có sẵn của ứng dụng khác.
-- File này để sao lưu hoặc dựng lại trên project khác:
-- Supabase Dashboard → SQL Editor → New query → dán → Run.

-- --------------------------------------------------------- nuddle_profiles
create table if not exists public.nuddle_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null,
  avatar_color text not null default 'av-a',
  avatar_url text,
  created_at timestamptz not null default now()
);
alter table public.nuddle_profiles enable row level security;

-- ------------------------------------------------------------ nuddle_posts
create table if not exists public.nuddle_posts (
  id bigint generated always as identity primary key,
  author_id uuid not null references public.nuddle_profiles(id) on delete cascade,
  community text not null default 'Nuddle+',
  body text not null default '' check (char_length(body) <= 2000),
  image_url text,
  created_at timestamptz not null default now()
);
alter table public.nuddle_posts enable row level security;

-- ------------------------------------------------------------ nuddle_likes
create table if not exists public.nuddle_likes (
  post_id bigint not null references public.nuddle_posts(id) on delete cascade,
  user_id uuid not null references public.nuddle_profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);
alter table public.nuddle_likes enable row level security;

-- --------------------------------------------------------- nuddle_comments
create table if not exists public.nuddle_comments (
  id bigint generated always as identity primary key,
  post_id bigint not null references public.nuddle_posts(id) on delete cascade,
  author_id uuid not null references public.nuddle_profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 1000),
  created_at timestamptz not null default now()
);
alter table public.nuddle_comments enable row level security;

create index if not exists nuddle_posts_created_at_idx on public.nuddle_posts (created_at desc);
create index if not exists nuddle_likes_post_id_idx on public.nuddle_likes (post_id);
create index if not exists nuddle_comments_post_id_idx on public.nuddle_comments (post_id);

-- ---------------------------------------------------------------- policies
-- Ai cũng đọc được; chỉ ghi/sửa/xoá dữ liệu của chính mình.

drop policy if exists "nuddle_profiles_read" on public.nuddle_profiles;
create policy "nuddle_profiles_read" on public.nuddle_profiles for select using (true);
drop policy if exists "nuddle_profiles_insert_own" on public.nuddle_profiles;
create policy "nuddle_profiles_insert_own" on public.nuddle_profiles for insert with check (auth.uid() = id);
drop policy if exists "nuddle_profiles_update_own" on public.nuddle_profiles;
create policy "nuddle_profiles_update_own" on public.nuddle_profiles for update using (auth.uid() = id) with check (auth.uid() = id);

drop policy if exists "nuddle_posts_read" on public.nuddle_posts;
create policy "nuddle_posts_read" on public.nuddle_posts for select using (true);
drop policy if exists "nuddle_posts_insert_own" on public.nuddle_posts;
create policy "nuddle_posts_insert_own" on public.nuddle_posts for insert with check (auth.uid() = author_id);
drop policy if exists "nuddle_posts_delete_own" on public.nuddle_posts;
create policy "nuddle_posts_delete_own" on public.nuddle_posts for delete using (auth.uid() = author_id);

drop policy if exists "nuddle_likes_read" on public.nuddle_likes;
create policy "nuddle_likes_read" on public.nuddle_likes for select using (true);
drop policy if exists "nuddle_likes_insert_own" on public.nuddle_likes;
create policy "nuddle_likes_insert_own" on public.nuddle_likes for insert with check (auth.uid() = user_id);
drop policy if exists "nuddle_likes_delete_own" on public.nuddle_likes;
create policy "nuddle_likes_delete_own" on public.nuddle_likes for delete using (auth.uid() = user_id);

drop policy if exists "nuddle_comments_read" on public.nuddle_comments;
create policy "nuddle_comments_read" on public.nuddle_comments for select using (true);
drop policy if exists "nuddle_comments_insert_own" on public.nuddle_comments;
create policy "nuddle_comments_insert_own" on public.nuddle_comments for insert with check (auth.uid() = author_id);
drop policy if exists "nuddle_comments_delete_own" on public.nuddle_comments;
create policy "nuddle_comments_delete_own" on public.nuddle_comments for delete using (auth.uid() = author_id);

-- --------------------------------------------------------------- quyền API
grant select, insert, update, delete on public.nuddle_profiles to anon, authenticated;
grant select, insert, update, delete on public.nuddle_posts to anon, authenticated;
grant select, insert, update, delete on public.nuddle_likes to anon, authenticated;
grant select, insert, update, delete on public.nuddle_comments to anon, authenticated;
grant usage, select on all sequences in schema public to anon, authenticated;

-- ------------------------------------------------------- kho ảnh (Storage)
-- Bucket công khai để đọc ảnh, nhưng chỉ chủ tài khoản mới tải lên/xoá được,
-- và mỗi người chỉ ghi được trong thư mục mang id của chính mình.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('nuddle-media', 'nuddle-media', true, 5242880,
        array['image/jpeg','image/png','image/webp','image/gif'])
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "nuddle_media_read" on storage.objects;
create policy "nuddle_media_read" on storage.objects for select
  using (bucket_id = 'nuddle-media');

drop policy if exists "nuddle_media_insert_own" on storage.objects;
create policy "nuddle_media_insert_own" on storage.objects for insert to authenticated
  with check (bucket_id = 'nuddle-media' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "nuddle_media_update_own" on storage.objects;
create policy "nuddle_media_update_own" on storage.objects for update to authenticated
  using (bucket_id = 'nuddle-media' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "nuddle_media_delete_own" on storage.objects;
create policy "nuddle_media_delete_own" on storage.objects for delete to authenticated
  using (bucket_id = 'nuddle-media' and (storage.foldername(name))[1] = auth.uid()::text);

-- ------------------------------------------------------------- Circles
-- Mỗi người có các vòng tròn riêng; chỉ chủ tài khoản đọc/ghi được.

create table if not exists public.nuddle_circles (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.nuddle_profiles(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 60),
  created_at timestamptz not null default now()
);

create table if not exists public.nuddle_circle_members (
  circle_id uuid not null references public.nuddle_circles(id) on delete cascade,
  member_id uuid not null references public.nuddle_profiles(id) on delete cascade,
  added_at timestamptz not null default now(),
  primary key (circle_id, member_id)
);

alter table public.nuddle_circles enable row level security;
alter table public.nuddle_circle_members enable row level security;

drop policy if exists "nuddle_circles_owner_all" on public.nuddle_circles;
create policy "nuddle_circles_owner_all" on public.nuddle_circles
  for all using (auth.uid() = owner_id) with check (auth.uid() = owner_id);

drop policy if exists "nuddle_circle_members_owner_all" on public.nuddle_circle_members;
create policy "nuddle_circle_members_owner_all" on public.nuddle_circle_members
  for all
  using (exists (select 1 from public.nuddle_circles c where c.id = nuddle_circle_members.circle_id and c.owner_id = auth.uid()))
  with check (exists (select 1 from public.nuddle_circles c where c.id = nuddle_circle_members.circle_id and c.owner_id = auth.uid()));

grant select, insert, update, delete on public.nuddle_circles to anon, authenticated;
grant select, insert, update, delete on public.nuddle_circle_members to anon, authenticated;

-- --------------------------------------------------------------- SolBank
-- Ngân hàng phi tập trung SolBank (https://github.com/ThongFamliy/solbank) đồng bộ vào DB Nuddle+.
-- Trang web chỉ ĐỌC các bảng này. Chỉ script solbank-bridge.mjs (dùng service_role key) được ghi.

create table if not exists public.nuddle_solbank_wallets (
  wallet_address text primary key,
  user_id uuid unique references public.nuddle_profiles(id) on delete set null,
  label text not null,
  role text not null default 'member' check (role in ('pool_admin', 'demo', 'member')),
  lamports bigint not null default 0,
  synced_at timestamptz not null default now()
);

create table if not exists public.nuddle_solbank_pools (
  address text primary key,
  name text not null,
  admin_wallet text references public.nuddle_solbank_wallets(wallet_address),
  liquidity_lamports bigint not null default 0,
  total_borrows_lamports bigint not null default 0,
  total_value_lamports bigint not null default 0,
  total_shares bigint not null default 0,
  total_collateral_lamports bigint not null default 0,
  borrow_rate_bps integer not null default 0,
  period_slots bigint not null default 0,
  collateral_ratio_bps integer not null default 0,
  liquidation_bonus_bps integer not null default 0,
  borrow_index numeric not null default 1,
  utilization numeric not null default 0,
  share_price numeric not null default 1,
  synced_at timestamptz not null default now()
);

create table if not exists public.nuddle_solbank_accounts (
  address text primary key,
  pool_address text not null references public.nuddle_solbank_pools(address) on delete cascade,
  owner_wallet text not null references public.nuddle_solbank_wallets(wallet_address) on delete cascade,
  shares bigint not null default 0,
  deposit_value_lamports bigint not null default 0,
  collateral_lamports bigint not null default 0,
  debt_lamports bigint not null default 0,
  available_to_borrow_lamports bigint not null default 0,
  healthy boolean not null default true,
  synced_at timestamptz not null default now()
);

create table if not exists public.nuddle_solbank_tx (
  signature text primary key,
  action text not null,
  wallet_address text references public.nuddle_solbank_wallets(wallet_address),
  pool_address text references public.nuddle_solbank_pools(address),
  account_address text references public.nuddle_solbank_accounts(address),
  amount_lamports bigint,
  slot bigint,
  status text not null default 'finalized',
  error text,
  created_at timestamptz not null default now()
);

create table if not exists public.nuddle_solbank_nodes (
  identity text primary key,
  stake bigint not null default 0,
  gossip text,
  rpc text,
  last_vote_slot bigint,
  synced_at timestamptz not null default now()
);

create table if not exists public.nuddle_solbank_network (
  id integer primary key default 1 check (id = 1),
  healthy boolean not null default false,
  version text,
  sha256_backend text,
  genesis_hash text,
  head_slot bigint,
  finalized_slot bigint,
  clock_slot bigint,
  transaction_count bigint,
  validator_count integer,
  genesis_time_ms bigint,
  slot_ms integer,
  synced_at timestamptz not null default now()
);

create index if not exists nuddle_solbank_tx_created_at_idx on public.nuddle_solbank_tx (created_at desc);
create index if not exists nuddle_solbank_tx_wallet_idx on public.nuddle_solbank_tx (wallet_address);
create index if not exists nuddle_solbank_accounts_owner_idx on public.nuddle_solbank_accounts (owner_wallet);
create index if not exists nuddle_solbank_accounts_pool_idx on public.nuddle_solbank_accounts (pool_address);

alter table public.nuddle_solbank_wallets enable row level security;
alter table public.nuddle_solbank_pools enable row level security;
alter table public.nuddle_solbank_accounts enable row level security;
alter table public.nuddle_solbank_tx enable row level security;
alter table public.nuddle_solbank_nodes enable row level security;
alter table public.nuddle_solbank_network enable row level security;

drop policy if exists "nuddle_solbank_wallets_read" on public.nuddle_solbank_wallets;
create policy "nuddle_solbank_wallets_read" on public.nuddle_solbank_wallets for select using (true);
drop policy if exists "nuddle_solbank_pools_read" on public.nuddle_solbank_pools;
create policy "nuddle_solbank_pools_read" on public.nuddle_solbank_pools for select using (true);
drop policy if exists "nuddle_solbank_accounts_read" on public.nuddle_solbank_accounts;
create policy "nuddle_solbank_accounts_read" on public.nuddle_solbank_accounts for select using (true);
drop policy if exists "nuddle_solbank_tx_read" on public.nuddle_solbank_tx;
create policy "nuddle_solbank_tx_read" on public.nuddle_solbank_tx for select using (true);
drop policy if exists "nuddle_solbank_nodes_read" on public.nuddle_solbank_nodes;
create policy "nuddle_solbank_nodes_read" on public.nuddle_solbank_nodes for select using (true);
drop policy if exists "nuddle_solbank_network_read" on public.nuddle_solbank_network;
create policy "nuddle_solbank_network_read" on public.nuddle_solbank_network for select using (true);

-- Chặn ghi từ trình duyệt (anon / authenticated). Chỉ service_role được ghi.
revoke insert, update, delete, truncate on public.nuddle_solbank_wallets from anon, authenticated;
revoke insert, update, delete, truncate on public.nuddle_solbank_pools from anon, authenticated;
revoke insert, update, delete, truncate on public.nuddle_solbank_accounts from anon, authenticated;
revoke insert, update, delete, truncate on public.nuddle_solbank_tx from anon, authenticated;
revoke insert, update, delete, truncate on public.nuddle_solbank_nodes from anon, authenticated;
revoke insert, update, delete, truncate on public.nuddle_solbank_network from anon, authenticated;

grant select on public.nuddle_solbank_wallets to anon, authenticated;
grant select on public.nuddle_solbank_pools to anon, authenticated;
grant select on public.nuddle_solbank_accounts to anon, authenticated;
grant select on public.nuddle_solbank_tx to anon, authenticated;
grant select on public.nuddle_solbank_nodes to anon, authenticated;
grant select on public.nuddle_solbank_network to anon, authenticated;
grant select, insert, update, delete on public.nuddle_solbank_wallets to service_role;
grant select, insert, update, delete on public.nuddle_solbank_pools to service_role;
grant select, insert, update, delete on public.nuddle_solbank_accounts to service_role;
grant select, insert, update, delete on public.nuddle_solbank_tx to service_role;
grant select, insert, update, delete on public.nuddle_solbank_nodes to service_role;
grant select, insert, update, delete on public.nuddle_solbank_network to service_role;
