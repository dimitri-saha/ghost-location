// Realistic driving along a planned road: per-street speeds, slowing for turns,
// stopping at stop signs and lights, with smooth acceleration. The iPhone app ports
// this file line for line (ios/GhostCompanion/DriveProfile.swift); keep them in step.

export const STEP_METERS = 5;
const ACCELERATION = 2.0, BRAKING = 2.5;  // m/s², an unhurried driver
const MPH = 0.44704;
const STOP_MERGE_METERS = 25;  // one junction often has several signal or stop nodes
const NEAR_ROUTE_METERS = 15;

/** Speed for a turn maneuver, or null when it needs no slowdown. */
export function turnSpeed(type, modifier) {
  if (['on ramp', 'off ramp'].includes(type)) return 30 * MPH;
  if (['roundabout', 'rotary', 'roundabout turn', 'exit roundabout', 'exit rotary'].includes(type)) return 15 * MPH;
  if (!['turn', 'end of road', 'fork', 'new name', 'continue', 'merge'].includes(type)) return null;
  if (modifier === 'uturn') return 5 * MPH;
  if (modifier?.startsWith('sharp')) return 8 * MPH;
  if (modifier === 'left' || modifier === 'right') return 12 * MPH;
  return null;  // straight or slight: keep going
}

/** How long to wait at a traffic control, in seconds. Signals are green about half the time. */
export function stopSeconds(kind, random) {
  if (kind === 'stop') return 2 + random() * 2;
  if (kind === 'traffic_signals') return random() < 0.5 ? 0 : 5 + random() * 35;
  return 0;
}

/**
 * Builds a time → distance timeline.
 * speedAt(distance): the road's typical speed there (m/s).
 * slowZones: [{distance, speed}] caps the speed within 15 m of a point (turns, give-way).
 * stops: [{distance, seconds}] comes to a halt there and waits.
 * Returns {t, d}: matching arrays; t in seconds, d in metres, both non-decreasing.
 */
export function buildTimeline({ distanceMeters, speedAt, slowZones = [], stops = [], random = Math.random }) {
  const n = Math.max(1, Math.ceil(distanceMeters / STEP_METERS)), ds = distanceMeters / n;
  // Each ~300 m block drives a little faster or slower than typical, like real traffic.
  const blocks = Array.from({ length: Math.ceil(distanceMeters / 300) + 1 }, () => 0.9 + random() * 0.15);
  const cap = new Float64Array(n + 1);
  for (let k = 0; k <= n; k++) cap[k] = Math.max(1, speedAt(k * ds) * blocks[Math.floor(k * ds / 300)]);
  for (const zone of slowZones) {
    for (let k = Math.max(0, Math.floor((zone.distance - 15) / ds)); k <= Math.min(n, Math.ceil((zone.distance + 15) / ds)); k++) cap[k] = Math.min(cap[k], zone.speed);
  }
  const waits = new Map();
  for (const stop of stops) {
    const k = Math.min(n, Math.max(0, Math.round(stop.distance / ds)));
    cap[k] = 0; waits.set(k, (waits.get(k) || 0) + stop.seconds);
  }
  cap[0] = 0; cap[n] = 0;  // start and finish standing still
  // Forward pass limits acceleration, backward pass limits braking.
  const v = Float64Array.from(cap);
  for (let k = 1; k <= n; k++) v[k] = Math.min(v[k], Math.sqrt(v[k - 1] ** 2 + 2 * ACCELERATION * ds));
  for (let k = n - 1; k >= 0; k--) v[k] = Math.min(v[k], Math.sqrt(v[k + 1] ** 2 + 2 * BRAKING * ds));
  const t = [0], d = [0];
  let time = 0;
  for (let k = 0; k < n; k++) {
    time += 2 * ds / Math.max(0.5, v[k] + v[k + 1]);
    if (waits.has(k + 1) && waits.get(k + 1) > 0) { t.push(time); d.push((k + 1) * ds); time += waits.get(k + 1); }
    t.push(time); d.push((k + 1) * ds);
  }
  return { t, d };
}

export function timelineDuration(timeline) { return timeline.t.at(-1); }

/** Distance travelled after `seconds`, interpolating between timeline points. */
export function distanceAtTime(timeline, seconds) {
  const { t, d } = timeline;
  if (seconds <= 0) return 0;
  if (seconds >= t.at(-1)) return d.at(-1);
  let lo = 1, hi = t.length - 1;
  while (lo < hi) { const mid = (lo + hi) >>> 1; if (t[mid] < seconds) lo = mid + 1; else hi = mid; }
  const span = t[lo] - t[lo - 1];
  return span > 0 ? d[lo - 1] + (d[lo] - d[lo - 1]) * (seconds - t[lo - 1]) / span : d[lo];
}

/**
 * Distance along the path of each point within NEAR_ROUTE_METERS of it, or null.
 * points: [{longitude, latitude}]. path: {coordinates: [[lon, lat]], cumulative}.
 */
export function locateOnPath(path, points) {
  const metersPerDegree = 111320;
  return points.map(point => {
    const kx = Math.cos(point.latitude * Math.PI / 180) * metersPerDegree;
    let best = null, bestDistance = NEAR_ROUTE_METERS;
    for (let i = 1; i < path.coordinates.length; i++) {
      const [ax, ay] = path.coordinates[i - 1], [bx, by] = path.coordinates[i];
      // Local flat projection around the point: fine at the 15 m scale.
      const x1 = (ax - point.longitude) * kx, y1 = (ay - point.latitude) * metersPerDegree;
      const x2 = (bx - point.longitude) * kx, y2 = (by - point.latitude) * metersPerDegree;
      if (Math.min(x1, x2) > bestDistance || Math.max(x1, x2) < -bestDistance || Math.min(y1, y2) > bestDistance || Math.max(y1, y2) < -bestDistance) continue;
      const dx = x2 - x1, dy = y2 - y1, length2 = dx * dx + dy * dy;
      const u = length2 ? Math.min(1, Math.max(0, -(x1 * dx + y1 * dy) / length2)) : 0;
      const gap = Math.hypot(x1 + u * dx, y1 + u * dy);
      if (gap < bestDistance) { bestDistance = gap; best = path.cumulative[i - 1] + u * (path.cumulative[i] - path.cumulative[i - 1]); }
    }
    return best;
  });
}

/** Keeps the first of any stops closer than STOP_MERGE_METERS along the route. */
export function mergeStops(stops) {
  const sorted = [...stops].sort((a, b) => a.distance - b.distance), kept = [];
  for (const stop of sorted) if (!kept.length || stop.distance - kept.at(-1).distance >= STOP_MERGE_METERS) kept.push(stop);
  return kept;
}
