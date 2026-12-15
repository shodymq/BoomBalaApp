import json, sys, time, subprocess, urllib.request, urllib.error, os
B='http://127.0.0.1:8795/api/v1/mobile'; ROOT='http://127.0.0.1:8795'
PW='blue lemon river sky'; CONSENT='v1-e2e'
def call(m, path, body=None, tok=None, base=B):
    h={'Content-Type':'application/json','X-Client-Platform':'android'}
    if tok: h['Authorization']='Bearer '+tok
    r=urllib.request.Request(base+path, data=json.dumps(body).encode() if body is not None else None, headers=h, method=m)
    try:
        with urllib.request.urlopen(r, timeout=15) as x: return x.status, json.loads(x.read() or b'{}'), dict(x.headers)
    except urllib.error.HTTPError as e:
        raw=e.read(); 
        try: j=json.loads(raw)
        except Exception: j={'raw':raw[:80].decode(errors='replace')}
        return e.code, j, dict(e.headers)
def reg(phone):
    s,j,_=call('POST','/auth/phone/password/register',{'phone':phone,'password':PW,'consentVersion':CONSENT}); assert s in(200,201),(s,j); return j
def login(phone,pw=PW): return call('POST','/auth/phone/password/login',{'phone':phone,'password':pw})
def tok(j): return j['access_token']
def code(j): return (j.get('error') or {}).get('code')
def reset(): call('POST','/__e2e/reset-limits',base=ROOT)
run=sys.argv[2]; step=sys.argv[1]
ph=lambda n: '+7701099%s%02d'%(run,n)   # 7701099 + run(2) + nn => 11 digits after +7
out=[]
def rec(name, ok, detail=''): out.append((name, 'PASS' if ok else 'FAIL', detail)); print(('PASS ' if ok else 'FAIL ')+name, detail)
if step=='delete':
    c=reg(ph(1)); v=reg(ph(2)); print('keys',sorted(c.keys()))
    s,_,_=login(ph(1)); rec('control login before', s==200, s)
    s,_,_=login(ph(2)); rec('victim login before', s==200, s)
    s,j,_=call('POST','/auth/reauth/password',{'password':PW,'purpose':'account_deletion'},tok(v)); rec('reauth for deletion', s==200, s)
    s,j2,_=call('POST','/me/account-deletion',{'passwordReauthProof':j.get('reauthProof'),'confirmation':'DELETE'},tok(v)); rec('delete accepted', s==200, (s,j2.get('status'),j2.get('identityDeletion')))
    s,j3,_=login(ph(2)); rec('deleted login denied', s==401 and code(j3)=='invalid_credentials', (s,code(j3)))
    s,j3,_=call('POST','/auth/phone/password/resume',{'recoveryHandle':v['recoveryHandle'],'password':PW}); rec('deleted key-login denied', s in(401,404), (s,code(j3)))
    s,j3,_=call('GET','/me/security',tok=tok(v)); rec('deleted access token revoked', s in(401,403), s)
    s,_,_=login(ph(1)); rec('control login after (live path intact)', s==200, s)
    s,_,_=call('GET','/me/security',tok=tok(c)); rec('control token still valid', s==200, s)
if step=='ratelimit':
    r=reg(ph(3)); o=reg(ph(4)); reset()
    lim=None
    for i in range(15):
        s,j,h=login(ph(3),'wrong wrong wrong')
        if s==429: lim=(i+1,j,h); break
    rec('429 reached', lim is not None, lim and lim[0])
    ra=int((lim[2].get('Retry-After') or lim[2].get('retry-after') or 0)) if lim else 0
    rec('retry-after present', 0<ra<=3600, ra)
    s,j,_=login(ph(3)); rec('correct password while limited is also blocked (no oracle)', s==429, (s,code(j)))
    s,_,_=login(ph(4)); rec('other account unaffected during limit', s==200, s)
    time.sleep(ra+1)
    s,j,_=login(ph(3)); rec('recovers after retry-after', s==200, (s,code(j)))
if step=='persist-before':
    p=reg(ph(5)); s,j,_=login(ph(5)); json.dump({'key':p['recoveryHandle'],'tok':tok(j),'ref':j.get('refresh_token')},open('persist.json','w')); rec('registered+login', s==200, s)
if step=='persist-after':
    d=json.load(open('persist.json'))
    s,_,_=login(ph(5)); rec('password login after restart', s==200, s)
    s,_,_=call('POST','/auth/phone/password/resume',{'recoveryHandle':d['key'],'password':PW}); rec('key resume after restart', s==200, s)
    s,_,_=call('GET','/me/security',tok=d['tok']); rec('pre-restart access token still valid', s==200, s)
    if d['ref']:
        s,_,_=call('POST','/auth/refresh',{'refreshToken':d['ref']}); rec('pre-restart refresh token works', s==200, s)
