#!/usr/bin/python3
"""Makes the browser version's Swift out of the Mac game's own files, so both always play the same golf."""
import re,sys,os,json,struct,gzip,base64,shutil
here=os.path.dirname(os.path.abspath(__file__));S=here+'/../Sources/';out=sys.argv[1];os.makedirs(out,exist_ok=True)
def read(p):return open(S+p).read()
def must(s,a,b,n=1):
    assert s.count(a)>=1,('not found',a[:80]);return s.replace(a,b)
files={n:read(n) for n in ['GolfCore/Basics.swift','GolfCore/Courses.swift','GolfCore/Hole.swift','GolfCore/Real.swift','GolfCore/Ball.swift','GolfCore/Swing.swift','GolfCore/Match.swift','GolfCore/Shop.swift','PinHigh/Math.swift','PinHigh/Models.swift','PinHigh/Clubs.swift','PinHigh/Game.swift','PinHigh/Bot.swift']}
R=read('GolfCore/Real.swift');R=R[R.index('/// One hole as it was surveyed'):R.index('extension Course {')];R=re.sub(r'struct RealCourse: Decodable.*\n','',R).replace('struct RealHole: Decodable','struct RealHole');files['GolfCore/Real.swift']=R
C=files['GolfCore/Courses.swift'];C=must(C,'public static let all: [Course] = real','public static func order(_ real: [Course]) -> [Course] { real');C=must(C,'.map(\\.element)\n','.map(\\.element) }\n    nonisolated(unsafe) public static var all: [Course] = []\n');files['GolfCore/Courses.swift']=C
s=files['GolfCore/Shop.swift'];files['GolfCore/Shop.swift']='\n'.join(l for l in s.split('\n') if 'Calendar' not in l)
files['GolfCore/Basics.swift']=must(files['GolfCore/Basics.swift'],'Double(1 << 53)','9007199254740992.0')      # whole numbers are 32 bits here
s=files['GolfCore/Match.swift'];s=re.sub(r'let t = String\(s\.unicodeScalars\.filter.*?\.whitespaces\);','let t = tidy(s);',s);files['GolfCore/Match.swift']=s
s=files['GolfCore/Real.swift'];files['GolfCore/Real.swift']=must(s,'SIMD2<Float>(Float(Double(s[$0]) / 10 + bend.at(Double(s[$0 + 1]) / 10) - x0), Float(-Double(s[$0 + 1]) / 10 - z0))','{ (k: Int) -> SIMD2<Float> in let f = Double(s[k + 1]) / 10, x: Double = Double(s[k]) / 10 + bend.at(f) - x0, y: Double = -f - z0; return SIMD2<Float>(Float(x), Float(y)) }($0)')
s=files['PinHigh/Models.swift'];files['PinHigh/Models.swift']=s[:s.index('/// Pictures made in code')]
# A hole can be built by a helper and handed over, so the picture never stops.
s=files['GolfCore/Hole.swift'];s=must(s,'    /// `seed` moves the pin.','''    init(ready q: inout Reader, _ spec: HoleSpec, _ theme: Theme, seed: Int) {
        self.spec = spec; self.theme = theme; self.seed = seed; salt = q.int(); wild = q.int(); line = (0..<q.int()).map { _ in (p: V2(q.num(), q.num()), s: q.num(), h: q.num()) }; length = q.num(); x0 = q.num(); z0 = q.num(); nx = q.int(); nz = q.int(); water = q.num(); pin = q.v3(); tee = q.v3(); base = q.num(); spin = (c: q.num(), s: q.num()); greenMid = V2(q.num(), q.num()); greenH = q.num(); teeH = q.num(); tilt = V2(q.num(), q.num())
        if q.int() == 1 { gate = Gate(shape: Shape(back: q.num(), through: q.num()), club: q.int(), heading: q.num(), target: q.v3()) }
        trees = (0..<q.int()).map { _ in Tree(x: q.num(), y: q.num(), z: q.num(), size: q.num(), kind: q.int(), turn: q.num(), tint: q.num()) }; ground = q.floats(); slopeX = q.floats(); slopeZ = q.floats(); fields = (0..<q.int()).map { _ in Field(v: q.floats()) }; sort()
    }
    func pack(_ w: inout Writer) {
        w.int(salt); w.int(wild); w.int(line.count); for l in line { w.num(l.p.x); w.num(l.p.y); w.num(l.s); w.num(l.h) }; w.num(length); w.num(x0); w.num(z0); w.int(nx); w.int(nz); w.num(water); w.v3(pin); w.v3(tee); w.num(base); w.num(spin.c); w.num(spin.s); w.num(greenMid.x); w.num(greenMid.y); w.num(greenH); w.num(teeH); w.num(tilt.x); w.num(tilt.y)
        w.int(gate == nil ? 0 : 1); if let g = gate { w.num(g.shape.back); w.num(g.shape.through); w.int(g.club); w.num(g.heading); w.v3(g.target) }
        w.int(trees.count); for t in trees { w.num(t.x); w.num(t.y); w.num(t.z); w.num(t.size); w.int(t.kind); w.num(t.turn); w.num(t.tint) }; w.floats(ground); w.floats(slopeX); w.floats(slopeZ); w.int(fields.count); for f in fields { w.floats(f.v) }
    }
    /// `seed` moves the pin.''');files['GolfCore/Hole.swift']=s
files['GolfCore/Real.swift']=must(files['GolfCore/Real.swift'],'static let most: Float = 40\n','static let most: Float = 40\n    init(v: [Float]) { self.v = v }\n')
s=files['PinHigh/Game.swift'];i=s.index('    private func fetch(_ k: Int)');j=s.index('    private func go(_ p: Phase)');s=s[:i]+'''    private func fetch(_ k: Int) { guard k < match.count, coming[k] == nil, making.insert(k).inserted else { return }; wanted.append(k) }
    var wanted: [Int] = []
    func deliver(_ k: Int, _ g: Stage) { coming[k] = g; making.remove(k) }
'''+s[j:];files['PinHigh/Game.swift']=s
r=read('PinHigh/Renderer.swift');a=r.index('struct Inst');b=r.index('/// How finely to draw');c=r.index('/// What to draw this frame');d=r.index('final class Renderer');files['PinHigh/Draw.swift']=r[a:b]+r[c:d]
# The stage's arrays, worked out by the same lines, without the graphics card.
a=r.index('        // Edges of everything twice a metre');b=r.index('        func tex(_ f: MTLPixelFormat');c=r.index('        // The country beyond');d=r.index('        plants = all');P=r[a:b].replace('Float16','Float')+'        edges = A; soil = B\n'+r[c:d]
P=P.replace('outer = nil; outerCount = 0','outer = []');P=re.sub(r'outerCount = m\.v\.count; outer = d\.makeBuffer\(.*?\.storageModeShared\)','outer = m.v',P);files['PinHigh/Stage.swift']='''final class Stage {
    let hole: Hole, edges: [Float], soil: [Float], outer: [Vert], plants: [[Inst]], light: Light
    init(_ h: Hole) {
        hole = h; light = Light.of(h.theme); let nx = h.nx, nz = h.nz
'''+P+'''        plants = all
    }
    init(ready q: inout Reader, _ h: Hole) { hole = h; light = Light.of(h.theme); edges = q.raw(); soil = q.raw(); outer = q.raw(); plants = (0..<6).map { _ in q.raw() } }
    func pack(_ w: inout Writer) { hole.pack(&w); w.raw(edges); w.raw(soil); w.raw(outer); for p in plants { w.raw(p) } }
}
'''
for n,s in files.items():
    s=re.sub(r'^import \w+\n','',s,flags=re.M);open(out+'/'+os.path.basename(n),'w').write('import WASILibc\n'+s)
for n in os.listdir(here+'/src'):shutil.copy(here+'/src/'+n,out)

# Courses: numbers instead of text, one small file each.
PLACES=re.findall(r"'([^']+)'",re.search(r'PLACES = \[(.*?)\]',open(here+'/site/js/main.js').read())[1])
D=S+'GolfCore/Resources/courses/';data=here+'/site/data/';os.makedirs(data,exist_ok=True);index=[]
def st(s):b=s.encode();return struct.pack('<i',len(b))+b
for i,n in enumerate(sorted(f for f in os.listdir(D) if f.endswith('.json'))):
    c=json.load(open(D+n));o=b'';I=lambda v:struct.pack('<i',int(v));F=lambda v:struct.pack('<d',v)
    for g in ('fine','far'):
        g=c['land'][g];o+=F(g['e0'])+F(g['n0'])+F(g['step'])+I(g['w'])+I(g['h'])+base64.b64decode(g['cm'])
    o+=I(len(c['holes']))
    for h in c['holes']:
        o+=st(h['name'])+I(h['par'])+F(h['at'][0])+F(h['at'][1])+F(h['turn'])+I(len(h['path']))+b''.join(F(p[0])+F(p[1]) for p in h['path'])
        for k in ('green',):o+=I(len(h[k]))+b''.join(map(I,h[k]))
        for k in ('fair','tees','bunkers','water','isles','woods'):o+=I(len(h[k]))+b''.join(I(len(q))+b''.join(map(I,q)) for q in h[k])
        l=h.get('level');o+=I(l is not None)+F(l or 0)
    if c['name'] in PLACES:open(data+f'c{i}.bin','wb').write(gzip.compress(o,9,mtime=0));PLACES.remove(c['name'])
    index.append(st(c['name'])+st(c['place'])+st(c['about'])+I(c['theme'])+F(c['trees'])+I(c['sea'])+I(c['star'])+I(len(c['holes']))+b''.join(st(h['name'])+I(h['par']) for h in c['holes']))
open(data+'index.bin','wb').write(gzip.compress(I(len(index))+b''.join(index),9,mtime=0))
assert not PLACES,PLACES
