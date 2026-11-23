// Geographic helpers: convert WGS84 lat/lon to a local tangent plane (metres).
// Local frame: x = east, y = north, origin at the course's reference point.

const R = 6378137; // WGS84 equatorial radius (m)

export function makeProjection(originLat, originLon) {
  const lat0 = (originLat * Math.PI) / 180;
  const e2 = 0.00669438;
  const w = 1 - e2 * Math.sin(lat0) ** 2;
  const mPerDegLat = (Math.PI / 180) * (R * (1 - e2)) / w ** 1.5; // meridional radius
  const mPerDegLon = (Math.PI / 180) * (R / Math.sqrt(w)) * Math.cos(lat0); // prime vertical
  return {
    originLat,
    originLon,
    toLocal(lat, lon) {
      return [(lon - originLon) * mPerDegLon, (lat - originLat) * mPerDegLat];
    },
    toLatLon(x, y) {
      return [originLat + y / mPerDegLat, originLon + x / mPerDegLon];
    },
  };
}

export function pointInPolygon(x, y, poly) {
  // poly: array of [x, y]; ray-casting test.
  let inside = false;
  for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    const [xi, yi] = poly[i];
    const [xj, yj] = poly[j];
    if (yi > y !== yj > y && x < ((xj - xi) * (y - yi)) / (yj - yi) + xi) inside = !inside;
  }
  return inside;
}

export function polygonArea(poly) {
  let a = 0;
  for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    a += (poly[j][0] + poly[i][0]) * (poly[j][1] - poly[i][1]);
  }
  return Math.abs(a / 2);
}

export function centroid(poly) {
  // Ignore the duplicated closing vertex of a closed ring.
  const n = poly.length > 1 && poly[0][0] === poly[poly.length - 1][0] && poly[0][1] === poly[poly.length - 1][1] ? poly.length - 1 : poly.length;
  let x = 0, y = 0;
  for (let i = 0; i < n; i++) { x += poly[i][0]; y += poly[i][1]; }
  return [x / n, y / n];
}

export function dist2d(a, b) {
  return Math.hypot(a[0] - b[0], a[1] - b[1]);
}

export const M_TO_YD = 1.0936133;
