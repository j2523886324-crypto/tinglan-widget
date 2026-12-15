"""Verify this patch and emit a deterministic, allowlisted Windows ZIP."""
from pathlib import Path, PurePosixPath
from hashlib import sha256
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
import json, sys, re

ROOT=Path(__file__).resolve().parents[1]
NAME='Tinglan-Widget-v1.0.0-Windows'
DIST=ROOT/'dist'
def digest(data):
    return sha256(data).hexdigest()

def read(name):
    p=PurePosixPath(name)
    if p.is_absolute() or '..' in p.parts or '\\' in name or ':' in name:
        raise ValueError('Invalid relative path '+name)
    f=ROOT/name
    if f.is_symlink() or ROOT not in f.resolve().parents:
        raise ValueError('Unexpected file link '+name)
    return f.read_bytes()

def payload():
    package={}
    for name in ('应用新版.cmd','恢复原版.cmd','使用说明.md','听澜素材与提示词.md',
                 'NOTICE.md','LICENSE','tools/synthesize.py','files/Deploy.ps1',
                 'files/checksums.json','files/CHARACTER-NOTICE.txt','files/LICENSE.txt',
                 'files/原挂件素材说明.md'):
        package[name]=read(name)
    index=package['files/checksums.json']
    installer=package['files/Deploy.ps1'].decode('utf-8-sig')
    if digest(index).upper() not in installer:
        raise ValueError('Manifest hash does not match Deploy.ps1')
    rows=json.loads(index)
    if len({row['path'].casefold() for row in rows})!=len(rows):
        raise ValueError('Duplicate file record')
    for row in rows:
        for side,kind in [('new','new'),('original','orig')]:
            if not row[kind]:continue
            key='files/'+side+'/'+row['path']
            data=read(key)
            if digest(data).upper()!=row[kind]: raise ValueError('File hash mismatch '+key)
            package[key]=data
    for folder in ('new','original'):
        for f in (ROOT/'files'/folder).rglob('*'):
            if f.is_file() and f.relative_to(ROOT).as_posix() not in package:
                raise ValueError('Unlisted file '+str(f))
    for name,raw in package.items():
        if name.endswith('.md'):
            for target in re.findall(r'\]\(([^)]+)\)',raw.decode('utf-8-sig')):
                if target.startswith(('http://','https://','#')):continue
                target=(PurePosixPath(name).parent/target.partition('#')[0]).as_posix()
                if target not in package: raise ValueError('Broken ZIP link '+target)
    print('Verified',len(rows),'patch files and',sum(bool(r['orig']) for r in rows),'original files.')
    return package

def main():
    contents=payload()
    if sys.argv[1:]==['--check']:return
    if sys.argv[1:]:raise SystemExit('Usage: python tools/package.py [--check]')
    DIST.mkdir(exist_ok=True)
    target=DIST/(NAME+'.zip')
    with ZipFile(target,'w') as z:
        for name,data in sorted(contents.items()):
            entry=ZipInfo(NAME+'/'+name,(2026,12,15,0,0,0))
            entry.create_system=0
            entry.external_attr=0x20
            z.writestr(entry,data,compress_type=ZIP_DEFLATED,compresslevel=7)
    with ZipFile(target,'r') as z:
        if z.testzip() is not None or len(z.namelist())!=len(contents):
            raise ValueError('Invalid archive')
        for name,data in contents.items():
            if z.read(NAME+'/'+name)!=data:raise ValueError('Corrupt '+name)
    report=digest(target.read_bytes())+'  '+target.name+'\n'
    (DIST/'SHA256SUMS.txt').write_bytes(report.encode('ascii'))
    print(report.strip())
if __name__=='__main__':
    main()
