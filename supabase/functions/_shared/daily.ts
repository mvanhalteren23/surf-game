// Shared helpers for Dawn Patrol edge functions.
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";

export const SPOTS = [
  { id: "DAWN_REEF", title: "Dawn Reef — Hollow Barrels" },
  { id: "EMERALD_POINT", title: "Emerald Point — Carve & Air Wall" },
  { id: "SUNSET_SLAB", title: "Sunset Slab — Heavy Reef" },
];

export const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Content-Type": "application/json",
};

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: CORS_HEADERS });
}

export function utcToday(): string {
  return new Date().toISOString().slice(0, 10);
}

/**
 * Deterministic daily seed from YYYY-MM-DD. Must match the Godot client exactly:
 *   int((digits * 2654435761) & 0x7FFFFFFF)
 * The product exceeds 2^53, so it is computed with BigInt; plain JS numbers lose
 * precision and produced a different seed (and a different surf spot) than the game.
 */
export function computeDailySeed(utcDate: string): number {
  const digits = BigInt(utcDate.replaceAll("-", ""));
  return Number((digits * 2654435761n) & 0x7fffffffn);
}

export function spotForSeed(seed: number) {
  return SPOTS[Math.abs(seed) % SPOTS.length];
}

/** Creates today's challenge row if missing (daily_attempts has a FK to it). */
export async function ensureChallenge(admin: SupabaseClient, day: string) {
  const seed = computeDailySeed(day);
  const spot = spotForSeed(seed);
  await admin.from("daily_challenges").upsert(
    { challenge_date: day, swell_seed: seed, spot_id: spot.id, title: spot.title },
    { onConflict: "challenge_date", ignoreDuplicates: true },
  );
  return { seed, spot };
}

/** Creates the caller's profile on first use (anonymous sign-ins have none yet). */
export async function ensureProfile(admin: SupabaseClient, userId: string, displayName?: string) {
  const clean = String(displayName ?? "").trim().slice(0, 16);
  const { data } = await admin.from("profiles").select("id").eq("id", userId).maybeSingle();
  if (!data) {
    await admin.from("profiles").insert({ id: userId, display_name: clean || "Surfer", retry_tokens: 0 });
  } else if (clean) {
    await admin.from("profiles").update({ display_name: clean, updated_at: new Date().toISOString() }).eq("id", userId);
  }
}

export type BoardRow = { user_id: string; name: string; score: number; heat: number; ghost_b64: string | null };

/** Best attempt per player for a day, highest first. Optionally limited to a set of users. */
export async function dailyBoard(
  admin: SupabaseClient,
  day: string,
  opts: { userIds?: string[]; limit?: number; withGhosts?: boolean } = {},
): Promise<BoardRow[]> {
  const cols = opts.withGhosts ? "user_id, score, heat_total, ghost_b64" : "user_id, score, heat_total";
  let q = admin.from("daily_attempts").select(cols).eq("challenge_date", day).order("score", { ascending: false }).limit(500);
  if (opts.userIds) {
    if (opts.userIds.length === 0) return [];
    q = q.in("user_id", opts.userIds);
  }
  const { data: rows } = await q;
  const best = new Map<string, BoardRow>();
  for (const r of (rows ?? []) as unknown as Array<Record<string, unknown>>) {
    const uid = String(r.user_id);
    if (best.has(uid)) continue; // rows are sorted, first is the best
    best.set(uid, {
      user_id: uid,
      name: "Surfer",
      score: Number(r.score ?? 0),
      heat: Number(r.heat_total ?? 0),
      ghost_b64: (r.ghost_b64 as string | null) ?? null,
    });
  }
  const list = [...best.values()].slice(0, opts.limit ?? 25);
  if (list.length > 0) {
    const { data: profs } = await admin.from("profiles").select("id, display_name").in("id", list.map((r) => r.user_id));
    const names = new Map((profs ?? []).map((p: { id: string; display_name: string }) => [p.id, p.display_name]));
    for (const r of list) r.name = names.get(r.user_id) ?? "Surfer";
  }
  return list;
}

/** Returns the signed-in user id from the request's bearer token, or null. */
export async function getUserId(userClient: SupabaseClient): Promise<string | null> {
  const { data, error } = await userClient.auth.getUser();
  if (error || !data?.user) return null;
  return data.user.id;
}
