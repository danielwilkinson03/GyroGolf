// In-game course import: search OpenStreetMap for a golf course by name, then import it
// in the background. The phone polls the job for progress.

import { importCourse } from '../scripts/import-course.js';

const NOMINATIM = process.env.NOMINATIM_URL ?? 'https://nominatim.openstreetmap.org/search';
const UA = 'GyroGolf/0.1 (self-hosted golf game; course importer)';
const jobs = new Map();
let running = null;

export async function searchCourses(q) {
  q = String(q).trim().slice(0, 120);
  if (q.length < 3) return { results: [] };
  const url = new URL(NOMINATIM);
  url.search = new URLSearchParams({ q: /golf/i.test(q) ? q : `${q} golf`, format: 'jsonv2', limit: '10', addressdetails: '1' }).toString();
  try {
    const res = await fetch(url, { headers: { 'user-agent': UA, 'accept-language': 'en' }, signal: AbortSignal.timeout(10000) });
    if (!res.ok) throw new Error(`search failed (${res.status})`);
    const list = await res.json();
    const results = list
      .filter((r) => r.type === 'golf_course' || (r.category === 'leisure' && /golf/i.test(r.display_name)))
      .filter((r) => r.osm_type === 'way' || r.osm_type === 'relation')
      .map((r) => ({
        osm: `${r.osm_type}/${r.osm_id}`,
        name: r.name || r.display_name.split(',')[0],
        place: [r.address?.town ?? r.address?.city ?? r.address?.village, r.address?.country].filter(Boolean).join(', '),
        lat: Number(r.lat), lon: Number(r.lon),
      }));
    return { results };
  } catch (e) {
    return { results: [], error: e.message };
  }
}

export function startImport({ osm, name, place } = {}) {
  if (!/^(way|relation)\/\d+$/.test(String(osm))) return { error: 'bad osm id' };
  if (running) return { error: 'Another import is already running', jobId: running };
  const id = slug(name || osm.replace('/', '-'));
  const jobId = Math.random().toString(36).slice(2, 10);
  const job = { jobId, status: 'running', log: [], courseId: id, started: Date.now() };
  jobs.set(jobId, job);
  running = jobId;
  const [town, country] = String(place ?? '').split(', ');
  importCourse({ id, osm, title: name, location: town || undefined, country: country || undefined }, (line) => {
    job.log.push(String(line));
    if (job.log.length > 50) job.log.shift();
  })
    .then(() => { job.status = 'done'; })
    .catch((e) => { job.status = 'error'; job.error = e.message; })
    .finally(() => { running = null; });
  return { jobId };
}

export function getJob(id) { return jobs.get(id) ?? null; }

function slug(s) {
  return String(s).toLowerCase().normalize('NFKD').replace(/[^\w\s-]/g, '').trim().replace(/[\s_]+/g, '-').slice(0, 48) || 'course';
}
