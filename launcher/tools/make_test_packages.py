"""Test-only packages for the update tests, derived from a real DeltaCoop package zip.
Only mod/common/gml_GlobalScript_scr_mp_core.gml changes:
  <out>/DeltaCoop-0.11.2-test.zip     version string 0.11.2-test (patches like the original)
  <out>/DeltaCoop-0.11.3-broken.zip   version 0.11.3-broken + a GML syntax error (chapter patches fail)
Never publish these files.

    python tools/make_test_packages.py <source DeltaCoop-x.zip> <out dir>
"""
import re, sys, zipfile, os

CORE = "DeltaCoop/mod/common/gml_GlobalScript_scr_mp_core.gml"

def make(src, dst, version, broken=False):
    with zipfile.ZipFile(src) as zin, zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as zout:
        for item in zin.infolist():
            data = zin.read(item.filename)
            if item.filename == CORE:
                text = data.decode("utf-8")
                text, n = re.subn(r'(global\.mp_version\s*=\s*")[^"]*(")', r"\g<1>" + version + r"\2", text, count=1)
                assert n == 1, "version line not found"
                if broken:
                    text += "\nfunction mp_broken_for_test( {\n"
                data = text.encode("utf-8")
            zout.writestr(item, data)
    print(dst, os.path.getsize(dst))

if __name__ == "__main__":
    src, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    make(src, os.path.join(out, "DeltaCoop-0.11.2-test.zip"), "0.11.2-test")
    make(src, os.path.join(out, "DeltaCoop-0.11.3-broken.zip"), "0.11.3-broken", broken=True)
