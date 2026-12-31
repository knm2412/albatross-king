#!/usr/bin/python3 -I
"""Opens the website in a Chrome without windows. Used for testing only: look.py <port> <query> <step>...   step: wait:SECONDS | js:CODE | until:CODE | shot:FILE"""
import sys,os,time,base64
root=os.path.dirname(os.path.abspath(__file__));sys.path.insert(0,root)
import look as L,http.server,threading,functools
class Page:
    def __init__(s,port,query='test',size=(1440,900)):
        h=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(L.Quiet,directory=root+'/../site'));threading.Thread(target=h.serve_forever,daemon=True).start()
        s.p=L.Page(port,'',size,file='data:text/html,<script>G=1</script>');s.w=s.p.w;s.url=f'http://127.0.0.1:{h.server_port}/index.html?{query}';s.w.call('Page.navigate',url=s.url)
    def js(s,c):
        r=s.w.call('Runtime.evaluate',expression=c,awaitPromise=True,returnByValue=True)
        if 'exceptionDetails' in r:return 'ERR '+str(r['exceptionDetails'].get('exception',{}).get('description'))[:900]
        return r['result'].get('value')
    def until(s,c,most=60):
        t=time.time()
        while time.time()-t<most:
            if s.js(c) is True:return round(time.time()-t,1)
            time.sleep(.2)
        return 'NEVER'
    def shot(s,f):open(f,'wb').write(base64.b64decode(s.w.call('Page.captureScreenshot',format='jpeg',quality=82)['data']))
    def close(s):
        for l in dict.fromkeys(s.w.log):print('  log',l[:1800])
        s.p.close()
if __name__=='__main__':
    P=Page(int(sys.argv[1]),sys.argv[2])
    try:
        for a in sys.argv[3:]:
            k,v=a.split(':',1);print(k,v[:70],'->',time.sleep(float(v)) if k=='wait' else P.js(v) if k=='js' else P.until(v) if k=='until' else P.shot(v))
    finally:P.close()
