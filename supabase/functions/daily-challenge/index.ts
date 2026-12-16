// Supabase Edge Function: daily-challenge
// Returns today's deterministic Daily Wave (date, swell_seed, spot_id), the player's remaining tries
// out of 3 (1 free, max 1 rewarded ad, retry token balance), weekly median, monthly top-2 total,
// today's real daily leaderboard, and the monthly leaderboard.

import { createClient } from "jsr:@supabase/supabase-js@2";
import { CORS_HEADERS, dailyBoard, ensureChallenge, getUserId, json, seedMode, utcToday } from "../_shared/daily.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;

    const admin = createClient(supabaseUrl, serviceKey);
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
    });

    const today = utcToday();
    const { seed, spot } = await ensureChallenge(admin, today);
    const userId = await getUserId(userClient);

    let attemptsUsed = 0;
    let freeUsed = false;
    let adUsed = false;
    let retryTokens = 0;
    let weeklyMedian = 0;
    let monthlyTop2 = 0;
    let unlocks: string[] = [];
    let todayBest = 0;

    if (userId) {
      const [{ data: attempts }, { data: profile }, { data: weekRows }, { data: monthRow }, { data: unlockRows }] =
        await Promise.all([
          admin
            .from("daily_attempts")
            .select("attempt_number, attempt_source, score")
            .eq("user_id", userId)
            .eq("challenge_date", today),
          admin.from("profiles").select("retry_tokens").eq("id", userId).maybeSingle(),
          admin
            .from("weekly_median_scores")
            .select("weekly_median_score")
            .eq("user_id", userId)
            .order("week_start", { ascending: false })
            .limit(1),
          admin
            .from("monthly_top2_standings")
            .select("monthly_top2_score, monthly_rank")
            .eq("user_id", userId)
            .eq("month_start", `${today.slice(0, 7)}-01`)
            .maybeSingle(),
          admin.from("player_unlocks").select("prize_id").eq("user_id", userId),
        ]);

      attemptsUsed = attempts?.length ?? 0;
      freeUsed = (attempts ?? []).some((a) => a.attempt_source === "free");
      adUsed = (attempts ?? []).some((a) => a.attempt_source === "rewarded_ad");
      todayBest = Math.max(0, ...(attempts ?? []).map((a) => Number(a.score ?? 0)));
      retryTokens = profile?.retry_tokens ?? 0;
      weeklyMedian = Number(weekRows?.[0]?.weekly_median_score ?? 0);
      monthlyTop2 = Number(monthRow?.monthly_top2_score ?? 0);
      unlocks = (unlockRows ?? []).map((u) => u.prize_id);
    }

    const [board, { data: monthlyBoard }] = await Promise.all([
      dailyBoard(admin, today, { limit: 25, withGhosts: true }),
      admin
        .from("monthly_top2_standings")
        .select("display_name, equipped_crown, monthly_top2_score, monthly_rank")
        .eq("month_start", `${today.slice(0, 7)}-01`)
        .order("monthly_rank", { ascending: true })
        .limit(10),
    ]);

    return json({
      date: today,
      // The app uses this clock for "today" so changing the phone's date can't open another day's wave.
      serverNow: Math.floor(Date.now() / 1000),
      seedMode: seedMode(),
      swellSeed: seed,
      spotId: spot.id,
      title: spot.title,
      maxAttemptsPerDay: 3,
      attemptsUsed,
      attemptsRemaining: Math.max(0, 3 - attemptsUsed),
      freeAvailable: !freeUsed && attemptsUsed < 3,
      rewardedAdAvailable: !adUsed && attemptsUsed < 3,
      retryTokens,
      todayBestScore: todayBest,
      weeklyMedianScore: weeklyMedian,
      monthlyTop2Score: monthlyTop2,
      unlocks,
      // Ghost replays only for the top 5 to keep the response small on mobile data.
      dailyLeaderboard: board.map((r, i) => ({
        name: r.name,
        score: r.score,
        heat: r.heat,
        isPlayer: r.user_id === userId,
        ghostB64: i < 5 ? (r.ghost_b64 ?? "") : "",
      })),
      monthlyLeaderboard: monthlyBoard ?? [],
    });
  } catch (e) {
    return json({ error: String((e as Error)?.message ?? e) }, 500);
  }
});
