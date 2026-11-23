import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Rooms } from '../shared/rooms.js';
import { proxyAllowed, courseMeta } from '../shared/course.js';
import { fromOpenMeteo, firmnessFromRain, windVector, fetchConditions } from '../shared/conditions.js';

const conn = (extra = {}) => ({ open: true, out: [], send(s) { this.out.push(JSON.parse(s)); }, close() { this.open = false; }, ...extra });

test('in-app rooms: only the local display may host; phones join and relay', () => {
  const rooms = new Rooms({ canHost: (c) => c.local === true });
  const tv = conn({ local: true });
  const phone = conn();
  rooms.receive(phone, JSON.stringify({ t: 'host' }));
  assert.equal(phone.out.length, 0, 'a phone cannot claim the display');
  rooms.receive(tv, JSON.stringify({ t: 'host' }));
  const code = tv.out[0].code;
  rooms.receive(phone, JSON.stringify({ t: 'join', code, name: 'Ana' }));
  assert.equal(phone.out[0].t, 'joined');
  rooms.receive(phone, JSON.stringify({ t: 'swing', swing: {} }));
  assert.equal(tv.out.at(-1).t, 'swing');
  assert.equal(tv.out.at(-1).from, phone.out[0].playerId);
  rooms.receive(tv, JSON.stringify({ t: 'turn', to: phone.out[0].playerId }));
  assert.equal(phone.out.at(-1).t, 'turn');
  rooms.onClose(phone);
  assert.equal(tv.out.at(-1).t, 'player-left');
  rooms.receive(phone, 'not json'); // ignored, no throw
});

test('proxy allow-list only lets the game reach its data sources over HTTPS', () => {
  assert.ok(proxyAllowed('https://overpass-api.de/api/interpreter?data=x'));
  assert.ok(proxyAllowed('https://s3.amazonaws.com/elevation-tiles-prod/terrarium/15/1/2.png'));
  assert.ok(proxyAllowed('https://api.open-meteo.com/v1/forecast?latitude=1'));
  assert.ok(proxyAllowed('https://nominatim.openstreetmap.org/search?q=x'));
  assert.ok(!proxyAllowed('http://overpass-api.de/api/interpreter'));
  assert.ok(!proxyAllowed('https://s3.amazonaws.com/some-other-bucket/x'));
  assert.ok(!proxyAllowed('https://evil.example/api/'));
  assert.ok(!proxyAllowed('not a url'));
});

test('Open-Meteo parsing, firmness and wind vectors', async () => {
  const c = fromOpenMeteo({
    current: { time: 't', temperature_2m: 12, relative_humidity_2m: 80, surface_pressure: 1000, wind_speed_10m: 5, wind_direction_10m: 270, wind_gusts_10m: 9, precipitation: 0, weather_code: 3, is_day: 1 },
    daily: { precipitation_sum: [10, 5, 5, 0] },
  });
  assert.equal(c.live, true);
  assert.equal(c.rain3d, 20);
  assert.ok(c.firmness < firmnessFromRain(0));
  const w = windVector(5, 270); // from the west -> blows east
  assert.ok(w.x > 4.99 && Math.abs(w.y) < 1e-9);
  const bad = await fetchConditions(1, 2, async () => { throw new Error('offline'); });
  assert.equal(bad.live, false);
  assert.equal(courseMeta({ id: 'a', name: 'A', holes: [{ par: 4, lengthM: 300 }, { par: 3 }], origin: {} }).par, 7);
});
