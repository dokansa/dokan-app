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


def current_version(aid):
    s, vers = call('GET', f'/apps/{aid}/appStoreVersions?filter[platform]=IOS')
    return [x for x in vers['data'] if x['attributes']['appStoreState'] in
            ('PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED')][0]


REVIEW_NOTES = """Dokan Saudi is the official app of our pet-supplies store in Riyadh, Saudi Arabia (dokansa.com). Customers browse cat and dog food and supplies, add them to the cart and order for home delivery inside Saudi Arabia.

SIGN IN: customers sign in with their mobile number and a one-time code sent by WhatsApp. For review, use the test number in the Sign-In Information above (0500000001) and the 6-digit code given as the password. No message is sent to that number; the code is fixed.

Browsing, cart and checkout also work without signing in (guest checkout).

PAYMENTS: the app sells physical goods only. Payment (mada, Visa/Mastercard, Apple Pay, Tabby, Tamara) is processed by the licensed payment gateway on our website. You do not need to complete a payment to review the app.

ACCOUNT DELETION: Account tab > Delete account.

LOCATION is used only once, when the customer taps the button to fill in the delivery address. CAMERA / PHOTOS are used only for search-by-photo and for attaching a photo to a complaint.

The app is in Arabic by default; English can be selected from the Account tab (Language)."""


def review():
    s, apps = call('GET', '/apps?filter[bundleId]=' + BUNDLE)
    aid = apps['data'][0]['id']
    vid = current_version(aid)['id']

    # 1) App Review contact + sign-in info.
    attrs = {'contactFirstName': 'Yossef', 'contactLastName': 'Mamdouh', 'contactPhone': '+966557313533',
             'contactEmail': 'info@alttanin.com', 'demoAccountRequired': True, 'demoAccountName': '0500000001',
             'notes': REVIEW_NOTES}
    if os.environ.get('REVIEW_CODE'):
        attrs['demoAccountPassword'] = os.environ['REVIEW_CODE']
    s, j = call('GET', f'/appStoreVersions/{vid}/appStoreReviewDetail')
    rid = (j.get('data') or {}).get('id')
    if rid:
        s, j = call('PATCH', f'/appStoreReviewDetails/{rid}', {'data': {'type': 'appStoreReviewDetails', 'id': rid, 'attributes': attrs}})
    else:
        s, j = call('POST', '/appStoreReviewDetails', {'data': {'type': 'appStoreReviewDetails', 'attributes': attrs,
            'relationships': {'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': vid}}}}})
    ok(s, j, 'review details')

    # 2) Age rating: a shop with no objectionable content -> every item "none".
    s, infos = call('GET', f'/apps/{aid}/appInfos')
    iid = [i for i in infos['data'] if i['attributes'].get('appStoreState') != 'READY_FOR_SALE'][0]['id']
    s, j = call('GET', f'/appInfos/{iid}/ageRatingDeclaration')
    ar = j.get('data') or {}
    if ar:
        a = {}
        for k, v in (ar.get('attributes') or {}).items():
            if k in ('kidsAgeBand', 'ageRatingOverride', 'ageRatingOverrideV2', 'koreaAgeRatingOverride', 'developerAgeRatingInfoUrl'):
                continue
            if isinstance(v, bool) or v is None and k.startswith(('is', 'unrestricted', 'lootBox', 'gambling', 'advertising',
                    'ageAssurance', 'healthOrWellness', 'messaging', 'parental', 'userGenerated')):
                a[k] = False
            elif isinstance(v, str) or v is None:
                a[k] = 'NONE'
        s, j2 = call('PATCH', f'/ageRatingDeclarations/{ar["id"]}', {'data': {'type': 'ageRatingDeclarations', 'id': ar['id'], 'attributes': a}})
        if s >= 300:  # retry field by field so one unknown key does not block the rest
            print('age rating bulk', s, json.dumps(j2)[:400])
            for k, v in a.items():
                s3, j3 = call('PATCH', f'/ageRatingDeclarations/{ar["id"]}', {'data': {'type': 'ageRatingDeclarations', 'id': ar['id'], 'attributes': {k: v}}})
                if s3 >= 300:
                    print('  age', k, v, s3, json.dumps(j3)[:200])
        else:
            ok(s, j2, 'age rating')
    else:
        print('age rating: none found', s, json.dumps(j)[:300])

    # 3) Content rights.
    s, j = call('PATCH', f'/apps/{aid}', {'data': {'type': 'apps', 'id': aid, 'attributes': {
        'contentRightsDeclaration': 'DOES_NOT_USE_THIRD_PARTY_CONTENT'}}})
    ok(s, j, 'content rights')

    # 4) Price: free.
    s, j = call('GET', f'/apps/{aid}/appPricePoints?filter[territory]=SAU&limit=5')
    free = [p['id'] for p in j.get('data', []) if float(p['attributes'].get('customerPrice') or 0) == 0]
    if free:
        s, j = call('POST', '/appPriceSchedules', {'data': {'type': 'appPriceSchedules', 'relationships': {
            'app': {'data': {'type': 'apps', 'id': aid}},
            'baseTerritory': {'data': {'type': 'territories', 'id': 'SAU'}},
            'manualPrices': {'data': [{'type': 'appPrices', 'id': '${p0}'}]}}},
            'included': [{'type': 'appPrices', 'id': '${p0}', 'attributes': {'startDate': None},
                          'relationships': {'appPricePoint': {'data': {'type': 'appPricePoints', 'id': free[0]}}}}]})
        ok(s, j, 'price free')
    else:
        print('no free price point', s, json.dumps(j)[:300])

    # 5) Availability: Saudi Arabia (where the store delivers).
    req = urllib.request.Request(API.replace('/v1', '/v2') + '/appAvailabilities', method='POST', headers={
        'Authorization': 'Bearer ' + token(), 'Content-Type': 'application/json'}, data=json.dumps({'data': {
            'type': 'appAvailabilities', 'attributes': {'availableInNewTerritories': False},
            'relationships': {'app': {'data': {'type': 'apps', 'id': aid}},
                              'territoryAvailabilities': {'data': [{'type': 'territoryAvailabilities', 'id': '${sau}'}]}}},
            'included': [{'type': 'territoryAvailabilities', 'id': '${sau}', 'attributes': {'available': True},
                          'relationships': {'territory': {'data': {'type': 'territories', 'id': 'SAU'}}}}]}).encode())
    try:
        with urllib.request.urlopen(req) as r:
            print('availability', r.status)
    except urllib.error.HTTPError as e:
        print('availability', e.code, e.read()[:400])

    # 6) Attach the newest processed build of this version.
    vname = os.environ.get('VNAME', '6.0.0')
    s, j = call('GET', f'/builds?filter[app]={aid}&filter[preReleaseVersion.version]={vname}&sort=-uploadedDate&limit=5')
    for b in j.get('data', []):
        print('build', b['attributes']['version'], b['attributes']['processingState'])
    valid = [b for b in j.get('data', []) if b['attributes']['processingState'] == 'VALID']
    if valid:
        b = valid[0]
        if b['attributes'].get('usesNonExemptEncryption') is None:
            call('PATCH', f'/builds/{b["id"]}', {'data': {'type': 'builds', 'id': b['id'], 'attributes': {'usesNonExemptEncryption': False}}})
        s, j = call('PATCH', f'/appStoreVersions/{vid}/relationships/build', {'data': {'type': 'builds', 'id': b['id']}})
        ok(s, j, 'attach build ' + b['attributes']['version'])
    print('DONE')


def status():
    s, apps = call('GET', '/apps?filter[bundleId]=' + BUNDLE)
    aid = apps['data'][0]['id']
    v = current_version(aid)
    vid = v['id']
    print('version', v['attributes'])
    s, j = call('GET', f'/appStoreVersions/{vid}/build')
    print('attached build', (j.get('data') or {}).get('attributes', {}).get('version'))
    s, j = call('GET', f'/appStoreVersions/{vid}/appStoreReviewDetail')
    a = (j.get('data') or {}).get('attributes', {})
    print('review', {k: (v if k != 'demoAccountPassword' else bool(v)) for k, v in a.items() if k != 'notes'})
    s, j = call('GET', f'/appStoreVersions/{vid}/appStoreVersionLocalizations')
    for l in j.get('data', []):
        s2, sets = call('GET', f'/appStoreVersionLocalizations/{l["id"]}/appScreenshotSets')
        print('shots', l['attributes']['locale'], [(x['attributes']['screenshotDisplayType']) for x in sets.get('data', [])])


COMMANDS = {'setup': setup, 'metadata': metadata, 'review': review, 'status': status}


if __name__ == '__main__':
    COMMANDS[sys.argv[1]]()
