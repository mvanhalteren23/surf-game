# Dawn Patrol — Supabase Daily Challenge Backend

This directory contains the production PostgreSQL schema, Row-Level Security policies, rollup views, and Edge Functions for Dawn Patrol's Daily Wave Challenge.

## Rules Enforced Server-Side
- **Daily Wave Challenge**: 1 deterministic wave (`swell_seed`) + rotating surf area (`DAWN_REEF`, `EMERALD_POINT`, `SUNSET_SLAB`) per UTC day.
- **Hard 3-Try Daily Cap**: `daily_attempts` enforces `attempt_number BETWEEN 1 AND 3` with partial unique indexes guaranteeing:
  - At most **1 free try** per player per day (`attempt_source = 'free'`)
  - At most **1 rewarded-ad retry** per player per day (`attempt_source = 'rewarded_ad'`, gated by `rewarded_ad_grants`)
  - Up to **2 retry-token retries** per day (up to the hard cap of 3 total tries/day), atomically debited from `profiles.retry_tokens` and logged in `retry_token_ledger`.
- **Weekly Median Score**: `public.weekly_median_scores` computes `percentile_cont(0.5)` across each player's daily best scores in an ISO week.
- **Monthly Top-2 Weekly Scores & Prizes**: `public.monthly_top2_standings` sums each player's top 2 weekly median scores in the calendar month and unlocks skins/crowns in `public.player_unlocks`.

## Edge Functions
| Function | What it does |
|---|---|
| `daily-challenge` (GET) | Today's seed + spot, your tries/tokens, weekly median, monthly top-2, **today's real leaderboard** (top 25, ghosts for top 5) |
| `submit-attempt` (POST) | Enforces the 3-try rules, saves the run + ghost, creates your profile/challenge row on first use |
| `crews` (POST `/crews`, POST/GET `/crews/{CODE}`) | Create a crew with a 6-char code, join one, and fetch the crew's daily board + top 3 ghosts |

Shared code lives in `functions/_shared/daily.ts`. The daily seed is computed with BigInt so it matches the Godot client exactly (plain JS numbers overflowed and picked a different spot).

## Daily Seed: Public or Secret
- **Default (public):** the seed comes from a public formula of the date, so the app builds the wave offline with no download.
- **Secret (recommended once live):** set a secret of 16+ characters and the server issues an unpredictable seed per day (HMAC of the date):
  ```bash
  supabase secrets set DAILY_SEED_SECRET="$(openssl rand -hex 24)"
  ```
  The app fetches today's wave once (tiny request, cached for the day) before a daily try, and uses the server clock for "today", so changing the phone's date does nothing. Offline tries still work but are scored on the phone only.
- `submit-attempt` checks every run's `challengeDate` (today, or yesterday within 10 min of midnight UTC) and `swellSeed` against the stored challenge, and rejects mismatches with `wrong_day` / `wrong_seed`.
- Seed tests: `deno test --allow-env supabase/functions/_shared/daily_test.ts`

## Player Sign-In
The game signs each phone in **anonymously** on first online call and keeps the refresh token in `user://player_profile.json`. In the Supabase dashboard: **Authentication → Sign In / Providers → enable "Allow anonymous sign-ins"**. A trigger (`20261215000001_profiles_on_signup.sql`) creates a profile row for every new user.

## Deploy to a New Supabase Project
1. Create a Supabase project (e.g., `dawn-patrol`) and link it:
   ```bash
   supabase link --project-ref <YOUR_PROJECT_REF>
   supabase db push
   ```
2. Deploy the Edge Functions:
   ```bash
   supabase functions deploy daily-challenge
   supabase functions deploy submit-attempt
   supabase functions deploy crews
   ```
3. In Godot (`scenes/main_greybox.tscn` → `SocialClient`), set `supabase_url` and `supabase_publishable_key`. Until configured, `SocialClient` runs the exact same 3-try/day, weekly median, monthly top-2, and prize-unlock rules offline in `user://daily_challenge_state.json`.
