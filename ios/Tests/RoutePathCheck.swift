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
assert(near(path.duration, path.distance / (45 * 0.44704)), "45 mph")
assert(RoutePath([.init(latitude: 1, longitude: 1)]) == nil, "needs two points")
assert(RoutePath([.init(latitude: 1, longitude: 1), .init(latitude: 1, longitude: 1)]) == nil, "needs a metre of distance")
print("RoutePath checks passed")
