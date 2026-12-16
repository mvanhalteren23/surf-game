// Supabase Edge Function: crews
// POST /functions/v1/crews            {name, displayName}  -> create a crew with a 6-char invite code
// POST /functions/v1/crews/{CODE}     {displayName}        -> join (if needed) and fetch the crew
// GET  /functions/v1/crews/{CODE}                          -> fetch the crew (no join)
// Response: {code, name, members, dailyLeaderboard:[{name, score, heat}], topGhosts:[b64...]}

import { createClient } from "jsr:@supabase/supabase-js@2";
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { CORS_HEADERS, dailyBoard, ensureProfile, getUserId, json, utcToday } from "../_shared/daily.ts";

// No 0/O/1/I so codes are easy to read out loud on the beach.
const CODE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const MAX_CREWS_PER_OWNER = 5;

function newCode(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(6));
  return [...bytes].map((b) => CODE_CHARS[b % CODE_CHARS.length]).join("");
}

async function crewPayload(admin: SupabaseClient, crew: { id: number; code: string; name: string }) {
  const { data: members } = await admin.from("crew_members").select("user_id").eq("crew_id", crew.id);
  const ids = (members ?? []).map((m: { user_id: string }) => m.user_id);
  const board = await dailyBoard(admin, utcToday(), { userIds: ids, limit: 10, withGhosts: true });
  return {
    code: crew.code,
    name: crew.name,
    members: ids.length,
    dailyLeaderboard: board.map((r) => ({ name: r.name, score: r.score, heat: r.heat })),
    topGhosts: board.filter((r) => r.ghost_b64).slice(0, 3).map((r) => r.ghost_b64),
  };
}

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

    // Path after the function name: "" (create) or "/ABC123" (join/fetch)
    const tail = new URL(req.url).pathname.split("/crews")[1] ?? "";
    const code = tail.replace(/^\/+/, "").toUpperCase();

    if (req.method === "GET") {
      if (!/^[A-Z0-9]{6}$/.test(code)) return json({ error: "Invalid crew code" }, 400);
      const { data: crew } = await admin.from("crews").select("id, code, name").eq("code", code).maybeSingle();
      if (!crew) return json({ error: "Crew not found" }, 404);
      return json(await crewPayload(admin, crew));
    }
    if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

    const userId = await getUserId(userClient);
    if (!userId) return json({ error: "Sign in required" }, 401);
    let body: Record<string, unknown> = {};
    try {
      body = await req.json();
    } catch {
      body = {};
    }
    await ensureProfile(admin, userId, typeof body.displayName === "string" ? body.displayName : undefined);

    if (code === "") {
      const { count } = await admin.from("crews").select("id", { count: "exact", head: true }).eq("owner_id", userId);
      if ((count ?? 0) >= MAX_CREWS_PER_OWNER) return json({ error: "Crew limit reached" }, 429);
      const name = String(body.name ?? "Dawn Patrol").trim().slice(0, 40) || "Dawn Patrol";
      for (let i = 0; i < 5; i++) {
        const { data: crew, error } = await admin
          .from("crews")
          .insert({ code: newCode(), name, owner_id: userId })
          .select("id, code, name")
          .single();
        if (crew) {
          await admin.from("crew_members").upsert({ crew_id: crew.id, user_id: userId }, { ignoreDuplicates: true });
          return json(await crewPayload(admin, crew));
        }
        if (error && !String(error.message).toLowerCase().includes("duplicate")) {
          return json({ error: error.message }, 400);
        }
      }
      return json({ error: "Could not allocate a crew code, try again" }, 503);
    }

    if (!/^[A-Z0-9]{6}$/.test(code)) return json({ error: "Invalid crew code" }, 400);
    const { data: crew } = await admin.from("crews").select("id, code, name").eq("code", code).maybeSingle();
    if (!crew) return json({ error: "Crew not found" }, 404);
    await admin.from("crew_members").upsert({ crew_id: crew.id, user_id: userId }, { ignoreDuplicates: true });
    return json(await crewPayload(admin, crew));
  } catch (e) {
    return json({ error: String((e as Error)?.message ?? e) }, 500);
  }
});
