"""Redraws every logo file from generate.html. Needs Edge or Chrome, and internet for the font."""
import base64, json, pathlib, re, shutil, subprocess

root = pathlib.Path(__file__).resolve().parent.parent
browser = next(p for p in [shutil.which('msedge'), r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
                           r'C:\Program Files\Google\Chrome\Application\chrome.exe'] if p and pathlib.Path(p).exists())
dom = subprocess.run([browser, '--headless', '--disable-gpu', '--virtual-time-budget=30000', '--dump-dom',
                      (root / 'branding/generate.html').as_uri()],
                     capture_output=True, encoding='utf-8', timeout=180).stdout
found = re.search(r'JSON(\{.*?\})END', dom, re.S)
if not found:
    raise SystemExit('render failed: ' + dom[-300:])
for name, url in json.loads(found[1]).items():
    path = root / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(base64.b64decode(url.split(',', 1)[1]))
print('wrote', len(json.loads(found[1])), 'images')
