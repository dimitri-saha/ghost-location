import { randomUUID } from 'node:crypto';
import { place } from './validation.mjs';
import { buildTimeline, timelineDuration, turnSpeed, stopSeconds, locateOnPath, mergeStops } from './drive.mjs';

export const ROUTE_SPEED_MPS = 45 * 1609.344 / 3600;  // fallback when the routing service gives no speeds
// Public OpenStreetMap query servers, tried in order; they are often at capacity.
const OVERPASS_URLS = ['https://overpass-api.de/api/interpreter', 'https://overpass.private.coffee/api/interpreter'];
const MAX_STOP_LOOKUP_DEGREES = 0.3;  // skip the stop-sign lookup for long trips: the area query would be huge
const radians = degrees => degrees * Math.PI / 180;
const longitudeDelta = (from, to) => ((to - from + 540) % 360) - 180;

export function distanceBetween(a, b) {
  const dLat = radians(b[1] - a[1]), dLon = radians(longitudeDelta(a[0], b[0]));
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(radians(a[1])) * Math.cos(radians(b[1])) * Math.sin(dLon / 2) ** 2;
  return 6371008.8 * 2 * Math.asin(Math.sqrt(Math.min(1, Math.max(0, h))));
}

export function measurePath(coordinates) {
  if (!Array.isArray(coordinates) || coordinates.length < 2 || coordinates.length > 100000) throw new Error('The routing service returned an invalid or excessively long path.');
  const cumulative = [0];
  coordinates.forEach((p, i) => {
    if (!Array.isArray(p) || p.length !== 2) throw new Error('Invalid route coordinates.');
    place({ longitude: p[0], latitude: p[1] });
    if (i) cumulative.push(cumulative[i - 1] + distanceBetween(coordinates[i - 1], p));
  });
  if (cumulative.at(-1) < 1) throw new Error('Choose two different locations at least a metre apart.');
  return { coordinates, cumulative, distanceMeters: cumulative.at(-1) };
}

export function pointAlong(path, distance) {
  const target = Math.min(path.distanceMeters, Math.max(0, distance));
  let lo = 1, hi = path.cumulative.length - 1;
  while (lo < hi) {
    const mid = (lo + hi) >>> 1;
    if (path.cumulative[mid] < target) lo = mid + 1; else hi = mid;
  }
  const a = path.coordinates[lo - 1], b = path.coordinates[lo];
  const length = path.cumulative[lo] - path.cumulative[lo - 1];
  const fraction = length ? (target - path.cumulative[lo - 1]) / length : 0;
  // Spherical interpolation stays on the segment, including across the dateline.
  const angle = distanceBetween(a, b) / 6371008.8;
  let latitude, longitude;
  if (angle < 1e-10) [longitude, latitude] = a;
  else {
    const x = Math.sin((1 - fraction) * angle) / Math.sin(angle), y = Math.sin(fraction * angle) / Math.sin(angle);
    const aLat = radians(a[1]), aLon = radians(a[0]), bLat = radians(b[1]), bLon = radians(b[0]);
    const vx = x * Math.cos(aLat) * Math.cos(aLon) + y * Math.cos(bLat) * Math.cos(bLon);
    const vy = x * Math.cos(aLat) * Math.sin(aLon) + y * Math.cos(bLat) * Math.sin(bLon);
    const vz = x * Math.sin(aLat) + y * Math.sin(bLat);
    latitude = Math.atan2(vz, Math.hypot(vx, vy)) * 180 / Math.PI;
    longitude = Math.atan2(vy, vx) * 180 / Math.PI;
  }
  if (target === path.distanceMeters) [longitude, latitude] = path.coordinates.at(-1);
  return { latitude, longitude };
}

export class Router {
  constructor({ fetcher = fetch, now = Date.now, random = Math.random } = {}) { this.fetcher = fetcher; this.now = now; this.random = random; this.lastRequest = -Infinity; }
  async plan(input) {
    if (!Array.isArray(input) || input.length < 2 || input.length > 12) throw new Error('Add between 2 and 12 route stops.');
    const waypoints = input.map(p => place(p));
    if (this.now() - this.lastRequest < 1000) throw new Error('Wait a second before planning another route.');
    this.lastRequest = this.now();
    const coordinates = waypoints.map(p => `${p.longitude},${p.latitude}`).join(';');
    const url = `https://router.project-osrm.org/route/v1/driving/${coordinates}?overview=full&geometries=geojson&steps=true&annotations=distance,duration&alternatives=false&radiuses=${waypoints.map(() => 1000).join(';')}`;
    let data;
    try {
      const response = await this.fetcher(url, { signal: AbortSignal.timeout(20000), headers: { 'User-Agent': 'GhostLocation/0.1.5', Accept: 'application/json' } });
      if (!response.ok) throw new Error(`Routing service returned HTTP ${response.status}.`);
      const body = await response.text();
      if (body.length > 8_000_000) throw new Error('Route is too large. Choose a shorter path.');
      data = JSON.parse(body);
    } catch (error) { throw new Error(`Could not plan the road route. Check your internet connection and try again. ${error.message}`); }
    if (data.code !== 'Ok' || data.routes?.[0]?.geometry?.type !== 'LineString') throw new Error('No drivable route found. Move the pins closer to connected roads and try again.');
    const route = data.routes[0], path = measurePath(route.geometry.coordinates);
    const controls = await this.trafficControls(path);
    const timeline = buildTimeline({
      distanceMeters: path.distanceMeters, random: this.random,
      speedAt: roadSpeeds(route, path.distanceMeters),
      slowZones: [...turns(route, path), ...controls.slowZones],
      stops: controls.stops.map(stop => ({ ...stop, seconds: stopSeconds(stop.kind, this.random) }))
    });
    return { id: randomUUID(), waypoints, coordinates: path.coordinates, distanceMeters: path.distanceMeters, durationSeconds: timelineDuration(timeline),
      timeline, stopSigns: controls.stops.filter(s => s.kind === 'stop').length, trafficSignals: controls.stops.filter(s => s.kind === 'traffic_signals').length, controlsKnown: controls.known };
  }
  /** Stop signs, lights and give-way signs on the route from OpenStreetMap. Best effort: any failure means none. */
  async trafficControls(path) {
    let west = Infinity, east = -Infinity, south = Infinity, north = -Infinity;
    for (const [lon, lat] of path.coordinates) { west = Math.min(west, lon); east = Math.max(east, lon); south = Math.min(south, lat); north = Math.max(north, lat); }
    if (east - west > MAX_STOP_LOOKUP_DEGREES || north - south > MAX_STOP_LOOKUP_DEGREES) return { stops: [], slowZones: [], known: false };
    const pad = 0.0005, query = `[out:json][timeout:15];node[highway~"^(stop|traffic_signals|give_way)$"](${south - pad},${west - pad},${north + pad},${east + pad});out;`;
    for (const url of OVERPASS_URLS) try {
      const response = await this.fetcher(url, { method: 'POST', body: new URLSearchParams({ data: query }), signal: AbortSignal.timeout(15000), headers: { 'User-Agent': 'GhostLocation/0.1.5', Accept: 'application/json' } });
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      const body = await response.text();
      if (body.length > 8_000_000) throw new Error('too large');
      const nodes = (JSON.parse(body).elements || []).filter(n => Number.isFinite(n.lat) && Number.isFinite(n.lon)).slice(0, 20000);
      const distances = locateOnPath(path, nodes.map(n => ({ longitude: n.lon, latitude: n.lat })));
      const found = nodes.map((n, i) => ({ kind: n.tags?.highway, distance: distances[i] })).filter(n => n.distance != null);
      return { stops: mergeStops(found.filter(n => n.kind !== 'give_way')), slowZones: found.filter(n => n.kind === 'give_way').map(n => ({ distance: n.distance, speed: 10 * 0.44704 })), known: true };
    } catch { /* try the next server */ }
    return { stops: [], slowZones: [], known: false };
  }
}

/** Typical speed by distance, from OSRM's per-segment distance and duration across all legs. */
function roadSpeeds(route, distanceMeters) {
  const distances = [], speeds = [];
  for (const leg of route.legs || []) {
    const a = leg.annotation;
    if (!a?.distance?.length || a.distance.length !== a.duration?.length) return () => ROUTE_SPEED_MPS;
    a.distance.forEach((length, i) => { if (length > 0) { distances.push(length); speeds.push(a.duration[i] > 0 ? length / a.duration[i] : null); } });
  }
  if (!distances.length) return () => ROUTE_SPEED_MPS;
  // Fill a missing speed from the previous segment (or the route's average).
  const average = distances.reduce((x, y) => x + y, 0) / route.duration || ROUTE_SPEED_MPS;
  speeds.forEach((value, i) => { if (!(value > 0)) speeds[i] = speeds[i - 1] || average; });
  const scale = distanceMeters / distances.reduce((x, y) => x + y, 0);  // OSRM and our measure differ slightly
  const ends = []; let total = 0;
  for (const length of distances) ends.push(total += length * scale);
  return distance => {
    let lo = 0, hi = ends.length - 1;
    while (lo < hi) { const mid = (lo + hi) >>> 1; if (ends[mid] < distance) lo = mid + 1; else hi = mid; }
    // Clamp to 10–90 mph: map quirks produce crawls (stops are modelled separately) and implausible highs.
    return Math.min(Math.max(speeds[lo], 10 * 0.44704), 40);
  };
}

/** Slow zones at each turn OSRM reports, placed on the path by the maneuver's location. */
function turns(route, path) {
  const maneuvers = (route.legs || []).flatMap(leg => leg.steps || []).map(step => step.maneuver).filter(m => m && turnSpeed(m.type, m.modifier) != null);
  const distances = locateOnPath(path, maneuvers.map(m => ({ longitude: m.location[0], latitude: m.location[1] })));
  return maneuvers.map((m, i) => ({ distance: distances[i], speed: turnSpeed(m.type, m.modifier) })).filter(zone => zone.distance != null);
}
