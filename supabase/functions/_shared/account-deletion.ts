export function avatarObjectPath(
  avatarURL: string | null | undefined,
): string | null {
  if (!avatarURL) return null;
  const marker = "/storage/v1/object/public/avatars/";
  const markerIndex = avatarURL.indexOf(marker);
  if (markerIndex < 0) return null;

  const encodedPath =
    avatarURL.slice(markerIndex + marker.length).split("?")[0];
  if (!encodedPath) return null;

  try {
    const decoded = decodeURIComponent(encodedPath);
    return decoded.startsWith("/") || decoded.includes("..") ? null : decoded;
  } catch {
    return null;
  }
}

export function isFutureISO(
  value: string | null | undefined,
  now: Date,
): boolean {
  if (!value) return false;
  const parsed = new Date(value);
  return !Number.isNaN(parsed.getTime()) && parsed > now;
}
