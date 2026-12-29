"""Downloads the maps that courses.py turns into holes. Map data (c) OpenStreetMap contributors, ODbL.
   python3 fetch.py <folder>"""
import json, sys, time, subprocess, os
P = {  # name: lat, lon, half size in degrees of latitude
 'standrews': (56.350, -2.8125, .012), 'pebble': (36.566, -121.938, .019), 'augusta': (33.502, -82.021, .010), 'sawgrass': (30.1975, -81.394, .010), 'bethpage': (40.746, -73.448, .016),
 'torrey': (32.900, -117.248, .013), 'pinehurst': (35.188, -79.468, .014), 'carnoustie': (56.497, -2.722, .012), 'countydown': (54.219, -5.882, .012), 'oakmont': (40.526, -79.827, .011),
 'shinnecock': (40.894, -72.440, .011), 'kiawah': (32.613, -80.022, .024), 'whistling': (43.850, -87.733, .015), 'harbour': (32.136, -80.808, .012), 'turnberry': (55.320, -4.835, .014),
 'troon': (55.530, -4.645, .015), 'chambers': (47.202, -122.573, .011), 'scottsdale': (33.641, -111.910, .012), 'merion': (40.000, -75.314, .010), 'cypress': (36.580, -121.970, .010),
 'valderrama': (36.284, -5.327, .011), 'melbourne': (-37.970, 145.030, .012), 'national': (48.754, 2.076, .012), 'bandon': (43.189, -124.394, .016),
 'wingedfoot': (40.958, -73.757, .012), 'baltusrol': (40.705, -74.327, .013), 'oakhill': (43.113, -77.532, .012), 'southernhills': (36.071, -95.956, .011), 'muirfieldvillage': (40.139, -83.141, .012), 'eastlake': (33.743, -84.302, .010),
 'bayhill': (28.460, -81.507, .013), 'riviera': (34.049, -118.501, .010), 'olympic': (37.709, -122.494, .012), 'harding': (37.724, -122.493, .010), 'spyglass': (36.586, -121.957, .012), 'quailhollow': (35.117, -80.850, .012),
 'congressional': (38.998, -77.178, .013), 'medinah': (41.965, -88.050, .015), 'erinhills': (43.247, -88.388, .013), 'hazeltine': (44.832, -93.590, .012), 'brookline': (42.312, -71.150, .012), 'colonial': (32.718, -97.372, .010),
 'birkdale': (53.622, -3.033, .013), 'liverpool': (53.376, -3.190, .012), 'stgeorges': (51.273, 1.367, .014), 'lytham': (53.750, -3.015, .011), 'muirfield': (56.043, -2.821, .012), 'portrush': (55.200, -6.635, .014),
 'ballybunion': (52.510, -9.675, .015), 'lahinch': (52.934, -9.345, .013), 'wentworth': (51.400, -0.590, .015), 'sunningdale': (51.385, -0.627, .014), 'gleneagles': (56.285, -3.748, .015), 'kingsbarns': (56.297, -2.650, .013),
 'dornoch': (57.881, -4.018, .014), 'pgawest': (33.650, -116.255, .015), 'pacificdunes': (43.198, -124.394, .012), 'kingstonheath': (-37.955, 145.088, .012), 'doral': (25.813, -80.339, .012), 'riverhighlands': (41.627, -72.638, .012)}
out = sys.argv[1]; os.makedirs(out, exist_ok=True)
hosts = ['https://overpass-api.de/api/interpreter', 'https://overpass.kumi.systems/api/interpreter']
for n, (la, lo, r) in P.items():
    if sys.argv[2:] and n not in sys.argv[2:]: continue
    f = f'{out}/{n}.json'
    if os.path.exists(f): continue
    import math
    w = r / math.cos(math.radians(la)); b = f'{la-r},{lo-w},{la+r},{lo+w}'
    q = f'[out:json][timeout:50];(way["golf"]({b});relation["golf"]({b});way["natural"~"water|coastline|wood|beach|sand"]({b});way["landuse"="forest"]({b});relation["natural"="water"]({b});way["waterway"~"stream|river"]({b}););out geom;'
    for k in range(4):
        d = subprocess.run(['curl', '-sS', '-m', '60', '-A', 'golf-map-reader/1.0', '--data-urlencode', 'data=' + q, hosts[k % 2]], capture_output=True).stdout
        try:
            j = json.loads(d); assert j['elements']; open(f, 'wb').write(d); holes = [e for e in j['elements'] if e.get('tags', {}).get('golf') == 'hole']
            c = {}
            for e in j['elements']: t = e.get('tags', {}); x = t.get('golf') or t.get('natural') or t.get('landuse'); c[x] = c.get(x, 0) + 1
            print(n, len(holes), {k: c.get(k, 0) for k in ('green', 'fairway', 'bunker', 'tee', 'water_hazard', 'lateral_water_hazard', 'water', 'coastline', 'wood')}, flush=True); break
        except Exception as e: print(n, 'retry', type(e).__name__, d[:80], flush=True); time.sleep(8)
    time.sleep(2)
