// Display platform: browser + Node server (web mode).
// The Android TV build swaps this file for platform-android.js (see scripts/build-web.mjs).

import { Net } from '/common/net.js';
import { proxyImporterDeps } from '/common/png.js';

export const platform = {
  kind: 'web',
  lowPower: false,
  createNet: (onOpen) => new Net(onOpen),
  async joinInfo(code) {
    const info = await fetch(`/api/join-info?room=${code}`).then((r) => r.json());
    return { svg: info.svg, lines: [['Scan with your phone, or open', info.joinUrl]], warn: info.secure ? null : 'Phones need HTTPS for motion sensors — see README.' };
  },
  listCourses: () => fetch('/api/courses').then((r) => r.json()),
  loadCourse: (id) => fetch(`/api/courses/${encodeURIComponent(id)}`).then((r) => r.json()),
  getConditions: (lat, lon) => fetch(`/api/conditions?lat=${lat}&lon=${lon}`).then((r) => r.json()),
  importerDeps: (log) => proxyImporterDeps(log),
  async saveCourse(course) {
    const r = await fetch('/api/save-course', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(course) });
    if (!r.ok) throw new Error('Could not save course');
    return r.json();
  },
  async deleteCourse() { throw new Error('Delete courses from the courses/ folder on the server'); },
  canDelete: false,
  exit() {},
};
