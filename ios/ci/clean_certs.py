"""يلغي شهادات «Apple Development» اللي أنشأها البناء السحابي (Created via API).

xcodebuild -allowProvisioningUpdates على جهاز سحابي جديد كل مرة يسوي شهادة
تطوير جديدة، ولما توصل حد آبل يفشل البناء. ما نلمس أي شهادة ثانية.
"""
import json
import os
import time
import urllib.request

import jwt

key_id = os.environ["ASC_KEY_ID"]
issuer = os.environ["ASC_ISSUER_ID"]
with open(os.environ["KEY_PATH"]) as f:
    private_key = f.read()

now = int(time.time())
token = jwt.encode(
    {"iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
    private_key,
    algorithm="ES256",
    headers={"kid": key_id, "typ": "JWT"},
)


def call(method, path):
    req = urllib.request.Request(
        "https://api.appstoreconnect.apple.com" + path,
        method=method,
        headers={"Authorization": f"Bearer {token}"},
    )
    with urllib.request.urlopen(req) as r:
        body = r.read()
        return json.loads(body) if body else None


data = call(
    "GET",
    "/v1/certificates?limit=200&filter[certificateType]=DEVELOPMENT,IOS_DEVELOPMENT",
)["data"]
ci = [
    c
    for c in data
    if "Created via API" in (c["attributes"].get("name") or "")
    or "Created via API" in (c["attributes"].get("displayName") or "")
]
print(f"شهادات التطوير: {len(data)}، منها من البناء السحابي: {len(ci)}")
for c in ci:
    a = c["attributes"]
    print("إلغاء:", a.get("name"), a.get("displayName"), a.get("expirationDate"))
    call("DELETE", f"/v1/certificates/{c['id']}")
