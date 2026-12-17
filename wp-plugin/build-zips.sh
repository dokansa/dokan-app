#!/bin/bash
# Builds the two plugin zips from this one source:
#   dokan-app-api.zip  → dokansa.com      (REST namespace dokan-app/v1)
#   shop-app-api.zip   → alttanin.sa, pets.sa (namespace shop-app/v1, folder and name with no "Dokan")
set -e
cd "$(dirname "$0")"
OUT=${1:-/home/claude}
rm -f "$OUT/dokan-app-api.zip" "$OUT/shop-app-api.zip"
zip -qr "$OUT/dokan-app-api.zip" dokan-app-api -x '*.DS_Store'
T=$(mktemp -d); cp -r dokan-app-api "$T/shop-app-api"
M="$T/shop-app-api/shop-app-api.php"; mv "$T/shop-app-api/dokan-app-api.php" "$M"
perl -pi -e "s#define\( 'DOKAN_APP_NS', 'dokan-app/v1' \);#define( 'DOKAN_APP_NS', 'shop-app/v1' );#" "$M"
perl -0pi -e "s#\* Plugin Name:.*?\n#* Plugin Name:       Shop App API\n#; s#\* Plugin URI:.*?\n##; s#\* Description:.*?\n#* Description:       واجهة برمجية لتطبيق المتجر للجوال: تسجيل الدخول برمز التحقق، الطلبات والتتبع، الإشعارات، البحث والمساعد، وإعدادات التطبيق.\n#; s#\* Author:.*?\n#* Author:            Store\n#; s#\* Text Domain:.*?\n#* Text Domain:       shop-app\n#" "$M"
rm -f "$T/shop-app-api/assets/wordmark.png"
grep -q "'shop-app/v1'" "$M"
(cd "$T" && zip -qr "$OUT/shop-app-api.zip" shop-app-api -x '*.DS_Store')
rm -rf "$T"
ls -la "$OUT/dokan-app-api.zip" "$OUT/shop-app-api.zip"
