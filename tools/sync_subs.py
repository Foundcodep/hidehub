#!/usr/bin/env python3
"""检测子模块更新源的新版本，下载 ZIP 并同步到 GitHub 仓库 subs/ 目录。

功能：
  1. 读取 src/lib.sh 里 AIN_SUBS + 每个子模块 module.prop 的 updateJson
  2. 对比远端 versionCode 与包内版本：只下载有更新的
  3. 下载到 downloads/subs/（校验 ZIP 完整性）
  4. 推送到 GitHub 仓库 subs/ 目录（小于 40MB 走 Contents API，更大的走 git push）

用法：
  python3 tools/sync_subs.py            # 检测 + 下载 + 上传
  python3 tools/sync_subs.py --check    # 只检测，不下载不上传
环境变量：GITHUB_TOKEN（需要 push 权限），GITHUB_REPO（默认 Foundcodep/hidehub）
"""
import argparse, base64, json, os, re, ssl, subprocess, sys, time, urllib.request, urllib.error, zipfile

SRC="src"
SUBS_DIR="src/payload/modules"
OUT_DIR="downloads/subs"
TOKEN=os.environ.get("GITHUB_TOKEN","")
REPO=os.environ.get("GITHUB_REPO","Foundcodep/hidehub")
ctx=ssl.create_default_context(); ctx.check_hostname=False; ctx.verify_mode=ssl.CERT_NONE

def modprop(zpath):
    with zipfile.ZipFile(zpath) as z:
        d={}
        for line in z.read("module.prop").decode("utf-8","replace").splitlines():
            if "=" in line:
                k,v=line.split("=",1); d[k.strip()]=v.strip()
        return d

def fetch_json(url):
    req=urllib.request.Request(url,headers={"User-Agent":"hidehub"})
    return json.load(urllib.request.urlopen(req,timeout=25,context=ctx))

def fetch_zip(url,dest):
    for u in [url,"https://ghproxy.net/"+url,"https://gh-proxy.com/"+url]:
        try:
            req=urllib.request.Request(u,headers={"User-Agent":"hidehub"})
            data=urllib.request.urlopen(req,timeout=300,context=ctx).read()
            tmp=dest+".part"
            open(tmp,"wb").write(data)
            if zipfile.ZipFile(tmp).testzip() is None:
                os.replace(tmp,dest); return True
            os.remove(tmp)
        except Exception as e:
            print("  fail",u.split("/")[2],str(e)[:60])
    return False

def gh_api(method,path,body=None,timeout=300):
    req=urllib.request.Request("https://api.github.com"+path,
        data=json.dumps(body).encode() if body is not None else None,method=method,
        headers={"Authorization":"Bearer "+TOKEN,"Accept":"application/vnd.github+json","User-Agent":"hidehub","Content-Type":"application/json"})
    return json.load(urllib.request.urlopen(req,timeout=timeout))

def gh_upload(path,local):
    data=open(local,"rb").read()
    if len(data) > 40*1024*1024:
        # 大文件走 git push
        tmp=subprocess.run(["mktemp","-d"],capture_output=True,text=True).stdout.strip()
        url="https://x-access-token:%s@github.com/%s.git"%(TOKEN,REPO)
        subprocess.run(["git","clone","-q","--depth","1",url,tmp],check=True)
        dst=os.path.join(tmp,path); os.makedirs(os.path.dirname(dst),exist_ok=True)
        import shutil; shutil.copy(local,dst)
        subprocess.run(["git","-C",tmp,"add",path],check=True)
        subprocess.run(["git","-C",tmp,"-c","user.name=hidehub-sync","-c","user.email=sync@hidehub","commit","-q","chore: sync "+path] if False else ["git","-C",tmp,"-c","user.name=hidehub-sync","-c","user.email=sync@hidehub","commit","-q","-m","chore: sync "+path],check=True)
        subprocess.run(["git","-C",tmp,"push","-q","origin","HEAD:main"],check=True)
        import shutil as sh; sh.rmtree(tmp,ignore_errors=True)
        return {"pushed":True}
    body={"message":"chore: sync "+path,"branch":"main","content":base64.b64encode(data).decode()}
    try:
        r=gh_api("GET","/repos/%s/contents/%s"%(REPO,path),timeout=25)
        body["sha"]=r["sha"]
    except urllib.error.HTTPError as e:
        if e.code!=404: raise
    return gh_api("PUT","/repos/%s/contents/%s"%(REPO,path),body)

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--check",action="store_true",help="只检测新版本，不下载不上传")
    a=ap.parse_args()
    ids=[]
    for line in open(SRC+"/lib.sh",encoding="utf-8"):
        m=re.match(r'^AIN_SUBS="(.+)"',line)
        if m: ids=m.group(1).split(); break
    os.makedirs(OUT_DIR,exist_ok=True)
    for mid in ids:
        zpath=os.path.join(SUBS_DIR,mid+".zip")
        if not os.path.isfile(zpath):
            print(mid,"包内缺失，跳过"); continue
        mp=modprop(zpath)
        uj=mp.get("updateJson")
        if not uj:
            print(mid,"无更新源（跟随主包）"); continue
        try: remote=fetch_json(uj)
        except Exception as e:
            print(mid,"更新源读取失败",str(e)[:60]); continue
        rc=int(remote.get("versionCode") or 0)
        cur=int(mp.get("versionCode") or 0)
        status="NEW %s (vc %d -> %d)"%(remote.get("version"),cur,rc) if rc>cur else "已是最新"
        print(mid,":",status)
        if rc<=cur or a.check: continue
        dest=os.path.join(OUT_DIR,mid+".zip")
        if not (os.path.exists(dest) and zipfile.ZipFile(dest).testzip() is None
                and int(modprop(dest).get("versionCode") or 0)>=rc):
            if not fetch_zip(remote["zipUrl"],dest):
                print(mid,"下载失败，保留包内版本"); continue
        if not TOKEN:
            print(mid,"已下载到",dest,"（未设 GITHUB_TOKEN，跳过上传）"); continue
        res=gh_upload("subs/"+mid+".zip",dest)
        print(mid,"已上传 GitHub subs/",res.get("pushed") and "(git push)" or res["content"]["size"])

if __name__=="__main__":
    main()
