"""Small App Store Connect API helper (runs in GitHub Actions with the ASC_* secrets).

  python tool/asc.py setup          -> make sure the bundle ID exists (with push), print team ID and apps
"""
import json, os, sys, time, urllib.request, urllib.error
import jwt  # PyJWT

BUNDLE = os.environ.get('IOS_BUNDLE_ID', 'com.dokansa.myDokansa')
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


if __name__ == '__main__':
    {'setup': setup}[sys.argv[1]]()
