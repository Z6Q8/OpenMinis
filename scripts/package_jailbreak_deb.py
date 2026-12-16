#!/usr/bin/env python3
"""Create rootless, rootful and RootHide jailbreak .deb packages from an iOS .app.

The default path ad-hoc signs every nested Mach-O bundle with the target's
own entitlements. --skip-signing is only intended for tiny local fixture tests.
"""
from __future__ import annotations
import argparse, gzip, hashlib, os, plistlib, shutil, stat, subprocess, sys, tarfile, tempfile, time
from pathlib import Path

EXTENSION_ENTITLEMENTS = {
    'MinisShare.appex': 'ShareExtension/ShareExtension.entitlements',
    'MinisFileProvider.appex': 'FileProvider/FileProvider.entitlements',
    'AgentWidgetExtension.appex': 'AgentWidget/AgentWidget.entitlements',
}
MACHO_MAGICS = {b'\xfe\xed\xfa\xce',b'\xce\xfa\xed\xfe',b'\xfe\xed\xfa\xcf',b'\xcf\xfa\xed\xfe',b'\xca\xfe\xba\xbe',b'\xbe\xba\xfe\xca',b'\xca\xfe\xba\xbf',b'\xbf\xba\xfe\xca'}

def run(cmd: list[str]) -> None:
    print('+', ' '.join(map(str,cmd)), flush=True)
    subprocess.run(list(map(str,cmd)),check=True)

def is_macho(path: Path) -> bool:
    try:
        with path.open('rb') as f: return f.read(4) in MACHO_MAGICS
    except OSError: return False

def codesign(path: Path, entitlements: Path|None=None) -> None:
    cmd=['/usr/bin/codesign','--force','--sign','-','--timestamp=none']
    if entitlements:
        cmd += ['--entitlements',str(entitlements),'--generate-entitlement-der']
    cmd.append(str(path)); run(cmd)

def sign_app(app: Path, source: Path) -> None:
    if not shutil.which('codesign'):
        raise RuntimeError('Apple codesign is unavailable; refusing to label an unsigned app as an installable jailbreak package')
    app_ent=source/'Minis.entitlements'
    if not app_ent.is_file(): raise RuntimeError(f'missing app entitlements: {app_ent}')
    # Sign raw dynamic libraries and framework bundles from the inside out.
    dylibs=sorted((p for p in app.rglob('*.dylib') if p.is_file()),key=lambda p:len(p.parts),reverse=True)
    for p in dylibs: codesign(p)
    frameworks=sorted((p for p in app.rglob('*.framework') if p.is_dir()),key=lambda p:len(p.parts),reverse=True)
    for p in frameworks: codesign(p)
    extensions=sorted((p for p in app.rglob('*.appex') if p.is_dir()),key=lambda p:len(p.parts),reverse=True)
    seen=set()
    for p in extensions:
        rel=EXTENSION_ENTITLEMENTS.get(p.name)
        if not rel: raise RuntimeError(f'no entitlement mapping for extension {p.name}')
        ent=source/rel
        if not ent.is_file(): raise RuntimeError(f'missing extension entitlements: {ent}')
        codesign(p,ent); seen.add(p.name)
    missing=set(EXTENSION_ENTITLEMENTS)-seen
    if missing: raise RuntimeError('expected app extensions absent: '+', '.join(sorted(missing)))
    for p in sorted((q for q in app.rglob('*.app') if q.is_dir() and q != app),key=lambda p:len(p.parts),reverse=True):
        codesign(p)
    codesign(app,app_ent)
    run(['/usr/bin/codesign','--verify','--deep','--strict','--verbose=2',str(app)])
    print('adhoc_codesign=PASS')

def control_text(info: dict, installed_kib: int, architecture: str) -> str:
    version=str(info.get('CFBundleShortVersionString','1.0'))+'-1'
    return (f'Package: com.openminis.app\nName: OpenMinis\nVersion: {version}\n'
            f'Architecture: {architecture}\nSection: Applications\nPriority: optional\n'
            'Maintainer: OpenMinis\nAuthor: OpenMinis\n'
            'Depends: firmware (>= 16.0)\n'
            f'Installed-Size: {installed_kib}\n'
            'Description: OpenMinis iOS app for jailbroken devices\n')

def add_tar_path(tf: tarfile.TarFile, source: Path, archive_name: str) -> None:
    st=os.lstat(source); ti=tarfile.TarInfo(archive_name)
    ti.uid=0;ti.gid=0;ti.uname='root';ti.gname='wheel';ti.mtime=int(st.st_mtime)
    ti.mode=stat.S_IMODE(st.st_mode)
    if stat.S_ISLNK(st.st_mode):
        ti.type=tarfile.SYMTYPE;ti.linkname=os.readlink(source);ti.mode=0o777;ti.size=0;tf.addfile(ti);return
    if stat.S_ISDIR(st.st_mode):
        ti.type=tarfile.DIRTYPE;ti.name=archive_name.rstrip('/')+'/';ti.size=0;tf.addfile(ti)
        try: children=sorted(source.iterdir(),key=lambda p:p.name)
        except OSError: children=[]
        for child in children: add_tar_path(tf,child,ti.name+child.name)
        return
    if stat.S_ISREG(st.st_mode):
        ti.type=tarfile.REGTYPE;ti.size=st.st_size
        with source.open('rb') as f: tf.addfile(ti,f)
        return
    print(f'skipping special filesystem entry: {source}')

def tar_gz(path: Path, entries: list[tuple[Path,str]]|None=None, raw: dict[str,tuple[bytes,int]]|None=None) -> None:
    with path.open('wb') as f:
        with tarfile.open(fileobj=f,mode='w:gz',compresslevel=1,format=tarfile.USTAR_FORMAT) as tf:
            for data,name in (raw or {}).items():
                content,mode=name
                ti=tarfile.TarInfo(data);ti.size=len(content);ti.mode=mode;ti.uid=0;ti.gid=0;ti.uname='root';ti.gname='wheel';ti.mtime=int(time.time())
                import io;tf.addfile(ti,io.BytesIO(content))
            for src,arc in (entries or []): add_tar_path(tf,src,arc)

def ar_header(name: str, size: int) -> bytes:
    n=(name.rstrip('/')+'/').encode('ascii')
    if len(n)>16: raise ValueError('ar member name too long')
    fields=[n.ljust(16),str(int(time.time())).encode().ljust(12),b'0'.ljust(6),b'0'.ljust(6),b'100644'.ljust(8),str(size).encode().ljust(10),b'`\n']
    h=b''.join(fields)
    if len(h)!=60: raise AssertionError(f'ar header length {len(h)}')
    return h

def write_deb(out: Path, control: Path, data: Path) -> None:
    with out.open('wb') as f:
        f.write(b'!<arch>\n')
        members=[('debian-binary',b'2.0\n'),('control.tar.gz',control),('data.tar.gz',data)]
        for name,src in members:
            if isinstance(src,bytes):
                f.write(ar_header(name,len(src)));f.write(src);size=len(src)
            else:
                size=src.stat().st_size;f.write(ar_header(name,size))
                with src.open('rb') as inp: shutil.copyfileobj(inp,f,1024*1024)
            if size%2:f.write(b'\n')

def ar_members(path: Path) -> dict[str,bytes]:
    result={}
    with path.open('rb') as f:
        if f.read(8)!=b'!<arch>\n':raise RuntimeError('invalid ar signature')
        while True:
            h=f.read(60)
            if not h:break
            if len(h)!=60 or h[58:60]!=b'`\n':raise RuntimeError('invalid ar header')
            name=h[:16].decode('ascii').strip().rstrip('/')
            size=int(h[48:58].decode('ascii').strip())
            data=f.read(size)
            if len(data)!=size:raise RuntimeError('truncated ar member '+name)
            result[name]=data
            if size%2:f.read(1)
    return result

def validate_deb(path: Path, expected_root: str, bundle_id: str, architecture: str) -> None:
    members=ar_members(path)
    if list(members)!=['debian-binary','control.tar.gz','data.tar.gz']:raise RuntimeError(f'unexpected .deb members {list(members)}')
    if members['debian-binary']!=b'2.0\n':raise RuntimeError('invalid debian-binary version')
    with tarfile.open(fileobj=__import__('io').BytesIO(members['control.tar.gz']),mode='r:gz') as t:
        control=t.extractfile('./control') or t.extractfile('control')
        if control is None:raise RuntimeError('control file missing from control.tar.gz')
        text=control.read().decode()
        if f'Package: com.openminis.app\n' not in text or f'Architecture: {architecture}\n' not in text:raise RuntimeError('control metadata validation failed')
    with tarfile.open(fileobj=__import__('io').BytesIO(members['data.tar.gz']),mode='r:gz') as t:
        names=t.getnames()
        prefix=expected_root.rstrip('/')+'/Minis.app'
        if not any(n.rstrip('/')==prefix for n in names):raise RuntimeError(f'app bundle absent at {prefix}')
        if prefix+'/Info.plist' not in names:raise RuntimeError('app Info.plist missing from payload')
        executable=prefix+'/Minis'
        if executable not in names:raise RuntimeError('main executable missing from payload')
        info=plistlib.loads(t.extractfile(prefix+'/Info.plist').read())
        if info.get('CFBundleIdentifier')!=bundle_id:raise RuntimeError('bundle identifier mismatch')
    print(f'deb_validation=PASS file={path.name} app_path={expected_root}/Minis.app bundle_id={bundle_id} bytes={path.stat().st_size}')
    print('ar_members=debian-binary,control.tar.gz,data.tar.gz; app Info.plist and executable present')

def make_one(app: Path, out: Path, prefix: str, info: dict, installed: int, app_id: str, architecture: str) -> None:
    app_dest=(prefix.rstrip('/')+'/Minis.app').lstrip('/')
    path_prefix='/usr/bin:/bin:/usr/sbin:/sbin' if architecture=='iphoneos-arm64e' else '/var/jb/usr/bin:/usr/bin:/bin:/usr/sbin:/sbin'
    postinst=(f'''#!/bin/sh\nset -e\nPATH="{path_prefix}:$PATH"\nexport PATH\nAPP="/{app_dest}"\nif command -v uicache >/dev/null 2>&1; then\n  uicache -p "$APP" >/dev/null 2>&1 || true\nfi\nexit 0\n''').encode()
    with tempfile.TemporaryDirectory(prefix='openminis-deb-') as tmp:
        tmp=Path(tmp);ct=tmp/'control.tar.gz';dt=tmp/'data.tar.gz'
        raw={'./control':(control_text(info,installed,architecture).encode(),0o644),'./postinst':(postinst,0o755)}
        tar_gz(ct,raw=raw)
        tar_gz(dt,entries=[(app,app_dest)])
        write_deb(out,ct,dt)
    validate_deb(out,prefix,app_id,architecture)
    h=hashlib.sha256(out.read_bytes()).hexdigest()
    print(f'sha256={h}')

def main() -> None:
    p=argparse.ArgumentParser()
    p.add_argument('--app',required=True,type=Path);p.add_argument('--source-root',required=True,type=Path);p.add_argument('--output-dir',required=True,type=Path)
    p.add_argument('--skip-signing',action='store_true',help='test fixtures only; never use for a release')
    a=p.parse_args();app=a.app.resolve();src=a.source_root.resolve();out=a.output_dir.resolve()
    if not app.is_dir() or app.suffix!='.app':raise SystemExit(f'not an iOS .app: {app}')
    out.mkdir(parents=True,exist_ok=True)
    with (app/'Info.plist').open('rb') as f:info=plistlib.load(f)
    app_id=info.get('CFBundleIdentifier');version=info.get('CFBundleShortVersionString')
    if app_id!='com.openminis.app':raise SystemExit(f'unexpected app bundle id {app_id!r}')
    if not version:raise SystemExit('CFBundleShortVersionString missing')
    if not a.skip_signing:sign_app(app,src)
    else:print('WARNING: fixture mode; package is intentionally not signed')
    installed=sum(p.stat().st_size for p in app.rglob('*') if p.is_file())//1024
    make_one(app,out/'minis.deb','var/jb/Applications',info,installed,app_id,'iphoneos-arm64')
    make_one(app,out/'minis-rootful.deb','Applications',info,installed,app_id,'iphoneos-arm64')
    make_one(app,out/'minis-roothide.deb','Applications',info,installed,app_id,'iphoneos-arm64e')
    print(f'package_version={version}-1 min_ios=16.0 rootless_arch=iphoneos-arm64 rootful_arch=iphoneos-arm64 roothide_arch=iphoneos-arm64e installed_size_kib={installed}')

if __name__=='__main__':main()
