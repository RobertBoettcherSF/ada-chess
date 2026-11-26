#!/usr/bin/env python3
"""Inline the wasm (base64) and the stamp into the page template.
usage: embed.py chess.wasm web/template.html docs/index.html "<stamp>"
"""
import base64
import sys

wasm, template, out, stamp = sys.argv[1:5]
page = open(template, encoding="utf-8").read()
for needle in ("__WASM_BASE64__", "__STAMP__"):
    if needle not in page:
        sys.exit("template has no " + needle + " placeholder")
b64 = base64.b64encode(open(wasm, "rb").read()).decode("ascii")
page = page.replace("__STAMP__", stamp).replace("__WASM_BASE64__", b64)
open(out, "w", encoding="utf-8").write(page)
print(f"wrote {out} ({len(b64)} base64 chars)")
