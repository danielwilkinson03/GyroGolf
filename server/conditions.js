// Server-side conditions endpoint with a short cache, built on shared/conditions.js.
import { fetchConditions } from '../shared/conditions.js';

const cache = new Map(); // "lat,lon" -> { at, data }
const TTL = 10 * 60 * 1000;

export async function getConditions(lat, lon) {
  const key = `${Number(lat).toFixed(3)},${Number(lon).toFixed(3)}`;
  const hit = cache.get(key);
  if (hit && Date.now() - hit.at < TTL) return hit.data;
  const data = await fetchConditions(lat, lon, async (url) => {
    const res = await fetch(url, { signal: AbortSignal.timeout(8000) });
    return res.json();
  });
  if (data.live) cache.set(key, { at: Date.now(), data });
  return data;
}
