"""ينشئ اشتراك «مُتَّسَع بلس» في App Store Connect لو مو موجود (آمن يتكرر).

- مجموعة «مُتَّسَع بلس» فيها منتجين: شهري 14.99 ر.س وسنوي 119.99 ر.س
  (umar 2026-12-24).
- السعر في السعودية، والدول الثانية بالسعر المعادل اللي تقترحه Apple.
  لو السعر الموجود غير المطلوب، يتغيّر من بكرة.
- الشهري: تجربة مجانية أسبوع. السنوي: «عرض الأوائل» أول سنة بـ 79.99 ر.س
  (عرض تمهيدي من Apple للمشتركين الجدد)، ويحل محل التجربة المجانية فيه.
- الاسم والوصف بالعربي والإنجليزي.

ما ينقص بعده: صورة المراجعة (لقطة شاشة صفحة بلس) تنرفع مرة وحدة قبل أول
مراجعة، واتفاقية التطبيقات المدفوعة (Paid Apps) لازم تكون مفعّلة في الحساب.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.request

import jwt

APP_ID = os.environ.get("ASC_APP_ID", "6841163355")
BASE_TERRITORY = "SAU"
GROUP_REF = "Muttasa Plus"
PRODUCTS = [
    {
        "productId": "app.muttasa.plus.yearly",
        "name": "Plus Yearly",
        "period": "ONE_YEAR",
        "price": "119.99",
        "intro": {"mode": "PAY_UP_FRONT", "duration": "ONE_YEAR", "price": "79.99"},
        "level": 1,
        "loc": {
            "ar-SA": ("بلس سنوي", "المحلّل، تقرير PDF، وأكثر من جهاز"),
            "en-US": ("Plus Yearly", "Analyst, PDF report and multi-device sync"),
        },
    },
    {
        "productId": "app.muttasa.plus.monthly",
        "name": "Plus Monthly",
        "period": "ONE_MONTH",
        "price": "14.99",
        "intro": {"mode": "FREE_TRIAL", "duration": "ONE_WEEK"},
        "level": 2,
        "loc": {
            "ar-SA": ("بلس شهري", "المحلّل، تقرير PDF، وأكثر من جهاز"),
            "en-US": ("Plus Monthly", "Analyst, PDF report and multi-device sync"),
        },
    },
]

key_id = os.environ["ASC_KEY_ID"]
issuer = os.environ["ASC_ISSUER_ID"]
with open(os.environ["KEY_PATH"]) as f:
    private_key = f.read()


def token():
    now = int(time.time())
    return jwt.encode(
        {"iss": issuer, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
        private_key,
        algorithm="ES256",
        headers={"kid": key_id, "typ": "JWT"},
    )


TOKEN = token()
TOKEN_AT = time.time()
problems = []


def call(method, path, body=None):
    global TOKEN, TOKEN_AT
    if time.time() - TOKEN_AT > 900:
        TOKEN, TOKEN_AT = token(), time.time()
    url = path if path.startswith("http") else "https://api.appstoreconnect.apple.com" + path
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(
        url,
        data=data,
        method=method,
        headers={
            "Authorization": f"Bearer {TOKEN}",
            "Content-Type": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        msg = e.read().decode(errors="replace")[:600]
        problems.append(f"{method} {path.split('?')[0]} → {e.code}: {msg}")
        print("!!", method, path, e.code, msg)
        return None


def all_pages(path):
    out = []
    res = call("GET", path)
    while res:
        out += res.get("data", [])
        nxt = (res.get("links") or {}).get("next")
        res = call("GET", nxt) if nxt else None
    return out


def rel(kind, id_):
    return {"data": {"type": kind, "id": id_}}


# 1) المجموعة
groups = all_pages(f"/v1/apps/{APP_ID}/subscriptionGroups?limit=50")
group = next((g for g in groups if g["attributes"]["referenceName"] == GROUP_REF), None)
if not group:
    res = call(
        "POST",
        "/v1/subscriptionGroups",
        {
            "data": {
                "type": "subscriptionGroups",
                "attributes": {"referenceName": GROUP_REF},
                "relationships": {"app": rel("apps", APP_ID)},
            }
        },
    )
    group = res and res["data"]
    if group:
        for loc, name in (("ar-SA", "مُتَّسَع بلس"), ("en-US", "Muttasa Plus")):
            call(
                "POST",
                "/v1/subscriptionGroupLocalizations",
                {
                    "data": {
                        "type": "subscriptionGroupLocalizations",
                        "attributes": {"locale": loc, "name": name},
                        "relationships": {
                            "subscriptionGroup": rel("subscriptionGroups", group["id"])
                        },
                    }
                },
            )
if not group:
    print("ما قدرنا ننشئ المجموعة")
    sys.exit(0)
print("المجموعة:", group["id"])

existing = {
    s["attributes"]["productId"]: s
    for s in all_pages(f"/v1/subscriptionGroups/{group['id']}/subscriptions?limit=50")
}

territories = [t["id"] for t in all_pages("/v1/territories?limit=200")]

for p in PRODUCTS:
    sub = existing.get(p["productId"])
    fresh = sub is None
    if fresh:
        res = call(
            "POST",
            "/v1/subscriptions",
            {
                "data": {
                    "type": "subscriptions",
                    "attributes": {
                        "name": p["name"],
                        "productId": p["productId"],
                        "subscriptionPeriod": p["period"],
                        "familySharable": False,
                        "groupLevel": p["level"],
                        "reviewNote": "Unlocks the weekly Analyst, PDF report and multi-device sync.",
                    },
                    "relationships": {"group": rel("subscriptionGroups", group["id"])},
                }
            },
        )
        sub = res and res["data"]
    if not sub:
        continue
    sid = sub["id"]
    print(p["productId"], sid, "جديد" if fresh else "موجود")

    # 2) الاسم والوصف
    have = {
        l["attributes"]["locale"]
        for l in all_pages(f"/v1/subscriptions/{sid}/subscriptionLocalizations?limit=50")
    }
    for loc, (name, desc) in p["loc"].items():
        if loc in have:
            continue
        call(
            "POST",
            "/v1/subscriptionLocalizations",
            {
                "data": {
                    "type": "subscriptionLocalizations",
                    "attributes": {"locale": loc, "name": name, "description": desc},
                    "relationships": {"subscription": rel("subscriptions", sid)},
                }
            },
        )

    # 3) التوفر في كل الدول
    call(
        "POST",
        "/v1/subscriptionAvailabilities",
        {
            "data": {
                "type": "subscriptionAvailabilities",
                "attributes": {"availableInNewTerritories": True},
                "relationships": {
                    "subscription": rel("subscriptions", sid),
                    "availableTerritories": {
                        "data": [{"type": "territories", "id": t} for t in territories]
                    },
                },
            }
        },
    )

    # 4) السعر: السعودية ثم المعادل في باقي الدول
    def point_for(price):
        points = all_pages(
            f"/v1/subscriptions/{sid}/pricePoints?filter[territory]={BASE_TERRITORY}&limit=200"
        )
        base = next((x for x in points if x["attributes"]["customerPrice"] == price), None)
        if not base:
            problems.append(f"ما لقينا سعر {price} في {BASE_TERRITORY}")
            return []
        eq = all_pages(
            f"/v1/subscriptionPricePoints/{base['id']}/equalizations?include=territory&limit=200"
        )
        return [(BASE_TERRITORY, base["id"])] + [
            (x["relationships"]["territory"]["data"]["id"], x["id"]) for x in eq
        ]

    cur = call(
        "GET",
        f"/v1/subscriptions/{sid}/prices?filter[territory]={BASE_TERRITORY}"
        "&include=subscriptionPricePoint&limit=50",
    )
    have_prices = bool(cur and cur.get("data"))
    cur_values = {
        x["attributes"].get("customerPrice")
        for x in (cur or {}).get("included", [])
        if x["type"] == "subscriptionPricePoints"
    }
    if have_prices and p["price"] in cur_values:
        print("  السعر موجود", p["price"])
    else:
        start = None
        if have_prices:
            start = time.strftime("%Y-%m-%d", time.gmtime(time.time() + 86400))
        pairs = point_for(p["price"])
        for terr, pp in pairs:
            attrs = {"preserveCurrentPrice": False}
            if start:
                attrs["startDate"] = start
            call(
                "POST",
                "/v1/subscriptionPrices",
                {
                    "data": {
                        "type": "subscriptionPrices",
                        "attributes": attrs,
                        "relationships": {
                            "subscription": rel("subscriptions", sid),
                            "subscriptionPricePoint": rel("subscriptionPricePoints", pp),
                            "territory": rel("territories", terr),
                        },
                    }
                },
            )
        print(f"  السعر {p['price']}: {len(pairs)} دولة" + (f" من {start}" if start else ""))

    # 5) العرض التمهيدي: أسبوع مجاني للشهري، وأول سنة بسعر الأوائل للسنوي
    want = p["intro"]
    offers = all_pages(f"/v1/subscriptions/{sid}/introductoryOffers?limit=200")
    same = [o for o in offers if o["attributes"].get("offerMode") == want["mode"]]
    if same:
        print("  العرض موجود", want["mode"])
    else:
        for o in offers:
            call("DELETE", f"/v1/subscriptionIntroductoryOffers/{o['id']}")
        if offers:
            print(f"  شلنا {len(offers)} عرض قديم")
        if want["mode"] == "FREE_TRIAL":
            pairs = [(t, None) for t in territories]
        else:
            pairs = point_for(want["price"])
        for terr, pp in pairs:
            rels = {
                "subscription": rel("subscriptions", sid),
                "territory": rel("territories", terr),
            }
            if pp:
                rels["subscriptionPricePoint"] = rel("subscriptionPricePoints", pp)
            call(
                "POST",
                "/v1/subscriptionIntroductoryOffers",
                {
                    "data": {
                        "type": "subscriptionIntroductoryOffers",
                        "attributes": {
                            "duration": want["duration"],
                            "offerMode": want["mode"],
                            "numberOfPeriods": 1,
                        },
                        "relationships": rels,
                    }
                },
            )
        print(f"  أضفنا {want['mode']} في {len(pairs)} دولة")

summary = os.environ.get("GITHUB_STEP_SUMMARY")
lines = ["### اشتراك «مُتَّسَع بلس»", ""]
lines += [f"- مشكلة: {x}" for x in problems[:20]] or ["- كل الخطوات تمّت"]
if summary:
    with open(summary, "a") as f:
        f.write("\n".join(lines) + "\n")
print("\n".join(lines))
