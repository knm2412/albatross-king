"""Turns maps from fetch.py and public height tiles into the course files the game reads.
   python3 courses.py <maps folder> <tiles folder> [name ...]
Outlines (c) OpenStreetMap contributors, ODbL. Heights: Terrain Tiles on AWS (Mapzen; USGS, SRTM, EU-DEM and others)."""
import json, math, os, re, struct, subprocess, sys, zlib, base64
maps, tiles = sys.argv[1], sys.argv[2]; only = sys.argv[3:]
here = os.path.dirname(os.path.abspath(__file__)); out = here + '/../Sources/GolfCore/Resources/courses'
PARK, DESERT, ISLANDS, LINKS = 0, 1, 2, 3
def P(s): return [int(c) for c in s]
# name, place, about, theme, trees, sea level (None when there is no sea), course tag, pars
C = {
 'augusta': ('Augusta National', 'Georgia, USA', 'Tall pines, fast greens, Amen Corner', PARK, 1, None, 'Augusta National', None),
 'standrews': ('St Andrews Old Course', 'Scotland', 'The home of golf', LINKS, 0, None, 'Old', None),
 'pebble': ('Pebble Beach', 'California, USA', 'Cliffs over the Pacific', LINKS, .55, 1.2, '?', P('454435344443454435')),
 'sawgrass': ('TPC Sawgrass', 'Florida, USA', 'The island green waits at 17', ISLANDS, .8, None, '?', P('453444435454344534')),
 'bethpage': ('Bethpage Black', 'New York, USA', 'Long, hard and proud of it', PARK, .9, None, 'Black', None),
 'carnoustie': ('Carnoustie', 'Scotland', 'The burn catches everyone', LINKS, .05, None, 'The Carnoustie Championship', None),
 'cypress': ('Cypress Point', 'California, USA', 'Dunes, forest and ocean', LINKS, .6, 1.2, '?', P('453455344544443344')),
 'countydown': ('Royal County Down', 'Northern Ireland', 'Gorse under the mountains', LINKS, .05, 0, 'Championship', None),
 'oakmont': ('Oakmont', 'Pennsylvania, USA', 'Church pews and glassy greens', PARK, .12, None, '?', None),
 'shinnecock': ('Shinnecock Hills', 'New York, USA', 'Wind over golden grass', LINKS, .12, None, '?', P('434454344434444534')),
 'pinehurst': ('Pinehurst No. 2', 'North Carolina, USA', 'Turtle-back greens in the pines', PARK, .7, None, '#2', None),
 'torrey': ('Torrey Pines South', 'California, USA', 'High above the sea', LINKS, .35, 0, '?', P('443445435434544345')),
 'whistling': ('Whistling Straits', 'Wisconsin, USA', 'A thousand bunkers by the lake', LINKS, .03, 176.8, 'Straits', None),
 'kiawah': ('Kiawah Ocean Course', 'South Carolina, USA', 'Marsh, dunes and sea wind', ISLANDS, .4, 0, '?', None),
 'harbour': ('Harbour Town', 'South Carolina, USA', 'Narrow lanes to the lighthouse', ISLANDS, 1, 0, '?', None),
 'turnberry': ('Turnberry Ailsa', 'Scotland', 'Along the rocks by the lighthouse', LINKS, .05, 0, 'Ailsa', None),
 'troon': ('Royal Troon', 'Scotland', 'Home of the Postage Stamp', LINKS, .04, 0, '?', P('444535434444434534')),
 'chambers': ('Chambers Bay', 'Washington, USA', 'One tree in a giant sandpit', LINKS, .01, 2.2, '?', None),
 'scottsdale': ('TPC Scottsdale', 'Arizona, USA', 'The loudest par 3 in golf', DESERT, .5, None, '?', P('445344344443545344')),
 'merion': ('Merion East', 'Pennsylvania, USA', 'Small, clever and old', PARK, .6, None, '?', None),
 'valderrama': ('Valderrama', 'Spain', 'Between the cork oaks', PARK, .8, None, '?', P('443543444453443454')),
 'melbourne': ('Royal Melbourne West', 'Australia', 'The boldest bunkers anywhere', LINKS, .5, None, 'West Course', None),
 'national': ('Le Golf National', 'France', 'Water on the last four', LINKS, .06, None, '?', P('435444435434454345')),
 'bandon': ('Bandon Dunes', 'Oregon, USA', 'Wild coast, wild wind', LINKS, .12, 0, '?', P('435443445443543445')),
 'baltusrol': ('Baltusrol Lower', 'New Jersey, USA', 'Two par 5s to finish', PARK, .7, None, '?', None),
 'bayhill': ('Bay Hill', 'Florida, USA', 'Water all the way home', ISLANDS, .6, None, '?', None),
 'eastlake': ('East Lake', 'Georgia, USA', 'Where the season ends', PARK, .6, None, '?', None),
 'quailhollow': ('Quail Hollow', 'North Carolina, USA', 'Survive the Green Mile', PARK, .7, None, '?', None),
 'riviera': ('Riviera', 'California, USA', 'A bunker inside the green', PARK, .6, None, '?', None),
 'colonial': ('Colonial', 'Texas, USA', 'Bends and big old trees', PARK, .7, None, '?', None),
 'riverhighlands': ('TPC River Highlands', 'Connecticut, USA', 'A lake inside the last four', PARK, .6, None, '?', None),
 'medinah': ('Medinah No. 3', 'Illinois, USA', 'Par 3s across the lake', PARK, .9, None, 'Medinah 3', None),
 'congressional': ('Congressional Blue', 'Maryland, USA', 'Big hills, big greens', PARK, .5, None, 'Blue at Congressional', None),
 'doral': ('Doral Blue Monster', 'Florida, USA', 'The 18th eats scorecards', ISLANDS, .4, None, '?', None),
 'wingedfoot': ('Winged Foot West', 'New York, USA', 'Deep bunkers, wild greens', PARK, .6, None, '?', None),
 'oakhill': ('Oak Hill East', 'New York, USA', 'A creek and thick rough', PARK, .5, None, '?', None),
 'olympic': ('Olympic Club Lake', 'California, USA', 'Slopes that push you away', PARK, .9, None, '?', None),
 'harding': ('TPC Harding Park', 'California, USA', 'Cypress trees by the lake', PARK, .7, None, '?', P('443544435535444434')),
 'hazeltine': ('Hazeltine National', 'Minnesota, USA', 'Long, with lakes', PARK, .5, None, '?', P('445344534454345434')),
 'muirfieldvillage': ('Muirfield Village', 'Ohio, USA', 'Creeks on nearly every hole', PARK, .7, None, '?', P('444354534453445344')),
 'brookline': ('Brookline Main', 'Massachusetts, USA', 'Rocks and tiny greens', PARK, .7, None, '?', None),
 'spyglass': ('Spyglass Hill', 'California, USA', 'From the dunes into the pines', LINKS, .9, 1.2, '?', None),
 'pacificdunes': ('Pacific Dunes', 'Oregon, USA', 'Cliff tops and blowouts', LINKS, .1, 0, '?', None),
 'oldmac': ('Old Macdonald', 'Oregon, USA', 'Giant greens in the dunes', LINKS, .04, 0, 'Old Macdonald', None),
 'pgawest': ('PGA West Stadium', 'California, USA', 'Built to scare the pros', DESERT, .4, None, '?', P('444353454454344534')),
 'stgeorges': ("St George's", 'Canada', 'Valleys and bold bunkers', PARK, .8, None, '?', P('443443544434454344')),
 'birkdale': ('Royal Birkdale', 'England', 'Flat lanes between tall dunes', LINKS, .05, 0, '?', P('444345344443435454')),
 'liverpool': ('Royal Liverpool', 'England', 'Out of bounds inside the course', LINKS, .03, 0, '?', P('444453443544345435')),
 'wentworth': ('Wentworth West', 'England', 'Woods and heather', PARK, .85, None, 'West Course', None),
 'sunningdale': ('Sunningdale Old', 'England', 'Heather under the pines', PARK, .7, None, 'Sunningdale Old Course', None),
 'muirfield': ('Muirfield', 'Scotland', 'Two loops, wind from everywhere', LINKS, .06, 0, 'Muirfield', None),
 'kingsbarns': ('Kingsbarns', 'Scotland', 'Every hole sees the sea', LINKS, .05, 0, '?', None),
 'gleneagles': ("Gleneagles King's", 'Scotland', 'Ridges under the Highlands', LINKS, .35, None, "The King's", None),
 'portrush': ('Royal Portrush', 'Northern Ireland', 'Calamity Corner drops away', LINKS, .04, 0, 'Dunluce', None),
 'ballybunion': ('Ballybunion Old', 'Ireland', 'Greens on the cliff edge', LINKS, .03, 0, '?', P('443554434443533544')),
 'lahinch': ('Lahinch Old', 'Ireland', 'Blind shots over the dunes', LINKS, .03, 2.0, 'Old Course', None),
 'kingstonheath': ('Kingston Heath', 'Australia', 'Sand, sand and more sand', LINKS, .5, None, '?', P('444434544345453444')),
}
# Where several courses share one map: the hole names that belong, or names that do not.
PICK = dict(brookline='Main', oakhill='East', olympic='Lakes', pacificdunes='Pacific Dunes', doral='Blue Monster', spyglass='.', wingedfoot='.', harding='^$')
FROM = dict(oldmac='pacificdunes')
PAR = {('brookline', 2): 4}

# the hole everybody knows
STAR = dict(baltusrol=4, bayhill=18, eastlake=9, quailhollow=17, riviera=10, colonial=5, riverhighlands=17, medinah=13, congressional=18, doral=18, wingedfoot=10, oakhill=13, olympic=18, harding=18, hazeltine=16, muirfieldvillage=12, brookline=17, spyglass=4, pacificdunes=13, oldmac=7, pgawest=17, stgeorges=3, birkdale=12, liverpool=17, wentworth=18, sunningdale=5, muirfield=13, kingsbarns=12, gleneagles=5, portrush=16, ballybunion=11, lahinch=4, kingstonheath=15, augusta=12, standrews=17, pebble=7, sawgrass=17, bethpage=4, carnoustie=18, cypress=16, countydown=9, oakmont=3, shinnecock=14, pinehurst=5, torrey=3, whistling=17, kiawah=17, harbour=18, turnberry=9, troon=8, chambers=15, scottsdale=16, merion=18, valderrama=17, melbourne=5, national=18, bandon=16)
# ---- heights
cache = {}
def png(b):
    at, w, h, data, kind = 8, 0, 0, b'', 2
    while at < len(b):
        n, t = struct.unpack('>I4s', b[at:at + 8]); d = b[at + 8:at + 8 + n]; at += 12 + n
        if t == b'IHDR': w, h, _, kind = struct.unpack('>IIBB', d[:10])
        if t == b'IDAT': data += d
    raw, ch = zlib.decompress(data), {2: 3, 6: 4}[kind]; row = w * ch; prev = bytearray(row); rows = []
    for y in range(h):
        f = raw[y * (row + 1)]; r = bytearray(raw[y * (row + 1) + 1:(y + 1) * (row + 1)])
        if f == 1:
            for i in range(ch, row): r[i] = (r[i] + r[i - ch]) & 255
        elif f == 2:
            for i in range(row): r[i] = (r[i] + prev[i]) & 255
        elif f == 3:
            for i in range(row): r[i] = (r[i] + ((r[i - ch] if i >= ch else 0) + prev[i]) // 2) & 255
        elif f == 4:
            for i in range(row):
                a = r[i - ch] if i >= ch else 0; b_ = prev[i]; c = prev[i - ch] if i >= ch else 0; p = a + b_ - c; pa, pb, pc = abs(p - a), abs(p - b_), abs(p - c)
                r[i] = (r[i] + (a if pa <= pb and pa <= pc else b_ if pb <= pc else c)) & 255
        rows.append([r[i * ch] * 256 + r[i * ch + 1] + r[i * ch + 2] / 256 - 32768 for i in range(w)]); prev = r
    return rows
def tile(z, x, y):
    k = (z, x, y)
    if k not in cache:
        f = f'{tiles}/{z}-{x}-{y}.png'
        if not os.path.exists(f):
            for _ in range(3):
                if subprocess.run(['curl', '-sSf', '-m', '30', '-A', 'golf-map-reader/1.0', '-o', f, f'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png']).returncode == 0: break
        cache[k] = png(open(f, 'rb').read())
    return cache[k]
def height(z, la, lo):
    n = 256 * 2 ** z; x = (lo + 180) / 360 * n - .5; r = math.radians(la); y = (1 - math.asinh(math.tan(r)) / math.pi) / 2 * n - .5; i, j = math.floor(x), math.floor(y); u, v = x - i, y - j
    def q(a, b): return tile(z, a // 256, b // 256)[b % 256][a % 256]
    return (q(i, j) * (1 - u) + q(i + 1, j) * u) * (1 - v) + (q(i, j + 1) * (1 - u) + q(i + 1, j + 1) * u) * v

# ---- shapes
def simple(p, e):
    if len(p) < 3: return p
    a, b = p[0], p[-1]; dx, dy = b[0] - a[0], b[1] - a[1]; l = math.hypot(dx, dy); m, k = 0, 0
    for i in range(1, len(p) - 1):
        d = abs((p[i][0] - a[0]) * dy - (p[i][1] - a[1]) * dx) / l if l > 1e-6 else math.dist(p[i], a)
        if d > m: m, k = d, i
    return simple(p[:k + 1], e)[:-1] + simple(p[k:], e) if m > e else [a, b]
def inside(p, q):
    r, l = False, p[-1]
    for c in p:
        if (c[1] > q[1]) != (l[1] > q[1]) and q[0] < (l[0] - c[0]) * (q[1] - c[1]) / (l[1] - c[1]) + c[0]: r = not r
        l = c
    return r
def seg(q, a, b): dx, dy = b[0] - a[0], b[1] - a[1]; t = max(0, min(1, ((q[0] - a[0]) * dx + (q[1] - a[1]) * dy) / (dx * dx + dy * dy + 1e-9))); return math.hypot(q[0] - a[0] - t * dx, q[1] - a[1] - t * dy)
def off(p, q): return min(seg(q, p[i - 1], p[i]) for i in range(len(p)))
def mid(p): return (sum(q[0] for q in p) / len(p), sum(q[1] for q in p) / len(p))
def join(ways):     # the pieces of a relation's outline, end to end
    rings, ways = [], [list(w) for w in ways]
    while ways:
        r = ways.pop()
        while r[0] != r[-1]:
            for i, w in enumerate(ways):
                if w[0] == r[-1]: r += w[1:]; break
                if w[-1] == r[-1]: r += w[::-1][1:]; break
            else: break
            ways.pop(i)
        rings.append(r)
    return rings

for key, (name, place, about, theme, trees, sea, tag, pars) in C.items():
    if only and key not in only: continue
    D = json.load(open(f'{maps}/{FROM.get(key, key)}.json'))['elements']; kinds = {k: [] for k in ('hole', 'green', 'fairway', 'bunker', 'tee', 'water', 'isle', 'wood')}; pts = [g for e in D if e.get('tags', {}).get('golf') == 'hole' for g in e['geometry']]
    la0, lo0 = sum(g['lat'] for g in pts) / len(pts), sum(g['lon'] for g in pts) / len(pts); my = 111132.0; mx = 111320 * math.cos(math.radians(la0))
    def xy(g): return ((g['lon'] - lo0) * mx, (g['lat'] - la0) * my)
    def up(e, n, z=14): return height(z, la0 + n / my, lo0 + e / mx) - (sea or 0)
    for e in D:
        t = e.get('tags', {}); g = t.get('golf'); k = {'green': 'green', 'fairway': 'fairway', 'bunker': 'bunker', 'tee': 'tee', 'water_hazard': 'water', 'lateral_water_hazard': 'water', 'hole': 'hole'}.get(g) or ('water' if t.get('natural') == 'water' else 'wood' if t.get('natural') == 'wood' or t.get('landuse') == 'forest' else None)
        if t.get('waterway') and e['type'] == 'way' and 'tunnel' not in t:      # a burn: a line made into a ribbon
            l = simple([xy(q) for q in e['geometry']], .5); L, R = [], []
            for i, p in enumerate(l):
                a, b = l[max(i - 1, 0)], l[min(i + 1, len(l) - 1)]; d = math.dist(a, b) or 1; w = 2.0; L.append((p[0] - (b[1] - a[1]) / d * w, p[1] + (b[0] - a[0]) / d * w)); R.append((p[0] + (b[1] - a[1]) / d * w, p[1] - (b[0] - a[0]) / d * w))
            if len(l) > 1: kinds['water'].append(L + R[::-1] + L[:1])
            continue
        if not k: continue
        if e['type'] == 'relation':
            W = lambda role: [[xy(q) for q in m['geometry']] for m in e['members'] if m.get('geometry') and m.get('role') == role]
            for r in join(W('outer')): kinds[k].append(r)
            if k == 'water': kinds['isle'] += join(W('inner'))
        elif k == 'hole': kinds['hole'].append((t, [xy(q) for q in e['geometry']]))
        elif len(e['geometry']) > 3: kinds[k].append([xy(q) for q in e['geometry']])
    kinds['water'] = [p for p in kinds['water'] if max(max(q[k] for q in p) - min(q[k] for q in p) for k in (0, 1)) < 1600]      # the sea itself comes from the heights
    # Which 18 lines belong to this course: the right pars, and each tee close to the green before it.
    can = [[] for _ in range(18)]
    for t, l in kinds['hole']:
        n = t.get('golf:course:name') or t.get('course:name') or t.get('golf:course') or t.get('course') or '?'; ref = t.get('ref', '')
        if tag == '#2':
            m = re.match(r'(\d+) - #2$', ref)
            if not m: continue
            ref = m[1]
        elif n != tag and not (key == 'harbour' or key == 'portrush' and t.get('name') == 'Curran Point'): continue
        if key in PICK and not re.search(PICK[key], t.get('name', '')): continue
        if key == 'hazeltine' and sum(math.dist(a, b) for a, b in zip(l, l[1:])) < 110: continue
        if key == 'harbour' and n != '?': continue
        if key == 'troon' and not ref.isdigit(): continue
        m = re.search(r'(\d+)[WE]?$', ref)
        if not m or not 1 <= int(m[1]) <= 18: continue
        i = int(m[1]) - 1; par = int(t['par']) if t.get('par', '').isdigit() else None
        par = PAR.get((key, i + 1), par)
        if pars and par and par != pars[i]: continue
        # Drawn from the tee to the green.
        near = lambda q: min((off(g, q) if not inside(g, q) else 0 for g in kinds['green']), default=999)
        if near(l[0]) < min(near(l[-1]) - 5, 25): l = l[::-1]
        can[i].append((par or (pars and pars[i]), t.get('name', ''), l))
    if any(not c for c in can): print(key, 'is missing', [i + 1 for i, c in enumerate(can) if not c], flush=True); continue
    best = [(0, [c]) for c in can[0]]
    for i in range(1, 18): best = [min(((s + min(math.dist(p[-1][2][-1], c[2][0]), 600), p + [c]) for s, p in best), key=lambda q: q[0]) for c in can[i]]
    walk, line = min(best, key=lambda q: q[0]); holes = []
    for i, (par, title, l) in enumerate(line):
        G = min(kinds['green'], key=lambda g: 0 if inside(g, l[-1]) else off(g, l[-1])); gap = 0 if inside(G, l[-1]) else off(G, l[-1])
        if gap > 40: print(key, i + 1, 'no green', round(gap)); G = [(l[-1][0] + 13 * math.cos(a / 3), l[-1][1] + 13 * math.sin(a / 3)) for a in range(19)]
        if not inside(G, l[-1]): l = l[:-1] + [mid(G)]
        l = simple(l, 1.0); a, b = l[0], l[1]; far = [a]; turn = math.atan2(b[0] - a[0], b[1] - a[1]); s, c = math.sin(turn), math.cos(turn)
        def loc(q): x, y = q[0] - a[0], q[1] - a[1]; return (x * c - y * s, x * s + y * c)
        L = [loc(q) for q in l]; x1, x2, f1, f2 = min(q[0] for q in L) - 122, max(q[0] for q in L) + 122, -76, max(q[1] for q in L) + 100
        def take(ps, e=.3, skip=None):
            r = []
            for p in ps:
                if p is skip: continue
                q = [loc(v) for v in p]
                if max(v[0] for v in q) < x1 or min(v[0] for v in q) > x2 or max(v[1] for v in q) < f1 or min(v[1] for v in q) > f2: continue
                q = simple(q[:len(q) // 2 + 1], e)[:-1] + simple(q[len(q) // 2:], e)      # closed, so cut in two first
                r.append([round(v * 10) for w in q for v in w])
            return r
        def way(q): return min(seg(q, l[k - 1], l[k]) for k in range(1, len(l)))
        fair = take(kinds['fairway'], .5)
        if par > 3 and not any(any(way(v) < 14 for v in p) or any(inside(p, l[k]) for k in range(1, len(l))) for p in kinds['fairway']):
            print(key, i + 1, 'no fairway, made one'); side = [], []
            total = sum(math.dist(L[k - 1], L[k]) for k in range(1, len(L))); at = 0
            for k in range(1, len(L)):
                d = math.dist(L[k - 1], L[k]); ux, uy = (L[k][0] - L[k - 1][0]) / d, (L[k][1] - L[k - 1][1]) / d
                for t in range(0, int(d), 20):
                    if at + t > 80: x, y = L[k - 1][0] + ux * t, L[k - 1][1] + uy * t; side[0].append((x + uy * 15, y - ux * 15)); side[1].append((x - uy * 15, y + ux * 15))
                at += d
            fair.append([round(v * 10) for q in side[0] + side[1][::-1] for v in q])
        fair += take([g for g in kinds['green'] if g is not G])
        # One water level a hole: the nearest pond that lies below the line of play, and any others as high.
        ps = [(min(way(v) for v in p), sorted(up(*v) for v in p[::max(len(p) // 24, 1)])) for p in kinds['water']]; ps = [(d, q[len(q) // 4] - .35, p) for (d, q), p in zip(ps, kinds['water'])]
        low = min([up(*v) for v in l] + [up(l[k - 1][0] + (l[k][0] - l[k - 1][0]) * t / 9, l[k - 1][1] + (l[k][1] - l[k - 1][1]) * t / 9) for k in range(1, len(l)) for t in range(10)]); level = None
        if sea is not None: wet = [p for d, h, p in ps if h < 7]
        else:
            ok = sorted((q for q in ps if q[0] < 75 and q[1] < low + 1.5), key=lambda q: q[0]); wet = []
            if ok: level = min(ok[0][1], low - .4); wet = [p for d, h, p in ps if abs(h - ok[0][1]) < 1.6 and d < 200]
        holes.append(dict(name=re.sub(r'^.*(Trou|Hole) ?n?°?\s*\d+$', f'Hole {i + 1}', title or f'Hole {i + 1}')[:22], par=par, at=[round(a[0], 1), round(a[1], 1)], turn=round(turn, 5), path=[[round(q[0], 1), round(q[1], 1)] for q in L], green=take([G])[0], fair=fair, tees=take(kinds['tee']), bunkers=take(kinds['bunker'], .2), water=take(wet), isles=take(kinds['isle']), woods=take(kinds['wood'], 2.5), level=None if level is None else round(level, 2)))
    E = [q for h in line for q in h[2]]; e0, e1, n0, n1 = min(q[0] for q in E) - 190, max(q[0] for q in E) + 190, min(q[1] for q in E) - 190, max(q[1] for q in E) + 190
    def grid(e0, e1, n0, n1, step, z):
        w, h = int((e1 - e0) / step) + 2, int((n1 - n0) / step) + 2; k = step / 3
        v = [int(round(max(-3000, min(3000, sum(up(e0 + i * step + a, n0 + j * step + b, z) for a, b in ((0, 0), (k, k), (-k, k), (k, -k), (-k, -k))) / 5)) * 10)) for j in range(h) for i in range(w)]
        return dict(e0=round(e0, 1), n0=round(n0, 1), step=step, w=w, h=h, cm=base64.b64encode(struct.pack(f'<{w * h}h', *v)).decode())
    land = dict(fine=grid(e0, e1, n0, n1, 10, 14), far=grid(e0 - 2000, e1 + 2000, n0 - 2000, n1 + 2000, 60, 12))
    os.makedirs(out, exist_ok=True); f = f'{out}/{list(C).index(key):02d}-{key}.json'; json.dump(dict(name=name, place=place, about=about, theme=theme, trees=trees, sea=sea is not None, star=STAR.get(key, 1), land=land, holes=holes), open(f, 'w'), separators=(',', ':'), ensure_ascii=False)
    print(key, 'par', sum(h['par'] for h in holes), 'yards', round(sum(sum(math.dist(h['path'][k - 1], h['path'][k]) for k in range(1, len(h['path']))) for h in holes) / .9144), 'walk', round(walk), 'size', os.path.getsize(f) // 1024, 'KB', 'ponds', sum(1 for h in holes if h['water']), flush=True)
