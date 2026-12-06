// Self-check for RoutePath. Run: ios/Tests/run.sh
import CoreLocation

func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-6) -> Bool { abs(a - b) < tolerance }

let path = RoutePath([.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 0.01), .init(latitude: 0.01, longitude: 0.01)])!
let leg = path.cumulative[1]
let leg2 = path.distance - leg
assert(leg > 1100 && leg2 > 1100 && path.cumulative.count == 3, "two ~1.1 km legs")
assert(near(path.point(at: 0).longitude, 0) && near(path.point(at: -5).latitude, 0), "clamps at start")
assert(near(path.point(at: leg / 2).longitude, 0.005, 1e-5), "midpoint of first leg")
assert(near(path.point(at: leg).longitude, 0.01) && near(path.point(at: leg).latitude, 0), "exact vertex")
assert(near(path.point(at: leg + leg2 / 2).latitude, 0.005, 1e-5), "midpoint of second leg")
assert(near(path.point(at: 1e9).latitude, 0.01), "clamps at end")
assert(RoutePath([.init(latitude: 1, longitude: 1)]) == nil, "needs two points")
assert(RoutePath([.init(latitude: 1, longitude: 1), .init(latitude: 1, longitude: 1)]) == nil, "needs a metre of distance")

// Drive timeline: mirrors the desktop test in tests/routing.test.mjs.
let half = { 0.5 }
let flat = Drive.buildTimeline(distance: 1000, speedAt: { _ in 10 }, random: half)
let turning = Drive.buildTimeline(distance: 1000, speedAt: { _ in 10 }, slowZones: [.init(distance: 500, speed: 3)], random: half)
let stopping = Drive.buildTimeline(distance: 1000, speedAt: { _ in 10 }, stops: [.init(distance: 500, seconds: 20)], random: half)
assert(flat.duration > 1000 / 10.25 && flat.duration < 1000 / 10.25 + 15, "about the road speed plus acceleration")
assert(turning.duration > flat.duration + 2, "the turn costs time")
assert(stopping.duration > flat.duration + 22, "the stop adds its wait plus braking and pulling away")
var previous = -1.0
for s in stride(from: 0.0, through: stopping.duration, by: 0.5) { let d = Drive.distance(stopping, at: s); assert(d >= previous); previous = d }
assert(Drive.distance(stopping, at: 1e9) == 1000)
let waitStart = stopping.t[stopping.d.firstIndex(of: 500)!]
assert(near(Drive.distance(stopping, at: waitStart + 10), 500, 1e-9), "still waiting at the stop")
let located = Drive.locate([.init(latitude: 0.00005, longitude: 0.005), .init(latitude: 0.01, longitude: 0.005)], on: path)
assert(located[0] != nil && near(located[0]!, CLLocation(latitude: 0, longitude: 0).distance(from: CLLocation(latitude: 0, longitude: 0.005)), 2) && located[1] == nil, "near the road only")
assert(Drive.merge([("stop", 100), ("stop", 110), ("traffic_signals", 400)]).count == 2, "merges one junction")
print("RoutePath and Drive checks passed")
