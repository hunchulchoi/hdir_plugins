# `curl.ps1 ask` of plugins/curl-windows, on Windows:
#
#   python -X utf8 tests/curl/ask-windows.py [<name of a test>...]
#
# in Windows PowerShell 5.1, and in PowerShell 7 when there is one. The requests
# go to a server of this script on 127.0.0.1; the files are in a temporary
# folder, taken away at the end.
import http.server,threading,subprocess,os,sys,json,time,tempfile,shutil
from concurrent.futures import ThreadPoolExecutor
ROOT=os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PS1=os.path.join(ROOT,'plugins','curl-windows','curl.ps1')
# (removed with everything in it when the script ends)
BASE=tempfile.TemporaryDirectory(prefix='hdir-ask-test.',ignore_cleanup_errors=True); HERE=BASE.name
for d in('temp','dir','fake'): os.mkdir(os.path.join(HERE,d))
# a curl.exe that writes down its arguments and its environment
FAKE='''using System;using System.IO;using System.Text;using System.Collections;
[assembly: System.Reflection.AssemblyInformationalVersion("8.0.0")]
class F{static int Main(string[] a){var s=new StringBuilder("ARGS "+Environment.CommandLine+"\\n");
foreach(DictionaryEntry e in Environment.GetEnvironmentVariables())s.Append(e.Key+"="+e.Value+"\\n");
File.WriteAllText(Environment.GetEnvironmentVariable("FAKE_OUT"),s.ToString());return 7;}}'''
def make_fake():
    f=os.path.join(HERE,'fake'); open(os.path.join(f,'f.cs'),'w').write(FAKE)
    subprocess.run(['powershell','-NoProfile','-Command','Add-Type -Path f.cs -OutputAssembly curl.exe -OutputType ConsoleApplication'],cwd=f,check=True)
seen={}; lock=threading.Lock()
class H(http.server.BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'
    def log_message(s,*a): pass
    def do(s):
        n=int(s.headers.get('Content-Length') or 0); body=s.rfile.read(n)
        k=s.path.split('?')[0].strip('/').split('/')[0]
        with lock: seen.setdefault(k,[]).append((s.command,s.path,list(s.headers.items()),body))
        if k.startswith('slow'): time.sleep(6)
        if k.startswith('redir') and 'done' not in s.path:
            s.send_response(302); s.send_header('Location','/%s/done'%k); s.send_header('Content-Length','0'); s.end_headers(); return
        out=b'\x00\x01' if k=='bin' else '{"답":1}'.encode()
        s.send_response(200); s.send_header('Content-Type','image/png' if k=='bin' else 'text/plain'); s.send_header('Content-Length',str(len(out))); s.end_headers()
        if s.command!='HEAD': s.wfile.write(out)
    do_GET=do_POST=do_PUT=do_PATCH=do_DELETE=do_HEAD=do_OPTIONS=do
class S(http.server.ThreadingHTTPServer):
    daemon_threads=True
srv=S(('127.0.0.1',0),H); P=srv.server_port; threading.Thread(target=srv.serve_forever,daemon=True).start()
def start(shell,method='GET',url=None,headers='',body='',lang='en',utf8=False,**more):
    env={k:v for k,v in os.environ.items() if not k.startswith('HDIR_')}
    env.update(TEMP=os.path.join(HERE,'temp'),TMP=os.path.join(HERE,'temp'),HDIR_LANG=lang,NO_PROXY='*'); env.update(more)
    if url is not None: env.update(HDIR_FIELD_METHOD=method,HDIR_FIELD_URL=url,HDIR_FIELD_HEADERS=headers,HDIR_FIELD_BODY=body)
    words=[shell,'-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',PS1,'ask','--',os.path.join(HERE,'dir')]
    # (in a console of its own without a window: chcp changes that one only)
    if utf8: words='cmd /d /s /c "chcp 65001 >nul & %s"'%subprocess.list2cmdline(words)
    return subprocess.Popen(words,env=env,stdout=subprocess.PIPE,stderr=subprocess.PIPE,creationflags=subprocess.CREATE_NO_WINDOW)
def ask(*a,**kw):
    p=start(*a,**kw); o,e=p.communicate(); return p.returncode,o.decode('utf8'),e.decode('utf8')
fails=[]
def T(name,f):
    def go(shell):
        t='%s-%s'%(name,'5' if shell=='powershell' else '7')
        try: f(shell,t); return 'ok   '+t
        except Exception as e: fails.append(t); return 'FAIL %s: %r'%(t,e)
    return go
def got(t): r=seen.get(t,[]); assert r,'nothing arrived'; return r[-1]
def hdr(r,n): return [v for k,v in r[2] if k.lower()==n.lower()]
def eq(a,b): assert a==b,(a,b)
def plain(sh,t):
    c,o,e=ask(sh,url='  127.0.0.1:%d/%s?q=a+b&c=%%20 \n'%(P,t)); eq((c,e),(0,'')); u='http://127.0.0.1:%d/%s?q=a+b&c=%%20'%(P,t)
    assert o.startswith('> GET %s\nHTTP/1.1 200'%u),o; assert '{"답":1}\n' in o and '-- HTTP 200, ' in o,o; eq(got(t)[1],'/%s?q=a+b&c=%%20'%t)
def post(sh,t):
    body='{"이름": "{{x}} \'a\' \\"b\\" $env:PATH `n %PATH%",\n\n< file\n> {% x %}\n  "z": 1}\n  \n\n'
    c,o,e=ask(sh,'post','http://127.0.0.1:%d/%s'%(P,t),' X-One : 값 "q" \n\nX-Empty:\nAuthorization: Bearer {{t}}\n',body); eq((c,e),(0,''))
    assert o.startswith('> POST http://127.0.0.1:%d/%s\n> Content-Type: application/json\nHTTP'%(P,t)),o
    r=got(t); eq(r[0],'POST'); eq(r[3].decode(),body.rstrip()); eq(hdr(r,'content-type'),['application/json']); eq(hdr(r,'x-one')[0].encode('latin1').decode(),'값 "q"'); eq(hdr(r,'x-empty'),['']); eq(hdr(r,'authorization'),['Bearer {{t}}'])
def typed(sh,t):
    for h,want in [('content-type: text/x','text/x'),('Content-Type:','')]:
        c,o,e=ask(sh,'PUT','http://127.0.0.1:%d/%s'%(P,t),h,'[1]'); eq((c,e),(0,'')); assert 'application/json' not in o,o; r=got(t); eq((r[0],hdr(r,'content-type'),r[3]),('PUT',[want],b'[1]'))
def text(sh,t):
    c,o,e=ask(sh,'PATCH','http://127.0.0.1:%d/%s'%(P,t),'','  a=1\nb'); eq((c,e),(0,'')); r=got(t); eq((r[0],r[3]),('PATCH',b'  a=1\nb')); assert 'application/json' not in o+str(r)
def jsonblank(sh,t):
    c,o,e=ask(sh,'POST','http://127.0.0.1:%d/%s'%(P,t),'','\n  [1]'); eq((c,e),(0,'')); r=got(t); eq((r[3],hdr(r,'content-type')),(b'\n  [1]',['application/json']))
def slips(sh,t):
    a='127.0.0.1:%d/%s'%(P,t)
    for u in('http:/'+a,'http:'+a,'HTTPS:/'+a,'mailto:a','x:y@'+a):
        c,o,e=ask(sh,url=u,headers='X-Token: t'); eq((c,o,e),(2,'','address: not an http:// or https:// address\n'))
    assert not seen.get(t); c,o,e=ask(sh,url='localhost:%d/%s:b/c'%(P,t)); eq((c,e),(0,'')); assert o.startswith('> GET http://localhost:%d/%s:b/c\n'%(P,t)),o
def odd(sh,t):
    # (a new curl takes a line of its header file with a # for a comment)
    c,o,e=ask(sh,'POST','http://127.0.0.1:%d/%s'%(P,t),'#X-A: a "b" \\c\\ 값\n-X-B: 2\n#X-E:\nX-C: 3','@x'); eq((c,e),(0,'')); r=got(t); eq([hdr(r,k) for k in('-X-B','#X-E','X-C')],[['2'],[''],['3']]); eq(hdr(r,'#X-A')[0].encode('latin1').decode(),'a "b" \\c\\ 값'); eq(r[3],b'@x')
def unseen(sh,t):
    for body in('\u00ad','\u200b'):
        c,o,e=ask(sh,'POST','http://127.0.0.1:%d/%s'%(P,t),'X-Z: \u200b',body,Keys='1'); eq((c,e),(0,'')); r=got(t); eq((r[3].decode(),hdr(r,'x-z')[0].encode('latin1').decode()),(body,'\u200b'))
def nofile(sh,t):
    # hdir ends the script hard when its window is closed: nothing typed may stay
    k='slow'+t; temp=os.path.join(HERE,'temp',t); os.mkdir(temp); p=start(sh,'POST','http://127.0.0.1:%d/%s?SECRETU'%(P,k),'X-Token: SECRETH\n#x: SECRETH','SECRETB',TEMP=temp,TMP=temp)
    end=time.time()+60
    while not seen.get(k) and time.time()<end and p.poll() is None: time.sleep(.05)
    eq(got(k)[3],b'SECRETB'); p.kill(); p.communicate(); held=[]
    for d,_,names in os.walk(temp):
        for n in names:
            try: text=open(os.path.join(d,n),'rb').read()
            except PermissionError: text=b'' if n in('answer','head') else b'SECRET (locked)'
            if b'SECRET' in text: held.append(n)
    eq(held,[])
def config(sh,t):
    # what a config on the standard input could spoil: its quotes, a byte order mark, its size, the end of a text
    body='a "b" \\n \\ \t\r x\n\n값\x0b\x1b'; u='http://127.0.0.1:%d/%s'%(P,t)
    for b,cp in((body,False),(body,True),('"'*15000+'\\'*14000,False),('@C:/x\nurl = "http://127.0.0.1:1/"',False)):
        c,o,e=ask(sh,'POST',u,'X: a "b" \\n',b,utf8=cp); eq((c,e),(0,'')); r=got(t); eq((r[3].decode(),hdr(r,'x')),(b,['a "b" \\n']))
    n=len(seen[t]); eq(ask(sh,'POST',u,'','a\x1ab'),(2,'','body: Ctrl+Z (0x1A) cannot be sent\n')); eq(len(seen[t]),n)
def verbs(sh,t):
    for m in('DELETE','OPTIONS','HEAD',''):
        c,o,e=ask(sh,m,'http://127.0.0.1:%d/%s'%(P,t),'',' \n\t\n'); eq((c,e),(0,'')); r=got(t); eq((r[0],r[3]),(m or 'GET',b''))
def redirect(sh,t):
    u='http://127.0.0.1:%d/redir%s'%(P,t); c,o,e=ask(sh,url=u); eq((c,e),(0,'')); assert '-- HTTP 200' in o,o; eq(len(seen['redir'+t]),2)
    c,o,e=ask(sh,url=u,headers='X-Token: 1'); eq((c,e),(0,'')); assert '-- HTTP 302' in o and 'not followed: /redir%s/done)\n(only a GET or HEAD without headers or a body follows one)\n'%t in o,o; eq(len(seen['redir'+t]),3)
def binary(sh,t):
    c,o,e=ask(sh,url='http://127.0.0.1:%d/bin'%P); eq((c,e),(0,'')); assert '(a binary body: not shown)\n' in o and '\0' not in o,o
def wrong(sh,t):
    n=sum(map(len,seen.values())); u='http://127.0.0.1:%d/%s'%(P,t)
    for kw,want in [(dict(url=None),'hdir 0.1.64 or later is needed\n'),(dict(url=None,lang='ko'),'hdir 0.1.64 이상이 필요함\n'),(dict(url=u,HDIR_OFFLINE='1'),'offline mode: nothing is sent\n'),
        (dict(url=''),'address: empty\n'),(dict(url='  ',lang='ko'),'주소: 비어 있음\n'),(dict(url='ftp://127.0.0.1/'),'address: not an http'),(dict(url='http://a@127.0.0.1:%d/'%P),'address: an @'),(dict(url='127.0.0.1\\x:%d/'%P),'address: an @'),
        (dict(url=u+'/a b'),'address: a space'),(dict(url=u+'\nx'),'address: a space'),(dict(url='file:///C:/x',lang='ko'),'주소: '),
        (dict(url=u,headers='A: 1\n\nno header'),'header line 3: not a header'),(dict(url=u,headers='A: 1\nB b: 2',lang='ko'),'헤더 2줄: 헤더가 아님'),(dict(url=u,headers='A: 1\x07'),'header line 1: a control'),
        (dict(url=u,method='HEAD',body='x'),'body: HEAD has no body\n'),(dict(url=u,method='G T'),'method: '),
        # (texts that a comparison by culture takes for empty)
        (dict(url=u,headers='\x01'),'header line 1: '),(dict(url=u,headers='\u200b'),'header line 1: '),(dict(url=u,method='HEAD',body='\u00ad'),'body: HEAD'),
        (dict(url=u,method='\u212a'),'method: '),
        (dict(url='http://a@b',lang='ko'),'주소: 주소에 @(사용자 정보)나 \\가 있음\n')]:
        c,o,e=ask(sh,**kw); eq((c,o),(2,'')); assert e.startswith(want),(want,e)
    time.sleep(.1); assert not seen.get(t)
def schemes(sh,t):
    for u,want in [('localhost:1/x','http://localhost:1/x'),('LOCALHOST','http://LOCALHOST'),('[::1]:1','http://[::1]:1'),('127.1.2.3:1?q','http://127.1.2.3:1?q'),('HTTP://127.0.0.1:1/','HTTP://127.0.0.1:1/'),('127.0.0.1:1/?u=http://x','http://127.0.0.1:1/?u=http://x'),
        ('localhost.invalid:1/','https://localhost.invalid:1/'),('a.invalid/?u=http://x','https://a.invalid/?u=http://x'),('127.0.0.1.invalid','https://127.0.0.1.invalid')]:
        c,o,e=ask(sh,url=u); assert c not in(0,2),(c,e); eq(o,'> GET %s\n'%want)
def secret(sh,t):
    # the arguments and the environment of curl.exe, seen by a curl.exe of the test's own
    c,o,e=ask(sh,'POST','http://127.0.0.1:%d/%s?SECRETU'%(P,t),'X: SECRETH','SECRETB',PATH=os.path.join(HERE,'fake')+';'+os.environ['PATH'],FAKE_OUT=os.path.join(HERE,'temp',t+'.txt'))
    got=open(os.path.join(HERE,'temp',t+'.txt'),encoding='utf8').read(); assert 'ARGS' in got and 'SECRET' not in got and 'HDIR_FIELD' not in got.upper(),got
def listing(sh,t):
    for lang,want in [('ko','이 폴더에 .http 파일이 없음 · n 새 요청 · N 새 requests.http'),('en','no .http file in this folder · n new request · N new requests.http')]:
        env={**os.environ,'HDIR_LANG':lang,'TEMP':os.path.join(HERE,'temp')}
        p=subprocess.run([sh,'-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',PS1,'list','--',os.path.join(HERE,'dir'),''],env=env,capture_output=True); eq(json.loads(p.stdout.decode('utf8')),{'rows':[],'note':want})
tests=[plain,post,typed,text,jsonblank,slips,odd,nofile,config,unseen,verbs,redirect,binary,wrong,schemes,listing,secret]
if __name__=='__main__':
    only=sys.argv[1:]; make_fake()
    shells=['powershell']+[p for p in [shutil.which('pwsh')] if p]
    jobs=[(T(f.__name__,f),sh) for sh in shells for f in tests if not only or f.__name__ in only]
    with ThreadPoolExecutor(2) as x:
        for r in x.map(lambda j:j[0](j[1]),jobs): print(r,flush=True)
    left=[f for f in os.listdir(os.path.join(HERE,'temp')) if f.startswith('hdir-curl')]
    if left: print('left in temp',left)
    bad=bool(fails or left or not jobs); print('FAILED' if bad else 'all passed',len(jobs)); sys.exit(bad)
