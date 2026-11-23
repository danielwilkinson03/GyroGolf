// Live course conditions from Open-Meteo (free, no API key): wind, temperature, humidity,
// pressure and recent rainfall, which drives how firm the turf plays.

const cache = new Map(); // "lat,lon" -> { at, data }
const TTL = 10 * 60 * 1000;

export async function getConditions(lat, lon) {
  if (!Number.isFinite(lat) || !Number.isFinite(lon)) return fallback('bad coordinates');
  const key = `${lat.toFixed(3)},${lon.toFixed(3)}`;
  const hit = cache.get(key);
  if (hit && Date.now() - hit.at < TTL) return hit.data;
  const url = new URL('https://api.open-meteo.com/v1/forecast');
  url.search = new URLSearchParams({
    latitude: lat, longitude: lon,
    current: 'temperature_2m,relative_humidity_2m,surface_pressure,wind_speed_10m,wind_direction_10m,wind_gusts_10m,precipitation,weather_code,is_day',
    daily: 'precipitation_sum', past_days: '3', forecast_days: '1', wind_speed_unit: 'ms', timezone: 'auto',
  }).toString();
  try {
    const res = await fetch(url, { signal: AbortSignal.timeout(8000) });
    const j = await res.json();
    if (!res.ok || j.error) throw new Error(j.reason ?? `HTTP ${res.status}`);
    const data = fromOpenMeteo(j);
    cache.set(key, { at: Date.now(), data });
    return data;
  } catch (e) {
    return fallback(e.message);
  }
}

export function fromOpenMeteo(j) {
  const c = j.current;
  const rain3d = (j.daily?.precipitation_sum ?? []).slice(0, -1).reduce((s, v) => s + (v ?? 0), 0);
  return {
    live: true,
    source: 'Open-Meteo.com',
    time: c.time,
    tempC: c.temperature_2m,
    humidity: c.relative_humidity_2m,
    pressureHpa: c.surface_pressure,
    windSpeed: c.wind_speed_10m, // m/s at 10 m
    windGust: c.wind_gusts_10m,
    windFromDeg: c.wind_direction_10m, // meteorological: direction the wind comes FROM
    precipitation: c.precipitation,
    rain3d,
    weatherCode: c.weather_code,
    isDay: !!c.is_day,
    firmness: firmnessFromRain(rain3d, c.precipitation),
  };
}

/** 0 = soft/soggy, 1 = links-firm. */
export function firmnessFromRain(rain3dMm, nowMm = 0) {
  return Math.max(0.1, Math.min(0.9, 0.75 - rain3dMm * 0.025 - nowMm * 0.15));
}

function fallback(reason) {
  return {
    live: false, reason, source: 'default', tempC: 16, humidity: 60, pressureHpa: null,
    windSpeed: 3, windGust: 5, windFromDeg: 240, precipitation: 0, rain3d: 0, weatherCode: 1, isDay: true, firmness: 0.6,
  };
}

/** Convert "from" direction + speed into a local (x east, y north) vector the wind blows towards. */
export function windVector(speed, fromDeg) {
  const r = (fromDeg * Math.PI) / 180;
  return { x: -speed * Math.sin(r), y: -speed * Math.cos(r) };
}
