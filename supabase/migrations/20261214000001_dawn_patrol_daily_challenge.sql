-- Dawn Patrol — Daily Wave Challenge, Weekly Median, Monthly Top-2 & Prize Schema
-- Follows Supabase & Postgres 17 best practices:
--   * bigint identity PKs, text/timestamptz/numeric types, indexed FKs
--   * RLS enabled on all public tables using (select auth.uid()) and explicit TO roles
--   * security_invoker = true on all views
--   * Hard DB constraints for max 3 attempts/day (1 free, max 1 rewarded ad, retry tokens)

create schema if not exists private;

-- 1. Player Profiles
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default 'Surfer' check (char_length(display_name) between 1 and 32),
  equipped_outfit text not null default 'DAWN_PATROL_WETSUIT'
    check (equipped_outfit in ('DAWN_PATROL_WETSUIT', 'TROPICAL_BOARDSHORTS', 'PRO_CONTEST_JERSEY')),
  equipped_crown text,
  retry_tokens integer not null default 0 check (retry_tokens >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

create policy "profiles_select_public"
  on public.profiles for select
  to anon, authenticated
  using (true);

create policy "profiles_insert_own"
  on public.profiles for insert
  to authenticated
  with check ((select auth.uid()) = id);

create policy "profiles_update_own"
  on public.profiles for update
  to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

-- 2. Daily Wave Challenges (1 deterministic wave + rotating surf area per UTC day)
create table public.daily_challenges (
  challenge_date date primary key,
  swell_seed integer not null,
  spot_id text not null check (spot_id in ('DAWN_REEF', 'EMERALD_POINT', 'SUNSET_SLAB')),
  title text not null,
  created_at timestamptz not null default now()
);

alter table public.daily_challenges enable row level security;

create policy "daily_challenges_select_all"
  on public.daily_challenges for select
  to anon, authenticated
  using (true);

-- 3. Daily Attempts (Hard DB cap: max 3 tries/day; max 1 free + max 1 rewarded_ad + retry_tokens)
create table public.daily_attempts (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  challenge_date date not null references public.daily_challenges(challenge_date) on delete cascade,
  attempt_number smallint not null check (attempt_number between 1 and 3),
  attempt_source text not null check (attempt_source in ('free', 'rewarded_ad', 'retry_token')),
  score integer not null check (score >= 0 and score <= 500000),
  heat_total numeric(5,2) not null default 0.00 check (heat_total >= 0 and heat_total <= 20.00),
  ghost_b64 text check (ghost_b64 is null or octet_length(ghost_b64) <= 32768),
  created_at timestamptz not null default now(),
  unique (user_id, challenge_date, attempt_number)
);

-- Explicit FK & composite indexes for leaderboard queries and cascade safety
create index daily_attempts_user_id_idx on public.daily_attempts (user_id);
create index daily_attempts_challenge_date_score_idx on public.daily_attempts (challenge_date, score desc);
create index daily_attempts_user_date_idx on public.daily_attempts (user_id, challenge_date);

-- Enforce max 1 free attempt and max 1 rewarded-ad attempt per player per day
create unique index daily_attempts_one_free_per_day_idx
  on public.daily_attempts (user_id, challenge_date)
  where attempt_source = 'free';

create unique index daily_attempts_one_ad_per_day_idx
  on public.daily_attempts (user_id, challenge_date)
  where attempt_source = 'rewarded_ad';

alter table public.daily_attempts enable row level security;

create policy "daily_attempts_select_public_leaderboard"
  on public.daily_attempts for select
  to anon, authenticated
  using (true);

-- Writes go through the Edge Function (service_role) after validating ad SSV / token balance
create policy "daily_attempts_insert_own_free_only"
  on public.daily_attempts for insert
  to authenticated
  with check (
    (select auth.uid()) = user_id
    and attempt_source = 'free'
    and attempt_number = 1
  );

-- 4. Rewarded Ad Vouchers (server-side AdMob/AppLovin SSV verification log, max 1/day)
create table public.rewarded_ad_grants (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  challenge_date date not null,
  ad_network text not null default 'admob',
  transaction_id text not null unique,
  consumed boolean not null default false,
  created_at timestamptz not null default now(),
  unique (user_id, challenge_date)
);

create index rewarded_ad_grants_user_id_idx on public.rewarded_ad_grants (user_id);

alter table public.rewarded_ad_grants enable row level security;

create policy "rewarded_ad_grants_select_own"
  on public.rewarded_ad_grants for select
  to authenticated
  using ((select auth.uid()) = user_id);

-- 5. Retry Token Ledger (IAP purchases & attempt redemptions)
create table public.retry_token_ledger (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  delta integer not null check (delta <> 0),
  reason text not null check (reason in ('iap_purchase', 'daily_retry_spend', 'promo_grant', 'refund')),
  receipt_ref text unique,
  created_at timestamptz not null default now()
);

create index retry_token_ledger_user_id_idx on public.retry_token_ledger (user_id, created_at desc);

alter table public.retry_token_ledger enable row level security;

create policy "retry_token_ledger_select_own"
  on public.retry_token_ledger for select
  to authenticated
  using ((select auth.uid()) = user_id);

-- 6. Prizes & Player Cosmetic Unlocks (Skins & Monthly Crowns)
create table public.prizes (
  prize_id text primary key,
  title text not null,
  category text not null check (category in ('crown', 'outfit', 'board_skin')),
  monthly_rank_max smallint,
  monthly_score_min integer,
  created_at timestamptz not null default now()
);

alter table public.prizes enable row level security;

create policy "prizes_select_all"
  on public.prizes for select
  to anon, authenticated
  using (true);

insert into public.prizes (prize_id, title, category, monthly_rank_max, monthly_score_min) values
  ('gold_crown', 'Gold Swell Crown', 'crown', 1, null),
  ('silver_crown', 'Silver Swell Crown', 'crown', 3, null),
  ('bronze_crown', 'Bronze Swell Crown', 'crown', 10, null),
  ('pro_contest_jersey', 'Pro Contest Jersey', 'outfit', null, 8000),
  ('tropical_boardshorts', 'Tropical Boardshorts', 'outfit', null, 3500),
  ('sunset_slab_board', 'Sunset Slab Board Skin', 'board_skin', null, 12000)
on conflict (prize_id) do nothing;

create table public.player_unlocks (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  prize_id text not null references public.prizes(prize_id) on delete cascade,
  earned_month date,
  unlocked_at timestamptz not null default now(),
  unique (user_id, prize_id)
);

create index player_unlocks_user_id_idx on public.player_unlocks (user_id);
create index player_unlocks_prize_id_idx on public.player_unlocks (prize_id);

alter table public.player_unlocks enable row level security;

create policy "player_unlocks_select_public"
  on public.player_unlocks for select
  to anon, authenticated
  using (true);

-- 7. Surf Crews (6-char invite codes for ghost racing)
create table public.crews (
  id bigint generated always as identity primary key,
  code text not null unique check (char_length(code) = 6),
  name text not null check (char_length(name) between 1 and 40),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now()
);

create index crews_owner_id_idx on public.crews (owner_id);

alter table public.crews enable row level security;

create policy "crews_select_all"
  on public.crews for select
  to anon, authenticated
  using (true);

create policy "crews_insert_authenticated"
  on public.crews for insert
  to authenticated
  with check ((select auth.uid()) = owner_id);

create table public.crew_members (
  crew_id bigint not null references public.crews(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (crew_id, user_id)
);

create index crew_members_user_id_idx on public.crew_members (user_id);

alter table public.crew_members enable row level security;

create policy "crew_members_select_all"
  on public.crew_members for select
  to anon, authenticated
  using (true);

create policy "crew_members_insert_own"
  on public.crew_members for insert
  to authenticated
  with check ((select auth.uid()) = user_id);

create policy "crew_members_delete_own"
  on public.crew_members for delete
  to authenticated
  using ((select auth.uid()) = user_id);

-- 8. Scoring Rollup Views (all security_invoker = true so RLS is always respected)

-- Best daily score per player per challenge day
create or replace view public.daily_best_scores
with (security_invoker = true) as
select
  user_id,
  challenge_date,
  max(score) as best_score,
  max(heat_total) as best_heat_total,
  count(*)::smallint as attempts_used
from public.daily_attempts
group by user_id, challenge_date;

-- Weekly median score per player across their daily bests in each ISO week
create or replace view public.weekly_median_scores
with (security_invoker = true) as
select
  user_id,
  date_trunc('week', challenge_date)::date as week_start,
  date_trunc('month', challenge_date)::date as month_start,
  round((percentile_cont(0.5) within group (order by best_score))::numeric, 1) as weekly_median_score,
  count(*)::smallint as days_played
from public.daily_best_scores
group by user_id, date_trunc('week', challenge_date)::date, date_trunc('month', challenge_date)::date;

-- Monthly standings = sum of each player's TOP 2 weekly median scores in that calendar month
create or replace view public.monthly_top2_standings
with (security_invoker = true) as
with ranked_weeks as (
  select
    w.user_id,
    w.month_start,
    w.week_start,
    w.weekly_median_score,
    row_number() over (
      partition by w.user_id, w.month_start
      order by w.weekly_median_score desc, w.week_start asc
    ) as week_rank
  from public.weekly_median_scores w
)
select
  r.user_id,
  p.display_name,
  p.equipped_crown,
  r.month_start,
  sum(r.weekly_median_score) as monthly_top2_score,
  count(*)::smallint as counted_weeks,
  rank() over (
    partition by r.month_start
    order by sum(r.weekly_median_score) desc
  ) as monthly_rank
from ranked_weeks r
join public.profiles p on p.id = r.user_id
where r.week_rank <= 2
group by r.user_id, p.display_name, p.equipped_crown, r.month_start;
