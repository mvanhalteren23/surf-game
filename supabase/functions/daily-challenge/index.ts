// Supabase Edge Function: daily-challenge
// Returns today's deterministic Daily Wave (date, swell_seed, spot_id), player's remaining tries
// out of 3 (1 free, max 1 rewarded ad, retry token balance), weekly median, monthly top-2 total,
// and daily/monthly leaderboards.

import { createClient } from "jsr:@supabase/supabase-js@2";

const SPOTS = [
  { id: "DAWN_REEF", title: "Dawn Reef — Hollow Barrels" },
  { id: "EMERALD_POINT", title: "Emerald Point — Carve & Air Wall" },
  { id: "SUNSET_SLAB", title: "Sunset Slab — Heavy Reef" },
];

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Content-Type": "application/json",
};

function computeDailySeed(utcDate: string): number {
  // Deterministic integer seed from YYYY-MM-DD (matches Godot client offline formula)
  const digits = Number(utcDate.replaceAll("-", ""));
  return (digits * 2654435761) >>> 0;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;

  const admin = createClient(supabaseUrl, serviceKey);
  const authHeader = req.headers.get("Authorization") ?? "";
  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });

  const today = new Date().toISOString().slice(0, 10);
  const seed = computeDailySeed(today);
  const spot = SPOTS[seed % SPOTS.length];

  // Ensure today's challenge row exists idempotently
  await admin.from("daily_challenges").upsert(
    {
      challenge_date: today,
      swell_seed: seed % 2147483647,
      spot_id: spot.id,
      title: spot.title,
    },
    { onConflict: "challenge_date", ignoreDuplicates: true },
  );

  const { data: challenge } = await admin
    .from("daily_challenges")
    .select("challenge_date, swell_seed, spot_id, title")
    .eq("challenge_date", today)
    .single();

  const { data: userData } = await userClient.auth.getUser();
  const userId = userData?.user?.id ?? null;

  let attemptsUsed = 0;
  let freeUsed = false;
  let adUsed = false;
  let retryTokens = 0;
  let weeklyMedian = 0;
  let monthlyTop2 = 0;
  let unlocks: string[] = [];

  if (userId) {
    const [{ data: attempts }, { data: profile }, { data: weekRows }, { data: monthRow }, { data: unlockRows }] =
      await Promise.all([
        admin
          .from("daily_attempts")
          .select("attempt_number, attempt_source, score")
          .eq("user_id", userId)
          .eq("challenge_date", today),
        admin
          .from("profiles")
          .select("retry_tokens")
          .eq("id", userId)
          .maybeSingle(),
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
        admin
          .from("player_unlocks")
          .select("prize_id")
          .eq("user_id", userId),
      ]);

    attemptsUsed = attempts?.length ?? 0;
    freeUsed = (attempts ?? []).some((a) => a.attempt_source === "free");
    adUsed = (attempts ?? []).some((a) => a.attempt_source === "rewarded_ad");
    retryTokens = profile?.retry_tokens ?? 0;
    weeklyMedian = Number(weekRows?.[0]?.weekly_median_score ?? 0);
    monthlyTop2 = Number(monthRow?.monthly_top2_score ?? 0);
    unlocks = (unlockRows ?? []).map((u) => u.prize_id);
  }

  const { data: monthlyBoard } = await admin
    .from("monthly_top2_standings")
    .select("display_name, equipped_crown, monthly_top2_score, monthly_rank")
    .eq("month_start", `${today.slice(0, 7)}-01`)
    .order("monthly_rank", { ascending: true })
    .limit(10);

  return new Response(
    JSON.stringify({
      date: challenge?.challenge_date ?? today,
      swellSeed: challenge?.swell_seed ?? (seed % 2147483647),
      spotId: challenge?.spot_id ?? spot.id,
      title: challenge?.title ?? spot.title,
      maxAttemptsPerDay: 3,
      attemptsUsed,
      attemptsRemaining: Math.max(0, 3 - attemptsUsed),
      freeAvailable: !freeUsed && attemptsUsed < 3,
      rewardedAdAvailable: !adUsed && attemptsUsed < 3,
      retryTokens,
      weeklyMedianScore: weeklyMedian,
      monthlyTop2Score: monthlyTop2,
      unlocks,
      monthlyLeaderboard: monthlyBoard ?? [],
    }),
    { headers: CORS_HEADERS },
  );
});
