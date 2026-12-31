#!/usr/bin/python3 -I
"""Swings with a real (made-up) mouse: takes the pointer, pulls back, pushes through."""
import sys,os,time;sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)));import page
S=sys.argv[2];P=page.Page(int(sys.argv[1]));m=lambda t,x,y,**k:P.w.call('Input.dispatchMouseEvent',type=t,x=x,y=y,**k)
def swing(pull,dx=0,quick=5):
    x,y=700,300
    for i in range(20):y+=pull/20;x+=dx/20;m('mouseMoved',x,y);time.sleep(.012)
    time.sleep(.05)
    for i in range(quick):y-=(pull+140)/quick;x-=2*dx/quick*.5;m('mouseMoved',x,y);time.sleep(.012)
try:
    P.w.call('Emulation.setFocusEmulationEnabled',enabled=True)
    P.until('!!window.T');P.shot(S+'/m.jpg');P.js("document.querySelector('#play').click()");print('hole',P.until("T.n&&T.n.phase==='intro'"));P.js('T.act(2)');time.sleep(1);P.js('T.act(2)');print('aim',P.until("T.n.phase==='aim'"))
    r=P.js("(()=>{const r=document.querySelector('#grip').getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()");m('mousePressed',*r,button='left',clickCount=1);m('mouseReleased',*r,button='left',clickCount=1);time.sleep(.6);print('has the pointer',P.js('T.held'))
    m('mouseMoved',700,300);time.sleep(.1);swing(480,0);print('after',P.js('JSON.stringify([T.n.phase,T.n.power,T.n.swung,T.n.shape,T.n.path.length,T.n.club])'));time.sleep(1.2);P.shot(S+'/s1.jpg');time.sleep(2);P.shot(S+'/s2.jpg')
    print('next shot',P.until("T.n.phase==='aim'",25),P.js('T.n.far+" "+T.n.shot+" "+T.n.lie'));k=lambda c,t='keyDown':P.w.call('Input.dispatchKeyEvent',type=t,key=c,text=c if len(c)==1 else '')
    a=P.js('T.n.goal');k('v');time.sleep(1);print('top',P.js('JSON.stringify([T.n.planning,T.n.goal,T.held])'));m('mouseMoved',760,420);time.sleep(.3);m('mousePressed',760,420,button='left',clickCount=1);m('mouseReleased',760,420,button='left',clickCount=1);time.sleep(.4);k('z');time.sleep(1.2);P.shot(S+'/s3.jpg');g=P.js('T.n.goal');k('ArrowUp');time.sleep(.2);print('arrow moved',g,P.js('T.n.goal'),P.js('T.n.pinned'));k('v');time.sleep(.6);print('back',P.js('JSON.stringify([T.n.planning,T.held])'));k('c');time.sleep(.4);P.shot(S+'/s4.jpg');print('frame ms',P.js("new Promise(r=>{let n=0,t;const f=q=>{if(!n++)t=q;n>60?r((q-t)/60):requestAnimationFrame(f)};requestAnimationFrame(f)})"))
finally:P.close()
