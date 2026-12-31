#!/usr/bin/env python3
"""Fill in the Supabase settings for BOTH sites at once.

  python3 configure.py                 (asks for the two values)
  python3 configure.py URL ANON_KEY    (no questions)
  python3 configure.py --check         (confirms both sites use the same project)

The two sites stay completely separate; this only writes the same two public values into
customer/config.js and owner/config.js so you cannot mistype one of them.
"""
import sys, re, json, base64, pathlib
from urllib.parse import urlparse

ROOT = pathlib.Path(__file__).resolve().parent
FILES = [ROOT / "customer" / "config.js", ROOT / "owner" / "config.js"]
HEADER = ("// Public settings for this site (safe to publish: the anon key is meant to be public and the database\n"
          "// rules in supabase/schema.sql protect your data). NEVER put the service_role / secret key here.\n"
          "// Easiest: run  python3 configure.py  in the project folder. It fills in BOTH sites at once.\n")

def problem(url, key):
    u = urlparse(url)
    if u.scheme != "https" or not u.netloc:
        return "The URL must start with https:// (example: https://abcdefgh.supabase.co)."
    if not key:
        return "The anon key is empty."
    role = ""
    parts = key.split(".")
    if len(parts) == 3:
        try:
            pad = parts[1] + "=" * (-len(parts[1]) % 4)
            role = json.loads(base64.urlsafe_b64decode(pad)).get("role", "")
        except Exception:
            pass
    if key.startswith("sb_secret_") or role == "service_role":
        return "That is a PRIVATE key (service_role / secret). It must never go in a website. Use the anon / publishable key."
    return None

def read(f):
    q = r"""(['"])(.*?)\1"""
    m = re.search(r"SUPABASE_URL:\s*" + q + r".*?SUPABASE_ANON_KEY:\s*" + q, f.read_text(), re.S) if f.exists() else None
    return (m.group(2), m.group(4)) if m and m.group(2) and m.group(4) else (None, None)

def check():
    vals = [read(f) for f in FILES]
    for f, (u, k) in zip(FILES, vals):
        print(f"{f.parent.name:9} -> {u or '(missing or empty)'}")
    ok = all(u and k for u, k in vals) and len(set(vals)) == 1
    bad = [problem(u, k) for u, k in vals if u and k]
    if any(bad):
        print("PROBLEM:", next(b for b in bad if b)); return 1
    print("OK: both sites use the same Supabase project." if ok else "NOT READY: the two sites are empty or use different values. Run: python3 configure.py")
    return 0 if ok else 1

def main():
    if "--check" in sys.argv:
        return check()
    if len(sys.argv) >= 3:
        url, key = sys.argv[1], sys.argv[2]
    else:
        url = input("Supabase Project URL (https://xxxx.supabase.co): ")
        key = input("Supabase anon / publishable key: ")
    url, key = url.strip().rstrip("/"), key.strip()
    err = problem(url, key)
    if err:
        print("Nothing was changed.", err); return 1
    for f in FILES:
        f.write_text(HEADER + "window.APP_CONFIG = { SUPABASE_URL: %s, SUPABASE_ANON_KEY: %s };\n" % (json.dumps(url), json.dumps(key)))
        print("wrote", f.relative_to(ROOT))
    print("Done. Both sites now point to", urlparse(url).netloc)
    return 0

if __name__ == "__main__":
    sys.exit(main())
