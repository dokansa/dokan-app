"""Small App Store Connect API helper (runs in GitHub Actions with the ASC_* secrets).

  python tool/asc.py setup          -> make sure the bundle ID exists (with push), print team ID and apps
"""
import json, os, sys, time, urllib.request, urllib.error
import jwt  # PyJWT

BUNDLE = os.environ.get('IOS_BUNDLE_ID', 'sa.dokansa.shop')
API = 'https://api.appstoreconnect.apple.com/v1'


def token():
    now = int(time.time())
    return jwt.encode({'iss': os.environ['ASC_ISSUER_ID'], 'iat': now, 'exp': now + 1100, 'aud': 'appstoreconnect-v1'},
                      os.environ['ASC_KEY_P8'], algorithm='ES256', headers={'kid': os.environ['ASC_KEY_ID'], 'typ': 'JWT'})


def call(method, path, body=None):
    req = urllib.request.Request(API + path, method=method, data=json.dumps(body).encode() if body else None,
                                 headers={'Authorization': 'Bearer ' + token(), 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b'{}')


def setup():
    s, j = call('GET', '/bundleIds?filter[identifier]=' + BUNDLE)
    print('list bundleIds:', s)
    if s != 200:
        print(json.dumps(j)[:800]); sys.exit(1)
    data = [b for b in j.get('data', []) if b['attributes']['identifier'] == BUNDLE]
    if not data:
        s, j = call('POST', '/bundleIds', {'data': {'type': 'bundleIds', 'attributes': {
            'identifier': BUNDLE, 'name': 'Dokan Saudi', 'platform': 'IOS'}}})
        print('create bundleId:', s)
        if s >= 300:
            print(json.dumps(j)[:800]); sys.exit(1)
        bid = j['data']
    else:
        bid = data[0]
    print('BUNDLE_ID', bid['attributes']['identifier'], 'TEAM_ID', bid['attributes'].get('seedId'))
    s, caps = call('GET', f"/bundleIds/{bid['id']}/bundleIdCapabilities")
    have = {c['attributes']['capabilityType'] for c in caps.get('data', [])}
    print('capabilities:', sorted(have))
    if 'PUSH_NOTIFICATIONS' not in have:
        s, j = call('POST', '/bundleIdCapabilities', {'data': {'type': 'bundleIdCapabilities',
            'attributes': {'capabilityType': 'PUSH_NOTIFICATIONS'},
            'relationships': {'bundleId': {'data': {'type': 'bundleIds', 'id': bid['id']}}}}})
        print('enable push:', s, '' if s < 300 else json.dumps(j)[:400])
    s, apps = call('GET', '/apps?fields[apps]=name,bundleId,sku')
    print('apps:', [(a['attributes']['name'], a['attributes']['bundleId'], a['id']) for a in apps.get('data', [])])




# ---------------------------------------------------------------- store listing
META = {
    'ar-SA': {
        'name': 'دكان السعودية',
        'subtitle': 'أكل ومستلزمات القطط والكلاب',
        'promotionalText': 'أكل ورمل ومكافآت وألعاب القطط والكلاب بأفضل الأسعار. توصيل سريع داخل الرياض وشحن لكل مدن المملكة، والشحن مجاني للطلبات فوق 350 ريال.',
        'description': """دكان السعودية متجر الحيوانات الأليفة في جوالك. اطلب أكل القطط والكلاب والرمل والمكافآت والألعاب ومستلزمات العناية للقطط والكلاب والطيور والأسماك من أشهر الماركات: رويال كانين، هيلز، بورينا برو بلان، جيم كات وغيرها.

ليش دكان السعودية؟
• خصومات حقيقية كل يوم، وكراتين الأكل الرطب بسعر أوفر
• توصيل داخل الرياض خلال 24 إلى 48 ساعة، وشحن لكل مدن المملكة
• شحن مجاني للطلبات فوق 350 ريال
• ادفع بالطريقة اللي تناسبك: مدى، فيزا، ماستركارد، Apple Pay، تابي، تمارا أو الدفع عند الاستلام
• تابع طلبك خطوة بخطوة، ويوصلك إشعار لما يطلع للتوصيل
• بحث ذكي: لاقِ أي منتج بالاسم أو بصورته
• عربي وإنجليزي

محلنا في حي النزهة بالرياض، وفريق خدمة العملاء جاهز يخدمك على واتساب.""",
        'keywords': 'قطط,كلاب,اكل قطط,رمل قطط,رويال كانين,مستلزمات حيوانات,الرياض,دكان,اكل رطب',
    },
    'en-US': {
        'name': 'Dokan Saudi',
        'subtitle': 'Cat & dog food and supplies',
        'promotionalText': 'Shop cat & dog food, litter, treats and toys at great prices. Fast delivery in Riyadh, shipping across Saudi Arabia, free shipping on orders over 350 SAR.',
        'description': """Dokan Saudi is your pet store in the palm of your hand. Shop food, litter, treats, toys and care products for cats, dogs, birds and fish from the brands you trust: Royal Canin, Hill's, Purina Pro Plan, GimCat and many more.

Why Dokan Saudi?
• Real discounts every day, plus value cartons of wet food
• Riyadh delivery within 24-48 hours, and shipping to every city in Saudi Arabia
• Free shipping on orders over 350 SAR
• Pay your way: mada, Visa, Mastercard, Apple Pay, Tabby, Tamara or cash on delivery
• Track your order step by step, with a notification when it's on its way
• Smart search: find any product by name or by a photo
• Arabic and English

Our shop is in Al Nuzha, Riyadh, and our customer service team is happy to help on WhatsApp.""",
        'keywords': 'pet,cat,dog,cat food,dog food,litter,royal canin,pet shop,riyadh,saudi,treats',
    },
}
SUPPORT = 'https://dokansa.com'
PRIVACY = 'https://dokansa.com/?page_id=6337'


def ok(s, j, what):
    print(what, s, '' if s < 300 else json.dumps(j)[:500])


def metadata():
    s, apps = call('GET', '/apps?filter[bundleId]=' + BUNDLE)
    app = apps['data'][0]
    aid = app['id']
    print('app', aid, app['attributes'].get('name'), 'primary', app['attributes'].get('primaryLocale'))

    # App-level info (name, subtitle, privacy URL) per language + category.
    s, infos = call('GET', f'/apps/{aid}/appInfos')
    info = [i for i in infos['data'] if i['attributes'].get('appStoreState') not in ('READY_FOR_SALE',)][0]
    iid = info['id']
    s, j = call('PATCH', f'/appInfos/{iid}', {'data': {'type': 'appInfos', 'id': iid, 'relationships': {
        'primaryCategory': {'data': {'type': 'appCategories', 'id': 'SHOPPING'}},
        'secondaryCategory': {'data': {'type': 'appCategories', 'id': 'LIFESTYLE'}}}}})
    ok(s, j, 'category')
    s, locs = call('GET', f'/appInfos/{iid}/appInfoLocalizations')
    have = {l['attributes']['locale']: l['id'] for l in locs.get('data', [])}
    print('appInfo locales', have)
    for loc, m in META.items():
        attrs = {'name': m['name'], 'subtitle': m['subtitle'], 'privacyPolicyUrl': PRIVACY}
        if loc in have:
            s, j = call('PATCH', f'/appInfoLocalizations/{have[loc]}', {'data': {'type': 'appInfoLocalizations', 'id': have[loc], 'attributes': attrs}})
        else:
            attrs['locale'] = loc
            s, j = call('POST', '/appInfoLocalizations', {'data': {'type': 'appInfoLocalizations', 'attributes': attrs,
                'relationships': {'appInfo': {'data': {'type': 'appInfos', 'id': iid}}}}})
        ok(s, j, 'appInfo ' + loc)

    # Version (number, copyright, manual release) and its texts per language.
    s, vers = call('GET', f'/apps/{aid}/appStoreVersions?filter[platform]=IOS')
    v = [x for x in vers['data'] if x['attributes']['appStoreState'] in ('PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED')][0]
    vid = v['id']
    s, j = call('PATCH', f'/appStoreVersions/{vid}', {'data': {'type': 'appStoreVersions', 'id': vid, 'attributes': {
        'versionString': os.environ.get('VNAME', '6.0.0'), 'copyright': '2026 Kahf Al Tanin Company', 'releaseType': 'MANUAL'}}})
    ok(s, j, 'version')
    s, vlocs = call('GET', f'/appStoreVersions/{vid}/appStoreVersionLocalizations')
    have = {l['attributes']['locale']: l['id'] for l in vlocs.get('data', [])}
    print('version locales', have)
    for loc, m in META.items():
        attrs = {'description': m['description'], 'keywords': m['keywords'], 'promotionalText': m['promotionalText'],
                 'supportUrl': SUPPORT, 'marketingUrl': SUPPORT}
        if loc in have:
            s, j = call('PATCH', f'/appStoreVersionLocalizations/{have[loc]}', {'data': {'type': 'appStoreVersionLocalizations', 'id': have[loc], 'attributes': attrs}})
        else:
            attrs['locale'] = loc
            s, j = call('POST', '/appStoreVersionLocalizations', {'data': {'type': 'appStoreVersionLocalizations', 'attributes': attrs,
                'relationships': {'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': vid}}}}})
        ok(s, j, 'version text ' + loc)
    print('DONE')


COMMANDS = {'setup': setup, 'metadata': metadata}


if __name__ == '__main__':
    COMMANDS[sys.argv[1]]()
