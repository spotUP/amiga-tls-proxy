#!/usr/bin/env python3
"""Offline lint of install.sh, the WebOne config, units and front page. No Pi needed.
Usage: python3 scripts/check.py   (exit 0 = all [OK])"""
import os, re, subprocess, sys

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
errs = []
def err(m): errs.append(m)
def read(p): return open(os.path.join(R, p), encoding="utf-8").read()

# Keys WebOne's stock webone.conf [Edit] sets use (counted from the 0.19.0 stock file).
EDIT_KEYS = {"OnHeader", "OnUrl", "OnContentType", "OnCode", "IgnoreUrl", "AddFind", "AddReplace",
             "AddConvert", "AddConvertDest", "AddConvertArg1", "AddConvertArg2", "AddResponseHeader",
             "AddHeader", "AddRedirect", "AddInternalRedirect", "AddOutputEncoding"}
SECTIONS = {"Server", "Converters", "Edit"}

# 1. WebOne config: sections, keys, converter whitelist, port, regexes.
conf = read("config/50-amiga.conf")
section, converters, used, block = None, set(), set(), []
for n, line in enumerate(conf.splitlines(), 1):
    s = line.strip()
    if not s or s.startswith(";"): continue
    m = re.match(r"\[(\w+)(:.*)?\]$", s)
    if m:
        section = m.group(1)
        if section not in SECTIONS: err(f"conf:{n} unknown section [{section}]")
        continue
    if section == "Converters": converters.add(s.split()[0]); continue
    if "=" not in s: err(f"conf:{n} not key=value: {s}"); continue
    k, v = s.split("=", 1)
    if section == "Edit":
        if k not in EDIT_KEYS: err(f"conf:{n} unknown [Edit] key {k}")
        if k == "AddConvert": used.add(v)
        if k in ("OnHeader", "OnUrl", "AddFind"):
            try: re.compile(v.split(": ", 1)[-1] if k == "OnHeader" else v)
            except re.error as e: err(f"conf:{n} bad regex {v!r}: {e}")
    if section == "Server" and k == "Port" and not (v.isdigit() and 0 < int(v) < 65536): err("conf: bad Port")
for u in used - converters: err(f"conf: AddConvert={u} not in [Converters] whitelist")
if not re.search(r"(?m)^Port=\d+$", conf): err("conf: install.sh rewrites '^Port=' but none found")
for want in ("IBrowse", "AWeb", "NetSurf"):
    if want not in conf: err(f"conf: no rule for {want}")

# 2. Units: required keys; placeholders all known to install.sh.
install = read("install.sh")
for f in ("systemd/wrp.service", "systemd/amiga-tls-front.service", "systemd/webone-amiga.conf"):
    t = read(f)
    if "[Service]" not in t: err(f"{f}: no [Service]")
    if f.endswith(".service") and not re.search(r"(?m)^ExecStart=\S", t): err(f"{f}: no ExecStart")
    for ph in re.findall(r"@([A-Z_]+)@", t):
        if f"@{ph}@" not in install: err(f"{f}: placeholder @{ph}@ not substituted by install.sh")
for ph in re.findall(r"@([A-Z_]+)@", read("www/index.html")):
    if f"@{ph}@" not in install: err(f"www/index.html: placeholder @{ph}@ not substituted")

# 3. Installer: shell syntax, pins, notice, uninstall path.
if subprocess.run(["sh", "-n", os.path.join(R, "install.sh")]).returncode: err("install.sh: sh -n failed")
for var in ("WEBONE_SHA256", "WRP_SHA256"):
    if not re.search(rf"(?m)^{var}=[0-9a-f]{{64}}$", install): err(f"install.sh: {var} not a 64-hex pin")
for var in ("WEBONE_VER", "WRP_VER"):
    if not re.search(rf"(?m)^{var}=\d+\.\d+\.\d+$", install): err(f"install.sh: {var} not pinned")
if "NOTICE (WebOne license)" not in install: err("install.sh: WebOne license notice missing")
if "--uninstall" not in install: err("install.sh: no uninstall path")
if not read("config/amiga-gifconv").startswith("#!/bin/sh"): err("amiga-gifconv: no shebang")

for e in errs: print("[ERROR]", e)
print("[OK] all checks passed" if not errs else f"[ERROR] {len(errs)} problem(s)")
sys.exit(1 if errs else 0)
