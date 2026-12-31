#!/usr/bin/python3 -I
"""Two browsers play each other with a join code over the internet. The swings come from the same made-up fingers."""
import sys,os,time;sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)));import page
S=sys.argv[3];A=page.Page(int(sys.argv[1]));B=page.Page(int(sys.argv[2]))
SW="""window.auto=()=>{const n=T.n;if(!n||n.phase!=='aim'||window.busy)return;window.busy=1;const p=Math.min(Math.max(n.putting?(n.advice||.5)*1.12+.05:(n.advice??1),.05),1),h=n.hint,x0=60,y0=55,b=p*40,bx=x0+(h[4]?(h[0]-1)*.62*b:0),ex=x0+(h[4]?(h[1]-1)*21:0),t0=performance.now();const f=()=>{const t=(performance.now()-t0)/1000;if(t<.08)T.touch(1,x0,y0);else if(t<.6){const u=(t-.08)/.52;T.touch(1,x0+(bx-x0)*u,y0-b*u)}else if(t<.66)T.touch(1,bx,y0-b);else{const s=(t-.66)*(n.putting?170:480),k=s/(b+9);T.touch(1,bx+(ex-bx)*k,y0-b+s);if(s>b+14){T.touch(0,0,0);window.busy=0;return}}setTimeout(f,8)};f()};setInterval(()=>auto(),400);setInterval(()=>{if(T.n&&T.n.phase==='fly')T.act(1,1);else T.act(1,0);if(T.n&&T.n.phase==='intro')T.act(2)},300)"""
try:
    for P in(A,B):P.until('!!window.T')
    A.js("document.querySelector('#name').value='Ann';document.querySelector('#name').onchange({target:{value:'Ann'}});document.querySelector('#host').click()");A.js("document.querySelector('#mode').value=sessionStorage.m||'3';document.querySelector('#mode').onchange({target:{value:'3'}});document.querySelectorAll('#courses button')[4].click()");print('code',A.until('!!T.link.code',30));c=A.js('T.link.code');B.js(f"document.querySelector('#code').value='{c.lower()}';document.querySelector('#joinform button').click()");print('joined',B.until('T.link.players.length===2',20),A.js('T.link.players.map(p=>p.name).join()'));A.shot(S+'/p0.jpg')
    A.js("document.querySelector('#play').click()");print('both on the tee',A.until("T.n&&T.n.phase==='aim'||T.n&&T.n.phase==='intro'",20),B.until("T.n&&(T.n.phase==='aim'||T.n.phase==='intro')",20));[P.js(SW) for P in(A,B)];time.sleep(6);A.shot(S+'/p1.jpg');B.shot(S+'/p2.jpg')
    for k in range(3):
        print('hole',k+1,'done',A.until(f"(T.n.phase==='board'||T.n.phase==='over')&&T.n.hole==={k}",150),B.until(f"(T.n.phase==='board'||T.n.phase==='over')&&T.n.hole==={k}",20));a,b=[P.js("JSON.stringify(T.n.card)") for P in(A,B)];print(' same card',a==b,a[:300]);A.shot(S+'/p3.jpg');time.sleep(1.4);A.js('T.act(2)')
    print('over',A.until("T.n.phase==='over'",10),B.until("T.n.phase==='over'",10))
finally:A.close();B.close()
