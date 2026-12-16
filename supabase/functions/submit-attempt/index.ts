// Supabase Edge Function: submit-attempt
// Enforces max 3 attempts per day (1 free, max 1 rewarded_ad, or retry_token debit),
// records the run + optional <20KB ghost replay, and awards milestone skins/crowns.

import { createClient } from "jsr:@supabase/supabase-js@2";
import { addDays, CORS_HEADERS, ensureChallenge, ensureProfile, utcToday } from "../_shared/daily.ts";

// A 90s heat started just before midnight UTC may finish just after it.
const MIDNIGHT_GRACE_MS = 10 * 60 * 1000;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers: CORS_HEADERS,
    });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;

  const authHeader = req.headers.get("Authorization") ?? "";
  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: authErr } = await userClient.auth.getUser();
  if (authErr || !userData?.user) {
    return new Response(JSON.stringify({ error: "Unauthorized" }), {
      status: 401,
      headers: CORS_HEADERS,
    });
  }

  const userId = userData.user.id;
  const admin = createClient(supabaseUrl, serviceKey);
  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return new Response(JSON.stringify({ error: "Invalid JSON body" }), { status: 400, headers: CORS_HEADERS });
  }
  const score = Math.max(0, Math.min(500000, Math.floor(Number(body.score ?? 0))));
  const heatTotal = Math.max(0, Math.min(20, Number(body.heatTotal ?? 0)));
  const attemptSource = String(body.attemptSource ?? "free");
  const ghostB64 = typeof body.ghostB64 === "string" && body.ghostB64.length <= 32768 ? body.ghostB64 : null;

  if (!["free", "rewarded_ad", "retry_token"].includes(attemptSource)) {
    return new Response(JSON.stringify({ error: "Invalid attemptSource" }), {
      status: 400,
      headers: CORS_HEADERS,
    });
  }

  // Which day's wave was this run on? Older app versions don't send it: assume today.
  const serverToday = utcToday();
  const msIntoDay = Date.now() - Date.parse(serverToday + "T00:00:00Z");
  const allowedDays = msIntoDay < MIDNIGHT_GRACE_MS ? [serverToday, addDays(serverToday, -1)] : [serverToday];
  const claimedDay = typeof body.challengeDate === "string" ? body.challengeDate : serverToday;
  if (!/^\d{4}-\d{2}-\d{2}$/.test(claimedDay) || !allowedDays.includes(claimedDay)) {
    return new Response(
      JSON.stringify({ error: "That daily wave is closed — today's wave is " + serverToday, code: "wrong_day" }),
      { status: 409, headers: CORS_HEADERS },
    );
  }
  const today = claimedDay;

  // First submit of the day / first run for an anonymous player: make sure FK targets exist.
  const [challenge] = await Promise.all([
    ensureChallenge(admin, today),
    ensureProfile(admin, userId, typeof body.displayName === "string" ? body.displayName : undefined),
  ]);
  if (body.swellSeed !== undefined && Number(body.swellSeed) !== challenge.seed) {
    return new Response(
      JSON.stringify({ error: "This run was on a different wave than today's Daily", code: "wrong_seed" }),
      { status: 409, headers: CORS_HEADERS },
    );
  }
  const { data: existingAttempts } = await admin
    .from("daily_attempts")
    .select("attempt_number, attempt_source")
    .eq("user_id", userId)
    .eq("challenge_date", today);

  const count = existingAttempts?.length ?? 0;
  if (count >= 3) {
    return new Response(JSON.stringify({ error: "Daily limit of 3 attempts reached" }), {
      status: 429,
      headers: CORS_HEADERS,
    });
  }

  if (attemptSource === "free" && existingAttempts?.some((a) => a.attempt_source === "free")) {
    return new Response(JSON.stringify({ error: "Free daily attempt already used" }), {
      status: 409,
      headers: CORS_HEADERS,
    });
  }

  if (attemptSource === "rewarded_ad") {
    if (existingAttempts?.some((a) => a.attempt_source === "rewarded_ad")) {
      return new Response(JSON.stringify({ error: "Daily rewarded ad retry already used" }), {
        status: 409,
        headers: CORS_HEADERS,
      });
    }
    const { data: adGrant } = await admin
      .from("rewarded_ad_grants")
      .select("id, consumed")
      .eq("user_id", userId)
      .eq("challenge_date", today)
      .eq("consumed", false)
      .maybeSingle();
    if (!adGrant) {
      return new Response(JSON.stringify({ error: "No verified rewarded ad grant for today" }), {
        status: 402,
        headers: CORS_HEADERS,
      });
    }
    await admin.from("rewarded_ad_grants").update({ consumed: true }).eq("id", adGrant.id);
  }

  if (attemptSource === "retry_token") {
    const { data: profile } = await admin
      .from("profiles")
      .select("retry_tokens")
      .eq("id", userId)
      .single();
    if (!profile || profile.retry_tokens < 1) {
      return new Response(JSON.stringify({ error: "Insufficient retry tokens" }), {
        status: 402,
        headers: CORS_HEADERS,
      });
    }
    await admin
      .from("profiles")
      .update({ retry_tokens: profile.retry_tokens - 1, updated_at: new Date().toISOString() })
      .eq("id", userId)
      .gte("retry_tokens", 1);
    await admin.from("retry_token_ledger").insert({
      user_id: userId,
      delta: -1,
      reason: "daily_retry_spend",
    });
  }

  const nextAttemptNumber = count + 1;
  const { error: insErr } = await admin.from("daily_attempts").insert({
    user_id: userId,
    challenge_date: today,
    attempt_number: nextAttemptNumber,
    attempt_source: attemptSource,
    score,
    heat_total: Number(heatTotal.toFixed(2)),
    ghost_b64: ghostB64,
  });

  if (insErr) {
    return new Response(JSON.stringify({ error: insErr.message }), {
      status: 400,
      headers: CORS_HEADERS,
    });
  }

  // Query refreshed weekly median & monthly top-2 score and award milestone skins
  const monthStart = `${today.slice(0, 7)}-01`;
  const [{ data: weekRows }, { data: monthRow }, { data: milestonePrizes }] = await Promise.all([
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
      .eq("month_start", monthStart)
      .maybeSingle(),
    admin
      .from("prizes")
      .select("prize_id, monthly_score_min")
      .not("monthly_score_min", "is", null),
  ]);

  const monthlyTop2 = Number(monthRow?.monthly_top2_score ?? 0);
  const newlyUnlocked: string[] = [];
  for (const p of milestonePrizes ?? []) {
    if (monthlyTop2 >= Number(p.monthly_score_min)) {
      const { error: uErr } = await admin.from("player_unlocks").upsert(
        { user_id: userId, prize_id: p.prize_id, earned_month: monthStart },
        { onConflict: "user_id,prize_id", ignoreDuplicates: true },
      );
      if (!uErr) newlyUnlocked.push(p.prize_id);
    }
  }

  return new Response(
    JSON.stringify({
      ok: true,
      attemptNumber: nextAttemptNumber,
      attemptsRemaining: Math.max(0, 3 - nextAttemptNumber),
      weeklyMedianScore: Number(weekRows?.[0]?.weekly_median_score ?? 0),
      monthlyTop2Score: monthlyTop2,
      monthlyRank: monthRow?.monthly_rank ?? null,
      newlyUnlocked,
    }),
    { headers: CORS_HEADERS },
  );
});
