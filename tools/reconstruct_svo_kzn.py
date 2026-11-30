"""Reconstruct a take-off from Sheremetyevo towards Kazan (not a recording).

Open ADS-B networks do not cover Russia, so the track is built from simple
flight physics: runway 06R threshold and true heading, a 34-second ground roll
to about 150 kt, climb at 2400 ft/min, a right turn to 120 degrees, then a
left turn onto 085 degrees, roughly the initial bearing to Kazan.

    python3 tools/reconstruct_svo_kzn.py track.json
    python3 tools/import_track.py track.json
"""
import json, math, sys

lat, lon = 55.9659, 37.3868          # approximate 06R threshold
hdg = 70.0                           # runway true heading


def step(lat, lon, dist, hdg):
    n = dist * math.cos(math.radians(hdg))
    e = dist * math.sin(math.radians(hdg))
    return lat + n / 111320.0, lon + e / (111320.0 * math.cos(math.radians(lat)))


pts, alt, v, dt, t = [], 0.0, 0.0, 0.5, -6.0
while t <= 200.0:
    if t < 0:
        v = 0.0                                  # lined up, brakes on
    elif t < 34:
        v = min(v + 2.25 * dt, 77)               # ground roll, m/s
    else:
        v = min(77 + (t - 34) * 0.22, 112)
    if t >= 34:
        alt += (2400 if t < 150 else 1800) / 60 * dt
    if 72 <= t < 100:
        hdg = min(120.0, hdg + 1.8 * dt)         # right turn
    elif 122 <= t < 146:
        hdg = max(85.0, hdg - 1.5 * dt)          # left turn towards Kazan
    lat, lon = step(lat, lon, v * dt, hdg)
    pts.append([round(t, 1), lat, lon, round(alt), round(hdg, 1)])
    t += dt

meta = {"callsign": "МОСКВА → КАЗАНЬ", "route": "ВЫЛЕТ ИЗ ШЕРЕМЕТЬЕВО",
        "date": "РЕКОНСТРУКЦИЯ ВЗЛЁТА", "source": "РЕЛЬЕФ: MAPZEN TERRAIN TILES",
        "tag": "SVO-KZN", "runway_label": "ШЕРЕМЕТЬЕВО · ПОЛОСА 06 · РЕКОНСТРУКЦИЯ",
        "runway": [55.9659, 37.3868, 70.0, 3700.0, 60.0]}
json.dump({"meta": meta, "points": pts}, open(sys.argv[1], "w"), ensure_ascii=False)
