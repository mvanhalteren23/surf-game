// Run: deno test --allow-env supabase/functions/_shared/daily_test.ts
import { addDays, computeDailySeed, dailySeedFor, seedMode, spotForSeed } from "./daily.ts";

function assertEq(a: unknown, b: unknown, msg: string) {
  if (a !== b) throw new Error(`${msg}: expected ${b}, got ${a}`);
}

Deno.test("public seed matches the Godot client formula", () => {
  // Value printed by tests/run_progression_tests.gd for the same date.
  assertEq(computeDailySeed("2026-12-15"), 2075689391, "seed");
  assertEq(spotForSeed(2075689391).id, "SUNSET_SLAB", "spot");
});

Deno.test("no secret -> public formula", async () => {
  Deno.env.delete("DAILY_SEED_SECRET");
  assertEq(seedMode(), "public", "mode");
  assertEq(await dailySeedFor("2026-12-15"), computeDailySeed("2026-12-15"), "fallback");
});

Deno.test("secret seeds are stable, in range and unpredictable without the secret", async () => {
  Deno.env.set("DAILY_SEED_SECRET", "test-secret-0123456789abcdef");
  assertEq(seedMode(), "secret", "mode");
  const a = await dailySeedFor("2026-12-15");
  assertEq(await dailySeedFor("2026-12-15"), a, "stable");
  if (a < 0 || a > 0x7fffffff) throw new Error("out of int32 range");
  if (a === computeDailySeed("2026-12-15")) throw new Error("secret seed equals public seed");
  if (a === (await dailySeedFor("2026-12-16"))) throw new Error("same seed two days running");
  Deno.env.set("DAILY_SEED_SECRET", "a-different-secret-xyz123456");
  if (a === (await dailySeedFor("2026-12-15"))) throw new Error("seed does not depend on the secret");
  Deno.env.delete("DAILY_SEED_SECRET");
});

Deno.test("addDays crosses month and year boundaries", () => {
  assertEq(addDays("2027-01-01", -1), "2026-12-31", "year");
  assertEq(addDays("2026-03-01", -1), "2026-02-28", "month");
});
