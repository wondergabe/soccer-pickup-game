import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { avatarObjectPath, isFutureISO } from "./account-deletion.ts";

Deno.test("avatarObjectPath extracts only a safe avatars bucket path", () => {
  assertEquals(
    avatarObjectPath(
      "https://example.supabase.co/storage/v1/object/public/avatars/user/avatar%201.png?version=2",
    ),
    "user/avatar 1.png",
  );
  assertEquals(avatarObjectPath("https://example.com/photo.png"), null);
  assertEquals(
    avatarObjectPath(
      "https://example.supabase.co/storage/v1/object/public/avatars/../private.png",
    ),
    null,
  );
});

Deno.test("isFutureISO rejects missing and invalid timestamps", () => {
  const now = new Date("2026-07-26T12:00:00Z");
  assertEquals(isFutureISO("2026-07-26T12:00:01Z", now), true);
  assertEquals(isFutureISO("2026-07-26T11:59:59Z", now), false);
  assertEquals(isFutureISO("not-a-date", now), false);
  assertEquals(isFutureISO(null, now), false);
});
