import argparse, json, os, re, threading
from pathlib import Path
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, unquote
from datetime import datetime, timezone

ROOT=Path(__file__).resolve().parent
GRADES=['D','C','B','A','S','S+','SS','SS+','SSS','SSS+']
PARSER=argparse.ArgumentParser()
PARSER.add_argument('--port',type=int,default=43829)
PARSER.add_argument('--models',type=Path,default=ROOT.parents[3]/'Blender Export'/'game1'/'weapon')
PARSER.add_argument('--draft',type=Path,default=ROOT/'catalog_draft.json')
args=PARSER.parse_args()
MODELS=args.models.resolve()
DRAFT=args.draft.resolve()
SOURCE=json.loads((ROOT/'catalog_source.json').read_text(encoding='utf-8'))
ROWS={r['id']:r for r in SOURCE['items']}
LOCK=threading.RLock()
def timestamp():return datetime.now(timezone.utc).isoformat()
def initial():
    return {'version':1,'updatedAt':timestamp(),'finished':False,'items':{r['id']:{'name':r['name'],'grade':r['sourceGrade'],'reviewed':False} for r in SOURCE['items']}}
def write(data):
    DRAFT.parent.mkdir(parents=True,exist_ok=True)
    temp=DRAFT.with_suffix('.json.tmp')
    temp.write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf-8')
    os.replace(temp,DRAFT)
def load():
    if not DRAFT.exists():write(initial())
    data=json.loads(DRAFT.read_text(encoding='utf-8'))
    if set(data['items'])!=set(ROWS):raise RuntimeError('Catalog identifiers differ; preserve the draft and reconcile.')
    return data
def combined(data):
    return {'version':1,'updatedAt':data['updatedAt'],'finished':data['finished'],'items':[{**r,**data['items'][r['id']]} for r in SOURCE['items']]}
class Handler(BaseHTTPRequestHandler):
    def log_message(self,fmt,*args):pass
    def send(self,status,data,mime='application/json; charset=utf-8',attachment=None):
        if not isinstance(data,bytes):data=json.dumps(data,ensure_ascii=False).encode('utf-8')
        self.send_response(status);self.send_header('Content-Type',mime);self.send_header('Content-Length',str(len(data)));self.send_header('Cache-Control','no-store');self.send_header('X-Content-Type-Options','nosniff')
        if attachment:self.send_header('Content-Disposition','attachment; filename="'+attachment+'"')
        self.end_headers();self.wfile.write(data)
    def do_GET(self):
        path=urlparse(self.path).path
        if path=='/':return self.send(200,(ROOT/'index.html').read_bytes(),'text/html; charset=utf-8')
        if path=='/api/catalog':
            with LOCK:return self.send(200,combined(load()))
        if path=='/export':
            with LOCK:return self.send(200,combined(load()),attachment='eyesland_weapon_catalog.json')
        m=re.fullmatch(r'/image/([A-Za-z0-9_]+)/([a-z]+)',path)
        if m and m[1] in ROWS and m[2] in ('reference','icon'):
            f=(MODELS/ROWS[m[1]][m[2]]).resolve()
            if f.is_relative_to(MODELS) and f.is_file():return self.send(200,f.read_bytes(),'image/png')
        self.send(404,{'error':'Not found'})
    def do_POST(self):
        origin=self.headers.get('Origin')
        if origin and origin not in ('http://127.0.0.1:'+str(args.port),'http://localhost:'+str(args.port)):
            return self.send(403,{'error':'Local catalog only'})
        path=urlparse(self.path).path
        if path not in ('/api/edit','/api/finish'):return self.send(404,{'error':'Not found'})
        try:
            n=int(self.headers.get('Content-Length','0'))
            if not 0<=n<=8192:raise ValueError('Invalid request length')
            body=json.loads(self.rfile.read(n) or b'{}')
            with LOCK:
                data=load()
                if path=='/api/finish':
                    if body!={}:raise ValueError('Invalid finish payload')
                    data['finished']=True;data['updatedAt']=timestamp();write(data)
                    return self.send(200,{'ok':True,'updatedAt':data['updatedAt'],'finished':True})
                if not isinstance(body,dict) or set(body)!={'id','field','value'}:raise ValueError('Invalid fields')
                key,field,value=body['id'],body['field'],body['value']
                if key not in ROWS or field not in ('name','grade','reviewed'):raise ValueError('Unknown model or field')
                if field=='name' and (not isinstance(value,str) or not value.strip() or len(value)>100):raise ValueError('Name cannot be empty or exceed 100 characters')
                if field=='grade' and value not in GRADES:raise ValueError('Unknown grade')
                if field=='reviewed' and type(value) is not bool:raise ValueError('Review must be boolean')
                data['items'][key][field]=value.strip() if field=='name' else value
                if field in ('name','grade'):data['items'][key]['reviewed']=True
                data['finished']=False;data['updatedAt']=timestamp();write(data)
                return self.send(200,{'ok':True,'item':data['items'][key],'updatedAt':data['updatedAt']})
        except (ValueError,TypeError,KeyError,json.JSONDecodeError) as e:
            return self.send(400,{'error':str(e)})
        except OSError as e:return self.send(500,{'error':'Could not save draft; retry'})
if __name__=='__main__':
    with LOCK:load()
    ThreadingHTTPServer(('127.0.0.1',args.port),Handler).serve_forever()
