#!/usr/bin/python3 -I
"""Compiles every shader and prints what is wrong, with the line."""
import sys,os;sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)));import page
P=page.Page(int(sys.argv[1]),'test')
print(P.js("""import('./js/shaders.js').then(m=>{const S=m.default,g=document.createElement('canvas').getContext('webgl2');g.getExtension('EXT_color_buffer_float');let o='';for(const k in S){const s=g.createShader(k.endsWith('V')?g.VERTEX_SHADER:g.FRAGMENT_SHADER);g.shaderSource(s,S[k]);g.compileShader(s);if(!g.getShaderParameter(s,g.COMPILE_STATUS)){const L=S[k].split('\\n');const seen={};for(const e of g.getShaderInfoLog(s).split('\\n').slice(0,7)){const q=e.match(/0:(\\d+): '([^']*)'/);if(!q)continue;const l=L[q[1]-1],w=q[2],i=l.indexOf(w);o+=k+' '+e+(seen[q[1]]?'':'\\n     '+(w.length>2&&i>=0?l.slice(Math.max(0,i-80),i+120):l.slice(0,700)))+'\\n';seen[q[1]]=1}}}return o||'all fine'})"""));P.close()
