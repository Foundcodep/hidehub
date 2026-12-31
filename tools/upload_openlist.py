#!/usr/bin/env python3
"""Upload hidehub release artifacts to OpenList and verify public downloads.

Credentials are read from the environment (recommended for GitHub Actions):
  OPENLIST_URL, OPENLIST_USERNAME, OPENLIST_PASSWORD
or OPENLIST_TOKEN (an existing login token).

Example:
  python3 tools/upload_openlist.py --target-dir /hidehub/subs \
    --public-base https://example:8005/sd/hidehub --share-root /hidehub \
    subs/manifest.json subs/UFCS.zip

The OpenList account may be a non-admin user with its own BasePath.  The
target directory is passed to the API relative to that user's BasePath, while
the share root is the full VFS path used by the account's permanent share.
"""
import argparse
import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

UA = "hidehub-openlist-uploader"


class UploadError(RuntimeError):
    pass


class OpenList:
    def __init__(self, base_url, token, timeout=40):
        self.base = base_url.rstrip("/")
        self.token = token
        self.timeout = timeout

    def request(self, method, path, body=None, headers=None, timeout=None):
        h = {"User-Agent": UA, "Authorization": self.token}
        if headers:
            h.update(headers)
        req = urllib.request.Request(self.base + path, data=body, method=method, headers=h)
        try:
            with urllib.request.urlopen(req, timeout=timeout or self.timeout) as r:
                return r.status, r.read()
        except urllib.error.HTTPError as e:
            detail = e.read().decode("utf-8", "replace")[:500]
            raise UploadError("OpenList HTTP %s: %s" % (e.code, detail))
        except Exception as e:  # noqa: BLE001
            raise UploadError("OpenList request failed: %s" % e)

    def api(self, method, path, obj=None):
        body = None
        headers = {}
        if obj is not None:
            body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
            headers["Content-Type"] = "application/json"
        _status, raw = self.request(method, path, body, headers)
        try:
            j = json.loads(raw.decode("utf-8", "replace"))
        except Exception as e:  # noqa: BLE001
            raise UploadError("OpenList returned non-JSON for %s: %s" % (path, str(e)))
        if j.get("code") != 200:
            raise UploadError("OpenList %s: %s" % (path, j.get("message") or j))
        return j

    def ensure_dir(self, path):
        parts = [p for p in path.split("/") if p]
        cur = ""
        for part in parts:
            cur += "/" + part
            try:
                self.api("POST", "/api/fs/list", {
                    "path": cur, "password": "", "page": 1, "per_page": 1, "refresh": False,
                })
            except UploadError:
                self.api("POST", "/api/fs/mkdir", {"path": cur})

    def put(self, target, data):
        encoded = urllib.parse.quote(target, safe="")
        _status, raw = self.request(
            "PUT", "/api/fs/put", data,
            {
                "Content-Type": "application/octet-stream",
                "Content-Length": str(len(data)),
                "File-Path": encoded,
                "As-Task": "false",
            },
            timeout=900,
        )
        try:
            j = json.loads(raw.decode("utf-8", "replace"))
        except Exception:  # noqa: BLE001
            j = {}
        if j.get("code") != 200:
            raise UploadError("upload %s failed: %s" % (target, (j.get("message") or raw[:200])))

    def list_dir(self, path):
        j = self.api("POST", "/api/fs/list", {
            "path": path, "password": "", "page": 1, "per_page": 500, "refresh": False,
        })
        return (j.get("data") or {}).get("content") or []

    def remove_names(self, path, names):
        if names:
            self.api("POST", "/api/fs/remove", {"dir": path, "names": list(names)})


def login(base_url, username, password):
    body = json.dumps({"username": username, "password": password}).encode("utf-8")
    req = urllib.request.Request(
        base_url.rstrip("/") + "/api/auth/login", data=body,
        headers={"User-Agent": UA, "Content-Type": "application/json"}, method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=40) as r:
            j = json.loads(r.read().decode("utf-8", "replace"))
    except urllib.error.HTTPError as e:
        raise UploadError("OpenList login HTTP %s" % e.code)
    except Exception as e:  # noqa: BLE001
        raise UploadError("OpenList login failed: %s" % e)
    if j.get("code") != 200 or not (j.get("data") or {}).get("token"):
        raise UploadError("OpenList login failed: %s" % (j.get("message") or "no token"))
    return j["data"]["token"]


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def public_url(public_base, rel):
    return public_base.rstrip("/") + "/" + urllib.parse.quote(rel, safe="/")


def verify_public(url, data, retries=4):
    last = None
    for i in range(retries):
        try:
            if len(data) <= 1048576:
                req = urllib.request.Request(url, headers={"User-Agent": UA})
                with urllib.request.urlopen(req, timeout=30) as r:
                    got = r.read()
                if sha256_bytes(got) != sha256_bytes(data):
                    raise UploadError("public content mismatch for %s" % url)
                return
            req = urllib.request.Request(url, headers={"User-Agent": UA}, method="HEAD")
            with urllib.request.urlopen(req, timeout=30) as r:
                n = r.headers.get("Content-Length")
            if n is not None and int(n) != len(data):
                raise UploadError("public size mismatch for %s: %s != %s" % (url, n, len(data)))
            if n is not None:
                return
            req = urllib.request.Request(url, headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=120) as r:
                got = r.read()
            if sha256_bytes(got) != sha256_bytes(data):
                raise UploadError("public content mismatch for %s" % url)
            return
        except UploadError:
            raise
        except Exception as e:  # noqa: BLE001
            last = e
            if i + 1 < retries:
                time.sleep(1.5 * (i + 1))
    raise UploadError("public verify failed for %s: %s" % (url, last))


def main():
    ap = argparse.ArgumentParser(description="Upload artifacts to OpenList and verify public URL")
    ap.add_argument("--base-url", default=os.environ.get("OPENLIST_URL", ""))
    ap.add_argument("--username", default=os.environ.get("OPENLIST_USERNAME", ""))
    ap.add_argument("--password", default=os.environ.get("OPENLIST_PASSWORD", ""))
    ap.add_argument("--token", default=os.environ.get("OPENLIST_TOKEN", ""))
    ap.add_argument("--target-dir", required=True, help="OpenList API directory, e.g. /hidehub/subs")
    ap.add_argument("--public-base", default="", help="Public share URL, e.g. https://host/sd/hidehub")
    ap.add_argument("--share-root", default="/hidehub", help="Full VFS path represented by the public share")
    ap.add_argument("--insecure", action="store_true", help="Skip TLS verification (self-signed server only)")
    ap.add_argument("--no-verify", action="store_true", help="Skip public download verification")
    ap.add_argument("--prune-old", action="store_true",
                    help="After upload, delete stale module ZIPs and fragments in target dir")
    ap.add_argument("files", nargs="+", help="Local files to upload; basenames are kept")
    a = ap.parse_args()

    if not a.base_url:
        ap.error("--base-url or OPENLIST_URL is required")
    if not a.token and not (a.username and a.password):
        ap.error("set OPENLIST_TOKEN or OPENLIST_USERNAME + OPENLIST_PASSWORD")
    if a.insecure:
        import ssl
        ctx = ssl._create_unverified_context()
        urllib.request.install_opener(urllib.request.build_opener(urllib.request.HTTPSHandler(context=ctx)))

    try:
        token = a.token or login(a.base_url, a.username, a.password)
        api = OpenList(a.base_url, token)
        api.ensure_dir(a.target_dir)
        seen = set()
        manifest_names = set()
        for path in a.files:
            if not os.path.isfile(path):
                raise UploadError("missing local file: " + path)
            name = os.path.basename(path)
            if name in seen:
                raise UploadError("duplicate target filename: " + name)
            seen.add(name)
            if name == "manifest.json":
                try:
                    m = json.load(open(path, encoding="utf-8"))
                    for it in m.get("items", []):
                        if it.get("file"):
                            manifest_names.add(it["file"])
                        manifest_names.update(it.get("parts") or [])
                except Exception:
                    manifest_names = set()
            target = a.target_dir.rstrip("/") + "/" + name
            data = open(path, "rb").read()
            api.put(target, data)
            print("uploaded %s -> %s (%d bytes)" % (path, target, len(data)))
            if a.public_base and not a.no_verify:
                root = a.share_root.rstrip("/") or "/"
                if target != root and not target.startswith(root + "/"):
                    raise UploadError("target %s is outside share root %s" % (target, root))
                rel = target[len(root):].lstrip("/")
                url = public_url(a.public_base, rel)
                verify_public(url, data)
                print("  verified public download: " + url)
        if a.prune_old:
            keep = seen | manifest_names | {"manifest.json"}
            stale = set()
            for item in api.list_dir(a.target_dir):
                name = item.get("name") or ""
                if not name or name in keep:
                    continue
                low = name.lower()
                if low.endswith(".zip") or ".part." in low:
                    stale.add(name)
            if stale:
                api.remove_names(a.target_dir, sorted(stale))
                print("removed stale OpenList files: " + ", ".join(sorted(stale)))
    except UploadError as e:
        print("ERROR: " + str(e), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
