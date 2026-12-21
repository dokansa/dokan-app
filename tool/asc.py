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
            'identifier': BUNDLE, 'name': os.environ.get('IOS_APP_NAME', 'Dokan Saudi'), 'platform': 'IOS'}}})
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


# ---------------------------------------------------------------- sister stores (BRAND=tanin / pets)
BRAND = os.environ.get('BRAND', 'dokan')
_FEAT_AR = """• تصفح سريع: المنتجات تفتح على طول حتى لو النت ضعيف
• المفضلة محفوظة في حسابك وترجع لها من أي جوال
• «نبّهني»: إشعار أول ما يتوفر المنتج أو ينزل سعره
• اطلب مرة ثانية بضغطة من طلباتك السابقة
• دفع آمن داخل التطبيق: مدى، فيزا، ماستركارد، Apple Pay و STC Pay، أو الدفع عند الاستلام
• تتبّع طلبك مع إشعار بكل تحديث
• مساعد ذكي يقترح لك المنتج المناسب
• عربي وإنجليزي"""
_FEAT_EN = """• Fast browsing, even on a weak connection
• Favorites saved to your account
• "Notify me" when a product is back in stock or its price drops
• Reorder past orders in one tap
• Secure in-app payment: mada, Visa, Mastercard, Apple Pay and STC Pay, or cash on delivery
• Order tracking with a notification at every step
• Smart assistant that suggests the right product
• Arabic and English"""
BRANDS = {
    'tanin': {
        'support': 'https://alttanin.sa', 'privacy': 'https://alttanin.sa/privacy-policy/',
        'contact': ('Alttanin', 'Store', '+966532210710'), 'otp': 'WhatsApp',
        'meta': {
            'ar-SA': {'name': 'متجر التنين', 'subtitle': 'أكل ومستلزمات القطط والكلاب',
                      'promotionalText': 'أكل ورمل ومكافآت القطط والكلاب والطيور بأسعار واضحة. توصيل لكل مدن المملكة، والشحن مجاني للطلبات من 350 ريال.',
                      'description': 'متجر التنين: كل اللي يحتاجه حيوانك الأليف في تطبيق واحد سريع وسهل.\n\nأكل قطط جاف ورطب، أكل كلاب ومكافآت وألعاب، أكل طيور وحبوب وفيتامينات، ورمل قطط ومنتجات العناية والنظافة من أشهر الماركات.\n\nليش تطبيق التنين؟\n' + _FEAT_AR + '\n\nالتوصيل لكل مناطق المملكة، والشحن مجاني للطلبات من 350 ريال. خدمة العملاء جاهزة على واتساب.',
                      'keywords': 'قطط,كلاب,اكل قطط,رمل قطط,طيور,مستلزمات حيوانات,الرياض,التنين,اكل رطب'},
            'en-US': {'name': 'Alttanin', 'subtitle': 'Cat & dog food and supplies',
                      'promotionalText': 'Cat, dog and bird food, litter and treats at clear prices. Delivery across Saudi Arabia, free shipping on orders from 350 SAR.',
                      'description': 'Alttanin: everything your pet needs in one fast, simple app.\n\nDry and wet cat food, dog food, treats and toys, bird food and vitamins, cat litter and care products from the brands you trust.\n\nWhy the Alttanin app?\n' + _FEAT_EN + '\n\nDelivery to every region of Saudi Arabia, free shipping on orders from 350 SAR. Customer service on WhatsApp.',
                      'keywords': 'pet,cat,dog,cat food,dog food,litter,birds,pet shop,riyadh,saudi,alttanin'},
        }},
    'pets': {
        'support': 'https://pets.sa', 'privacy': 'https://pets.sa/privacy-policy/',
        'contact': ('Pets', 'SA', '+966581350091'), 'otp': 'SMS',
        'meta': {
            'ar-SA': {'name': 'بيتس Pets.sa', 'subtitle': 'مستلزمات القطط والكلاب والطيور',
                      'promotionalText': 'كل احتياجات حيوانك الأليف في تطبيق خفيف وسريع، مع توصيل لكل مدن المملكة.',
                      'description': 'بيتس Pets.sa: متجرك لكل احتياجات حيوانك الأليف، في تطبيق خفيف وسريع.\n\nأكل قطط جاف ورطب ومكافآت، أكل كلاب وألعاب وأطواق، أكل طيور وحبوب، ورمل قطط ومنتجات العناية والنظافة.\n\nمميزات التطبيق:\n' + _FEAT_AR + '\n\nالتوصيل لكل مناطق المملكة، وخدمة العملاء جاهزة على واتساب.',
                      'keywords': 'قطط,كلاب,اكل قطط,رمل قطط,طيور,مستلزمات حيوانات,بيتس,pets,اكل رطب'},
            'en-US': {'name': 'Pets.sa', 'subtitle': 'Cat, dog & bird supplies',
                      'promotionalText': "Everything your pet needs in one light, fast app, with delivery across Saudi Arabia.",
                      'description': 'Pets.sa: your store for everything your pet needs, in a light and fast app.\n\nDry and wet cat food and treats, dog food, toys and collars, bird food, cat litter and care products.\n\nApp features:\n' + _FEAT_EN + '\n\nDelivery to every region of Saudi Arabia, with customer service on WhatsApp.',
                      'keywords': 'pet,cat,dog,cat food,dog food,litter,birds,pet shop,saudi,pets'},
        }},
}
if BRAND in BRANDS:
    _b = BRANDS[BRAND]
    META, SUPPORT, PRIVACY = _b['meta'], _b['support'], _b['privacy']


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


def review_notes():
    if BRAND not in BRANDS:
        return REVIEW_NOTES
    b = BRANDS[BRAND]; name = b['meta']['en-US']['name']
    return (f"{name} is the official app of our pet-supplies store in Saudi Arabia ({b['support'].split('//')[1]}). "
            "Customers browse cat, dog and bird food and supplies, add them to the cart and order for home delivery inside Saudi Arabia.\n\n"
            f"SIGN IN: customers sign in with their mobile number and a one-time code sent by {b['otp']}. For review, use the test number in the "
            "Sign-In Information above (0500000001) and the 6-digit code given as the password. No message is sent to that number; the code is fixed.\n\n"
            "Browsing, cart and checkout also work without signing in (guest checkout).\n\n"
            "PAYMENTS: the app sells physical goods only. Card, Apple Pay and STC Pay payments are processed by the licensed payment gateway of our website. "
            "You do not need to complete a payment to review the app; cash on delivery is also available.\n\n"
            "ACCOUNT DELETION: Account tab > Delete account.\n\n"
            "LOCATION is used only when the customer taps the button to fill in the delivery address. CAMERA / PHOTOS are used only for search-by-photo "
            "and for attaching a photo to a complaint.\n\nThe app is in Arabic by default; English can be selected from the Account tab (Language).")


def review():
    s, apps = call('GET', '/apps?filter[bundleId]=' + BUNDLE)
    aid = apps['data'][0]['id']
    vid = current_version(aid)['id']

    # 1) App Review contact + sign-in info.
    cf, cl, cp = BRANDS[BRAND]['contact'] if BRAND in BRANDS else ('Dokan', 'Saudi', '+966564986755')
    attrs = {'contactFirstName': cf, 'contactLastName': cl, 'contactPhone': cp,
             'contactEmail': 'info@alttanin.com', 'demoAccountRequired': True, 'demoAccountName': '0500000001',
             'notes': review_notes()}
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
        strings = ['alcoholTobaccoOrDrugUseOrReferences', 'contests', 'gamblingSimulated', 'gunsOrOtherWeapons',
                   'medicalOrTreatmentInformation', 'profanityOrCrudeHumor', 'sexualContentGraphicAndNudity',
                   'sexualContentOrNudity', 'horrorOrFearThemes', 'matureOrSuggestiveThemes', 'violenceCartoonOrFantasy',
                   'violenceRealisticProlongedGraphicOrSadistic', 'violenceRealistic']
        bools = ['advertising', 'gambling', 'healthOrWellnessTopics', 'lootBox', 'messagingAndChat', 'parentalControls',
                 'ageAssurance', 'unrestrictedWebAccess', 'userGeneratedContent', 'datingAndRelationships',
                 'sharedLocation', 'socialMedia', 'socialMediaAgeRestricted']
        have = set((ar.get('attributes') or {}).keys())
        a = {k: 'NONE' for k in strings if k in have}
        a.update({k: False for k in bools if k in have})
        for _ in range(4):
            s, j2 = call('PATCH', f'/ageRatingDeclarations/{ar["id"]}', {'data': {'type': 'ageRatingDeclarations', 'id': ar['id'], 'attributes': a}})
            if s < 300:
                break
            flips = [e['source']['pointer'].split('/')[-1] for e in j2.get('errors', [])
                     if e.get('code') == 'ENTITY_ERROR.ATTRIBUTE.TYPE' and e.get('source')]
            if not flips:
                break
            for k in flips:  # wrong type -> use the other one
                a[k] = False if a[k] == 'NONE' else 'NONE'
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

    # 5) Availability: keep what exists (set up when the app was created); create it only if missing.
    s, j = call('GET', f'/apps/{aid}/appAvailabilityV2')
    if j.get('data'):
        print('availability exists', j['data']['attributes'])
    else:
        print('availability missing', s, json.dumps(j)[:300])

    # 6) Attach the newest processed build of this version.
    if os.environ.get('NO_ATTACH'):
        print('DONE'); return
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
    s, vers = call('GET', f'/apps/{aid}/appStoreVersions?filter[platform]=IOS')
    for x in vers['data']:
        print('version', x['attributes'].get('versionString'), x['attributes'].get('appStoreState'))
    v = vers['data'][0]
    vid = v['id']
    s, j = call('GET', f'/appStoreVersions/{vid}/build')
    print('attached build', (j.get('data') or {}).get('attributes', {}).get('version'))
    s, j = call('GET', f'/appStoreVersions/{vid}/appStoreReviewDetail')
    a = (j.get('data') or {}).get('attributes', {})
    print('review', {k: (v if k != 'demoAccountPassword' else bool(v)) for k, v in a.items() if k != 'notes'})
    s, j = call('GET', f'/appStoreVersions/{vid}/appStoreVersionLocalizations')
    for l in j.get('data', []):
        s2, sets = call('GET', f'/appStoreVersionLocalizations/{l["id"]}/appScreenshotSets')
        print('shots', l['attributes']['locale'], [(x['attributes']['screenshotDisplayType']) for x in sets.get('data', [])])


def shots():
    """Replace the 6.9" iPhone screenshots of each language with store/screenshots/<lang>_<n>.png."""
    import hashlib, glob
    s, apps = call('GET', '/apps?filter[bundleId]=' + BUNDLE)
    aid = apps['data'][0]['id']
    vid = current_version(aid)['id']
    s, j = call('GET', f'/appStoreVersions/{vid}/appStoreVersionLocalizations')
    locs = {l['attributes']['locale']: l['id'] for l in j.get('data', [])}
    for loc, prefix in (('ar-SA', 'ar'), ('en-US', 'en')):
        lid = locs.get(loc)
        if not lid:
            print('no localization', loc); continue
        s, j = call('GET', f'/appStoreVersionLocalizations/{lid}/appScreenshotSets')
        sets = {x['attributes']['screenshotDisplayType']: x['id'] for x in j.get('data', [])}
        sid = sets.get('APP_IPHONE_67')
        if not sid:
            s, j = call('POST', '/appScreenshotSets', {'data': {'type': 'appScreenshotSets', 'attributes': {'screenshotDisplayType': 'APP_IPHONE_67'},
                'relationships': {'appStoreVersionLocalization': {'data': {'type': 'appStoreVersionLocalizations', 'id': lid}}}}})
            ok(s, j, 'set ' + loc)
            sid = j['data']['id']
        s, j = call('GET', f'/appScreenshotSets/{sid}/appScreenshots')
        for old in j.get('data', []):
            call('DELETE', f'/appScreenshots/{old["id"]}')
        for path in sorted(glob.glob((f'store/screenshots/{BRAND}/' if BRAND in BRANDS else 'store/screenshots/') + f'{prefix}_*.png')):
            data = open(path, 'rb').read()
            name = os.path.basename(path)
            s, j = call('POST', '/appScreenshots', {'data': {'type': 'appScreenshots', 'attributes': {'fileName': name, 'fileSize': len(data)},
                'relationships': {'appScreenshotSet': {'data': {'type': 'appScreenshotSets', 'id': sid}}}}})
            if s >= 300:
                ok(s, j, 'reserve ' + name); continue
            shot_id = j['data']['id']
            for op in j['data']['attributes']['uploadOperations']:
                part = data[op['offset']:op['offset'] + op['length']]
                req = urllib.request.Request(op['url'], method=op['method'], data=part,
                                             headers={h['name']: h['value'] for h in op['requestHeaders']})
                urllib.request.urlopen(req).read()
            s, j = call('PATCH', f'/appScreenshots/{shot_id}', {'data': {'type': 'appScreenshots', 'id': shot_id, 'attributes': {
                'uploaded': True, 'sourceFileChecksum': hashlib.md5(data).hexdigest()}}})
            ok(s, j, f'{loc} {name}')
    time.sleep(20)
    for loc, lid in locs.items():
        s, j = call('GET', f'/appStoreVersionLocalizations/{lid}/appScreenshotSets')
        for x in j.get('data', []):
            s2, j2 = call('GET', f'/appScreenshotSets/{x["id"]}/appScreenshots')
            print(loc, x['attributes']['screenshotDisplayType'], [y['attributes'].get('assetDeliveryState', {}).get('state') for y in j2.get('data', [])])


def release():
    """Publish the approved version that waits for the developer (PENDING_DEVELOPER_RELEASE)."""
    s, apps = call('GET', '/apps?filter[bundleId]=' + BUNDLE)
    aid = apps['data'][0]['id']
    s, vers = call('GET', f'/apps/{aid}/appStoreVersions?filter[platform]=IOS')
    v = next((x for x in vers['data'] if x['attributes'].get('appStoreState') == 'PENDING_DEVELOPER_RELEASE'), None)
    if not v:
        print('nothing to release', [(x['attributes'].get('versionString'), x['attributes'].get('appStoreState')) for x in vers['data']])
        return
    s, j = call('POST', '/appStoreVersionReleaseRequests', {
        'data': {'type': 'appStoreVersionReleaseRequests',
                 'relationships': {'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': v['id']}}}}})
    print('release request', s, str(j)[:300])
    s, j = call('GET', f'/appStoreVersions/{v["id"]}')
    print('version', j['data']['attributes'].get('versionString'), j['data']['attributes'].get('appStoreState'))


def submit():
    """Send the prepared version to App Review (reviewSubmissions API)."""
    s, apps = call('GET', '/apps?filter[bundleId]=' + BUNDLE)
    aid = apps['data'][0]['id']
    vid = current_version(aid)['id']
    s, j = call('GET', f'/reviewSubmissions?filter[app]={aid}&filter[platform]=IOS&filter[state]=READY_FOR_REVIEW')
    sub = (j.get('data') or [None])[0]
    if not sub:
        s, j = call('POST', '/reviewSubmissions', {'data': {'type': 'reviewSubmissions', 'attributes': {'platform': 'IOS'},
            'relationships': {'app': {'data': {'type': 'apps', 'id': aid}}}}})
        ok(s, j, 'create submission')
        sub = j['data']
    s, j = call('POST', '/reviewSubmissionItems', {'data': {'type': 'reviewSubmissionItems',
        'relationships': {'reviewSubmission': {'data': {'type': 'reviewSubmissions', 'id': sub['id']}},
                          'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': vid}}}}})
    ok(s, j, 'add version')
    s, j = call('PATCH', f'/reviewSubmissions/{sub["id"]}', {'data': {'type': 'reviewSubmissions', 'id': sub['id'], 'attributes': {'submitted': True}}})
    ok(s, j, 'submit')
    s, j = call('GET', f'/appStoreVersions/{vid}')
    print('state', j['data']['attributes'].get('appStoreState'))


def health():
    """Read-only health check: versions, recent builds, customer reviews."""
    s, apps = call('GET', '/apps?filter[bundleId]=' + BUNDLE)
    aid = apps['data'][0]['id']
    s, vers = call('GET', f'/apps/{aid}/appStoreVersions?filter[platform]=IOS&limit=5')
    for x in vers.get('data', []):
        a = x['attributes']
        print('version', a.get('versionString'), a.get('appStoreState'), a.get('createdDate', '')[:10])
    s, b = call('GET', f'/builds?filter[app]={aid}&sort=-uploadedDate&limit=5')
    for x in b.get('data', []):
        a = x['attributes']
        print('build', a.get('version'), a.get('processingState'), a.get('uploadedDate', '')[:16], 'expired' if a.get('expired') else '')
    s, r = call('GET', f'/apps/{aid}/customerReviews?sort=-createdDate&limit=50')
    revs = r.get('data', [])
    print('reviews', len(revs), 'http', s)
    if revs:
        avg = sum(x['attributes']['rating'] for x in revs) / len(revs)
        print('avg_rating_of_reviews', round(avg, 2))
    for x in revs[:20]:
        a = x['attributes']
        print('review', a.get('rating'), a.get('createdDate', '')[:10], a.get('territory'), '|', (a.get('title') or '')[:60], '|', (a.get('body') or '').replace('\n', ' ')[:200])


def call_url(method, url, body=None):
    req = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body else None,
                                 headers={'Authorization': 'Bearer ' + token(), 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b'{}')


def open_all():
    """Make the app available in every App Store country (turns on each territory that is off)."""
    s, apps = call('GET', '/apps?filter[bundleId]=' + BUNDLE)
    aid = apps['data'][0]['id']
    s, av = call('GET', f'/apps/{aid}/appAvailabilityV2')
    print('availability', s)
    avail_id = av['data']['id']
    url = f'https://api.appstoreconnect.apple.com/v2/appAvailabilities/{avail_id}/territoryAvailabilities?limit=200'
    on = turned = failed = 0
    while url:
        s, page = call_url('GET', url)
        for t in page.get('data', []):
            if t['attributes'].get('available'):
                on += 1
                continue
            s2, r = call('PATCH', f"/territoryAvailabilities/{t['id']}",
                         {'data': {'type': 'territoryAvailabilities', 'id': t['id'], 'attributes': {'available': True}}})
            if s2 in (200, 204):
                turned += 1
            else:
                failed += 1
                errs = r.get('errors') or [{}]
                print('fail', s2, (errs[0].get('detail') or errs[0].get('code') or '')[:120])
        url = (page.get('links') or {}).get('next')
    print('already_on', on, 'turned_on', turned, 'failed', failed)


COMMANDS = {'release': release, 'setup': setup, 'metadata': metadata, 'review': review, 'status': status, 'shots': shots, 'submit': submit, 'health': health, 'open_all': open_all}


if __name__ == '__main__':
    COMMANDS[sys.argv[1]]()
