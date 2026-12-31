#!/usr/bin/python3
"""Turns the Mac game's Metal shaders into WebGL ones. The functions are carried over; what goes in and out of each stage is written here."""
import re,os,json
here=os.path.dirname(os.path.abspath(__file__));M=open(here+'/../Sources/PinHigh/Resources/Shaders.metal').read()
def close(s,i,a='(',b=')'):
    n=0
    while True:
        if s[i]==a:n+=1
        elif s[i]==b:
            n-=1
            if n==0:return i
        i+=1
def split(s):
    out=[];n=0;c=''
    for ch in s:
        if ch in '([{':n+=1
        if ch in ')]}':n-=1
        if ch==',' and n==0:out.append(c.strip());c=''
        else:c+=ch
    if c.strip():out.append(c.strip())
    return out
def body(name):
    m=re.search(r'\b'+name+r'\(',M);i=M.index('{',close(M,m.end()-1));return M[i+1:close(M,i,'{','}')]
def func(name,ret,args):return f'{ret} {name}({args}) {{{body(name)}}}\n'
TEX={'noise':'uNoise','leaf':'uLeaf','flag':'uFlag','G':'uDeep','A':'uA','B':'uB','m':'M','s':'uS0','b':'uS1','ao':'uS2','z':'uZ'}
def conv(t):
    t=re.sub(r'//[^\n]*','',t)
    t=re.sub(r'constexpr sampler [^;]*;','',t)
    # texture reads
    out='';i=0
    for m in iter(lambda:re.search(r'\b(\w+)\.sample\(',t[i:]),None):
        j=i+m.start();e=close(t,i+m.end()-1);a=split(t[i+m.end():e]);tex=TEX[m.group(1)];uv=conv0(a[1]) if '.sample(' in a[1] else a[1]
        lv=next((x for x in a[2:] if x.startswith('level(')),None);out+=t[i:j]+(f'textureLod({tex}, {uv}, {lv[6:-1]})' if lv else f'texture({tex}, {uv})');i=e+1
    t=out+t[i:]
    t=re.sub(r'(\w+)\.get_width\(\)',lambda m:f'float(textureSize({TEX[m[1]]}, 0).x)',t);t=re.sub(r'(\w+)\.get_height\(\)',lambda m:f'float(textureSize({TEX[m[1]]}, 0).y)',t)
    for a,b in (('float4x4','mat4'),('float2x2','mat2'),('float2','vec2'),('float3','vec3'),('float4','vec4'),('int2','ivec2'),('dfdx','dFdx'),('dfdy','dFdy'),('static ',''),('discard_fragment()','discard'),('fmod(','mod(')):t=t.replace(a,b)
    t=re.sub(r'\bconst (mat2|vec2|float|int) ',r'\1 ',t)
    for a in ('u','noise','A','B','sA','sB','z'):t=re.sub(r', '+a+r'(?=[,)])','',t)
    t=re.sub(r'\beyeAt\(z, ','eyeAt(',t);t=re.sub(r'\bdeepAt\(z, ','deepAt(',t)
    t=re.sub(r'\bin\b','inn',t);t=re.sub(r'\bfloor_\b','floorHit',t);t=re.sub(r'\bflat\b','even',t)
    t=re.sub(r'(?<![\w.])(?<!\de-)(\d+)(?![\w.])',r'\1.0',t);t=re.sub(r'(?<![\w.])(\d+\.\d*|\.\d+)f\b',r'\1',t);t=re.sub(r'(?<![\w.])(\d+)\.(?!\d)',r'\1.0',t)
    t=re.sub(r'\[(\d+)\.0\]',r'[\1]',t)
    t=re.sub(r'for \(int ([^;]*);([^;]*);',lambda m:'for (int '+m[1].replace('.0','')+';'+m[2].replace('.0','')+';',t);t=re.sub(r'\b(th|m) (==|!=|>=|<=|>|<) (\d+)\.0',r'\1 \2 \3',t)
    t=re.sub(r'saturate\(','sat(',t);t=re.sub(r'\b(any|all)\(([^()]*(?:\([^()]*\))?[^()]*?) ([<>]) ([\d.]+)\)',lambda m:f'{m[1]}({"lessThan" if m[3]=="<" else "greaterThan"}({m[2]}, vec2({m[4]})))',t)
    return t
conv0=conv
HEAD='''#version 300 es
precision highp float; precision highp int; precision highp sampler2D; precision highp sampler2DShadow;
layout(std140) uniform U { mat4 vp, shA, shB; vec4 cam, right, up, fwd, sun, sunCol, zenith, horizon, map, pin, wind, grid, cup, cupCol; } u;
uniform sampler2D uNoise, uA, uB, uFlag, uLeaf, uDeep, uH, uS0, uS1, uS2, uZ; uniform sampler2DShadow uSA, uSB;
float sat(float x) { return clamp(x, 0.0, 1.0); } vec2 sat(vec2 x) { return clamp(x, 0.0, 1.0); } vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }
'''
light=''.join(conv(func(*f)) for f in [('hash','float','float2 p'),('ign','float','float2 p'),('sky','float3','float3 d'),('haze','float3','float3 c, float3 w'),('around','float3','float3 n')])
SH=lambda n,t:conv(f'float {n}(float4x4 S, float3 p, float bias, float r, float2 px, bool soft) {{{body("shadeA")}}}\n').replace('m.sample_compare(cmp, ','texture('+t+', vec3(').replace(', q.z - bias)',', q.z - bias))').replace('float2(0.5, -0.5)','0.5').replace('vec2(0.5, -0.5)','0.5').replace('int n = soft ? 14.0 : 3.0','int n = soft ? 14 : 3').replace('/ n)','/ float(n))').replace('/ n;','/ float(n);').replace('(i + 0.5)','(float(i) + 0.5)').replace('+ i *','+ float(i) *')
shade=SH('shadeA','uSA')+SH('shadeB','uSB')
def lit(t):return t.replace('shadeA(sA, ','shadeA(').replace('shadeA(sB, ','shadeB(')
soil='struct Soil { vec3 a; float rough, sand, grass, tall; };\n'+conv(func('soil','Soil','float3 p, float px')).replace('int(u.fwd.w)','int(u.fwd.w + 0.5)')
ground=conv(lit(func('lightGround','float3','float3 a, float3 n, float3 p, float rough, float sheen, float ao, float2 px')))
cup=conv(func('intoCup','float3','float3 p, float3 d'))
FULLV=HEAD+'out vec2 uv; void main() { vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2)); uv = p; gl_Position = vec4(p * 2.0 - 1.0, FAR, 1); }'
def frag(name,ins,pre,fix=lambda t:t,i='i.'):
    t=conv(lit(body(name)));t=fix(t);t=t.replace('i.clip.xy','gl_FragCoord.xy').replace('i.uv','uv').replace('i.w','w_')
    t=re.sub(r'\bi\.(n|l|col|m|tint|a|t|gl)\b',r'i_\1',t);t=re.sub(r'return ([^;]*);',r'{ o_ = \1; return; }',t)
    t=re.sub(r';\s*(?=\S)',';\n',t);return HEAD+pre+ins+'out vec4 o_;\nvoid main() {'+t+'}'
MEND=[('vec3 ray = 0.0','vec3 ray = vec3(0.0)'),('textureSize(uS0, 0.0)','textureSize(uS0, 0)'),('textureSize(uZ, 0.0)','textureSize(uZ, 0)'),('textureSize(uS2, 0.0)','textureSize(uS2, 0)'),('clamp(q - u.map.xy, 0.0, 1.0 / u.map.zw - 1.001)','clamp(q - u.map.xy, vec2(0.0), 1.0 / u.map.zw - 1.001)'),
('pow(i_col.rgb, 2.2)','pow(i_col.rgb, vec3(2.2))'),('pow(c, 1.0 / 2.2)','pow(c, vec3(1.0 / 2.2))'),('ring == 0.0','ring == 0'),('(k + 0.5) / N','(float(k) + 0.5) / float(N)'),('int N = 7.0','int N = 7'),('+ k * 2.3999632','+ float(k) * 2.3999632'),('+ ring * 1.3','+ float(ring) * 1.3'),('got / N','got / float(N)'),('x == 0.0 && y == 0.0','x == 0 && y == 0'),('vec2(x, y) * t','vec2(float(x), float(y)) * t'),
('vec2(k & 1.0, k >> 1.0)','vec2(float(k & 1), float(k >> 1))'),('clamp(id + k,','clamp(id + float(k),')]
G={}
G['skyV']=FULLV.replace('FAR','1.0');G['fullV']=FULLV.replace('FAR','0.0')
G['skyF']=frag('skyF','in vec2 uv;\n',light,lambda t:re.sub(r'vec2 q = i\.uv \* vec2\(2\.0, -2\.0\) \+ vec2\(-1\.0, 1\.0\)','vec2 q = i.uv * 2.0 - 1.0',t))
G['groundV']=HEAD+'layout(location=0) in float h; out vec3 w_; void main() { int n = int(u.grid.x + 0.5); w_ = vec3(u.map.x + float(gl_VertexID % n), h, u.map.y + float(gl_VertexID / n)); gl_Position = u.vp * vec4(w_, 1); }'
G['groundF']=frag('groundF','in vec3 w_;\n',light+shade+soil+ground+cup)
b=conv(body('bladeV'));b=b[b.index('float r1'):]
b=b.replace('uint n = uint(u.grid.x), i = uint(g.y) * n + uint(g.x);','ivec2 at = ivec2(g);').replace('H[i + n + 1.0]','HH(1,1)').replace('H[i + n]','HH(0,1)').replace('H[i + 1.0]','HH(1,0)').replace('H[i]','HH(0,0)')
b=b.replace('return o;','return;').replace('uint b = v / 9.0, w = v % 9.0;','int b = gl_VertexID / 9, w = gl_VertexID % 9;').replace('+ b * 2.1','+ float(b) * 2.1')
b=re.sub(r'float T\[9\.?0?\] = \{([^}]*)\}, S\[9\.?0?\] = \{([^}]*)\}',r'float T[9] = float[9](\1), S[9] = float[9](\2)',b).replace('o.w','w_').replace('o.clip','gl_Position').replace('o.a','i_a').replace('o.t','i_t').replace('o.gl','i_gl')
G['bladeV']=HEAD+light+soil+'''uniform int uN; out vec3 w_, i_a; out float i_t, i_gl;
#define HH(a,b) texelFetch(uH, at + ivec2(a, b), 0).r
void main() { float gap = 0.085; ivec2 c = ivec2(gl_InstanceID % uN, gl_InstanceID / uN) - uN / 2 + ivec2(floor(u.grid.yz / gap)); vec2 id = vec2(c); gl_Position = vec4(0, 0, -2, 1); w_ = i_a = vec3(0); i_t = 0.0; i_gl = 0.0;
'''+b+'}'
G['bladeF']=frag('bladeF','in vec3 w_, i_a; in float i_t, i_gl;\n',light+shade+ground)
VERT='layout(location=0) in vec3 p_; layout(location=1) in vec3 n_; layout(location=2) in vec2 uv_; layout(location=3) in vec4 c_; layout(location=4) in float m_;\n'
OUT='out vec3 w_, i_n, i_l; out vec2 uv; out vec4 i_col; flat out float i_m, i_tint;\n';IN=OUT.replace('flat out','flat in').replace('out ','in ')
G['plantV']=HEAD+VERT+'layout(location=5) in vec4 at; layout(location=6) in vec4 look;\n'+OUT+conv(func('bend','float3','float3 p, float3 l, float seed, float leafy'))+'void main() { vec3 l = p_, n = n_; float c = cos(look.x), s = sin(look.x); vec3 p = vec3(c * l.x + s * l.z, l.y, c * l.z - s * l.x) * at.w + at.xyz; i_m = m_; p = bend(p, l, look.w, m_ >= 2.0 && m_ <= 4.0 ? 1.0 : 0.0); w_ = p; i_l = l; i_n = vec3(c * n.x + s * n.z, n.y, c * n.z - s * n.x); uv = uv_; i_col = c_; i_tint = look.y; gl_Position = u.vp * vec4(p, 1); }'
G['thingV']=HEAD+VERT+OUT+'uniform mat4 M; void main() { vec3 l = p_, n = n_; i_m = m_; uv = uv_; if (m_ == 8.0) { float t = l.x / 0.62, a = sin(t * 7.0 - u.cam.w * 7.5) * 0.05 * t + sin(t * 4.0 - u.cam.w * 4.3 + l.y * 5.0) * 0.03 * t; l.z += a; l.y -= t * t * 0.06; n = normalize(vec3(-0.35 * cos(t * 7.0 - u.cam.w * 7.5) * t, 0, 1)); } w_ = (M * vec4(l, 1)).xyz; i_l = l; i_n = normalize((M * vec4(n, 0)).xyz); i_col = c_; i_tint = 0.0; gl_Position = u.vp * vec4(w_, 1); }'
SO='out vec2 uv; flat out float i_m; uniform mat4 S;\n';FIX=' gl_Position.z = clamp(gl_Position.z, 0.0, 1.0) * 2.0 - 1.0; }'
G['plantShadowV']=HEAD+VERT+'layout(location=5) in vec4 at; layout(location=6) in vec4 look;\n'+SO+'void main() { vec3 l = p_; float c = cos(look.x), s = sin(look.x); uv = uv_; i_m = m_; gl_Position = S * vec4(vec3(c * l.x + s * l.z, l.y, c * l.z - s * l.x) * at.w + at.xyz, 1);'+FIX
G['thingShadowV']=HEAD+VERT+SO+'uniform mat4 M; void main() { uv = uv_; i_m = m_; gl_Position = S * (M * vec4(p_, 1));'+FIX
cell=conv(func('cellUV','float2','float m, float2 uv')).replace('m == 2 ','m == 2.0 ').replace('m == 3 ','m == 3.0 ').replace('m == 4 ','m == 4.0 ')
G['shadowF']=HEAD+cell+'in vec2 uv; flat in float i_m; void main() { bool card = (i_m >= 2.0 && i_m <= 4.0) || i_m == 12.0; if (card && texture(uLeaf, cellUV(i_m, uv)).a < 0.45) discard; }'
G['thingF']=frag('thingF',IN,light+shade+cell)
G['waterV']=HEAD+'uniform vec4 uBox; out vec3 w_; void main() { w_ = vec3((gl_VertexID & 1) == 0 ? uBox.x : uBox.z, u.wind.z, gl_VertexID < 2 ? uBox.y : uBox.w); gl_Position = u.vp * vec4(w_, 1); }'
G['waterF']=frag('waterF','in vec3 w_;\n',light+shade)
G['smallF']=HEAD+'in vec2 uv; out vec4 o_; void main() { vec2 p = 1.0 / vec2(textureSize(uS0, 0)); vec3 c = vec3(0); for (int k = 0; k < 4; k++) c += min(texture(uS0, uv + p * (vec2(float(k & 1), float(k >> 1)) * 2.0 - 1.0)).rgb, 12.0); o_ = vec4(c / 4.0, 1); }'
G['blurF']=HEAD+'in vec2 uv; out vec4 o_; uniform vec2 uDir; void main() { vec3 c = vec3(0); float s = 0.0; for (int k = -14; k <= 14; k++) { float w = exp(-float(k * k) / 98.0); c += texture(uS0, uv + uDir * float(k)).rgb * w; s += w; } o_ = vec4(c / s, 1); }'
DEEP='const float NEAR = 0.12, FAR = 9000.0; float deepAt(vec2 uv) { float n = textureLod(uZ, uv, 0.0).r * 2.0 - 1.0; return 2.0 * FAR * NEAR / (FAR + NEAR - n * (FAR - NEAR)); }\n'
EYE='vec3 eyeAt(vec2 uv) { vec2 n = vec2(textureSize(uZ, 0)); uv = (floor(uv * n + 0.001) + 0.5) / n; float d = deepAt(uv); return vec3((uv.x * 2.0 - 1.0) * u.right.w, (uv.y * 2.0 - 1.0) * u.up.w, -1) * d; }\n'
def ao(t):return t.replace('vec3 r = eyeAt(i.uv + vec2(t.x, 0.0)','vec3 r = eyeAt(i.uv + vec2(t.x, 0.0)').replace('a = eyeAt(i.uv - vec2(0.0, t.y)','a = eyeAt(i.uv + vec2(0.0, t.y)').replace('b = P - eyeAt(i.uv + vec2(0.0, t.y)','b = P - eyeAt(i.uv - vec2(0.0, t.y)')
G['aoF']=frag('aoF','in vec2 uv;\n',light+DEEP+EYE,ao)
G['aoSoftF']=frag('aoSoftF','in vec2 uv;\n','')
G['finishF']=frag('finishF','in vec2 uv;\n',light+DEEP,lambda t:t.replace('* vec2(0.5, -0.5) + 0.5','* 0.5 + 0.5'))
for k in G:
    for a,b in MEND:G[k]=G[k].replace(a,b)
open(here+'/site/js/shaders.js','w').write('// Made by shaders.py from the Mac game\'s own shaders.\nexport default '+json.dumps(G,indent=0)+';\n');print({k:len(v) for k,v in G.items()})
