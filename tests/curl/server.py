import sys, time, http.server
class H(http.server.BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'
    def log_message(self,*a): pass
    def go(self):
        n=int(self.headers.get('Content-Length') or 0); b=self.rfile.read(n)
        if self.path.startswith('/to'):
            self.send_response(302); self.send_header('Location','/there'); self.send_header('Content-Length','0'); self.end_headers(); return
        if self.path.startswith('/slow'): print('waits',flush=True); time.sleep(3)
        kind='text/plain'
        if self.path.startswith('/bin'): kind='image/png'
        out=('SAW %s %s\n'%(self.command,self.path)+''.join('%s: %s\n'%(k,v) for k,v in self.headers.items() if k.lower() not in('user-agent','accept','content-length'))+'BODY %r\n'%b.decode('utf-8','replace')).encode()
        self.send_response(200); self.send_header('Content-Type',kind); self.send_header('Content-Length',str(len(out))); self.end_headers()
        if self.command!='HEAD': self.wfile.write(out)
    do_GET=do_POST=do_PUT=do_PATCH=do_DELETE=do_HEAD=do_OPTIONS=go
http.server.ThreadingHTTPServer(('127.0.0.1',int(sys.argv[1])),H).serve_forever()
