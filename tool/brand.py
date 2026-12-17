#!/usr/bin/env python3
"""Switch the app folder to one store before a CI build: `python3 ../tool/brand.py <brand>` (run in app/).

- copies the store's icon and logos over the shared asset paths the code uses,
- points the launcher-icon configs and shorebird.yaml at that store,
- prints KEY=VALUE lines (label, URL, package, bundle, Firebase ids) for $GITHUB_ENV.
"""
import json, os, re, shutil, sys

brand = (sys.argv[1] if len(sys.argv) > 1 else 'dokan') or 'dokan'
cfg = json.load(open('brands/brands.json'))[brand]
src = f'brands/{brand}'

for name, dest in [('icon.png', 'assets/icon.png'), ('icon_fg.png', 'assets/icon_fg.png'),
                   ('logo_circle.png', 'assets/brand/logo_circle.png'),
                   ('wordmark.png', 'assets/brand/wordmark-2026.png')]:
    shutil.copyfile(f'{src}/{name}', dest)

for yml in ['flutter_launcher_icons_android.yaml', 'pubspec.yaml']:
    if os.path.exists(yml):
        s = open(yml).read()
        s = re.sub(r'adaptive_icon_background: "#[0-9A-Fa-f]{6}"', f'adaptive_icon_background: "{cfg["icon_background"]}"', s)
        open(yml, 'w').write(s)

if cfg['shorebird_app_id']:
    s = open('shorebird.yaml').read()
    s = re.sub(r'^app_id: .*$', f'app_id: {cfg["shorebird_app_id"]}', s, flags=re.M)
    open('shorebird.yaml', 'w').write(s)

out = {
    'BRAND': brand,
    'BRAND_LABEL': cfg['label_ar'],
    'BRAND_SHORT': cfg['short_ar'],
    'STORE_URL': cfg['store_url'],
    'PKG': cfg['android_package'],
    'BUNDLE_ID': cfg['ios_bundle'],
    'FB_APP_ID': cfg['firebase_android_app_id'],
    'FB_IOS_APP_ID': cfg['firebase_ios_app_id'],
    'SHOREBIRD_APP_ID': cfg['shorebird_app_id'],
}
for k, v in out.items():
    print(f'{k}={v}')
