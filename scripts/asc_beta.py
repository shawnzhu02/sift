"""Sets up the friends' TestFlight beta in App Store Connect and sends a build.

Runs in GitHub Actions (.github/workflows/beta.yml) with the App Store
Connect API key from the repo secrets. Every step is idempotent: run it again
for each new build.

1. Test information: beta description, feedback email, privacy policy link.
2. Beta App Review contact details and reviewer notes.
3. An external group "Friends" with a public TestFlight link.
4. The newest processed build (or BUILD_NUMBER): "What to test", added to
   the group, and sent to Beta App Review.
5. Prints the public link.
"""

import json
import os
import sys
import time

import jwt
import requests

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE_ID = "com.shawnzhu.sift"
GROUP_NAME = "Friends"
LINK_LIMIT = int(os.environ.get("BETA_LINK_LIMIT") or "50")

DESCRIPTION = (
    "Sift shows Instagram and YouTube without the feeds that keep you scrolling. "
    "By default you get only your Instagram DMs and your YouTube Subscriptions. "
    "In Settings you can switch on more, one feature at a time: a following-only "
    "feed, Reels and Shorts from people you follow, profiles, posting, search, "
    "comments and more. You can also turn on other apps (Reddit, LinkedIn, X, "
    "Facebook, TikTok, Threads, Snapchat, Pinterest, Twitch; these are beta), each "
    "with its own switches. Sign in with your own accounts; "
    "Sift itself has no account and collects nothing."
)

WHAT_TO_TEST = (
    "New: one tab per app, with the app's pages in a strip above the page. In "
    "Settings > Apps you can turn on Reddit, LinkedIn, X, Facebook, TikTok, "
    "Threads, Snapchat, Pinterest and Twitch (beta) and drag to reorder the tabs. "
    "Turn on one you use, sign in, and flip its switches. In Settings, Reels or "
    "Shorts in Following mode should play only clips from people you follow. "
    "Tell us anything that sneaks through (a feed, a Shorts row, an ad) or any "
    "page that won't load, with the app's name and a screenshot."
)

REVIEW_NOTES = (
    "Sift has no account or server of its own. It shows the mobile websites of "
    "Instagram, YouTube and other social apps the user turns on, in a web view, "
    "and hides their recommendation feeds. To look "
    "around without signing in, tap 'Skip for now' on the first screen and open "
    "Settings, where every feature has its own switch. Signing in uses any "
    "account of the user's own on the sites' own login pages. Sift only filters "
    "pages the user opens; it does not download or redistribute content."
)


def env(name, required=True):
    value = os.environ.get(name, "").strip()
    if required and not value:
        sys.exit(f"Missing {name}. See SETUP.md, 'Friends beta'.")
    return value


def token():
    key = env("ASC_KEY_P8").replace("\\n", "\n")
    now = int(time.time())
    return jwt.encode(
        {"iss": env("ASC_ISSUER_ID"), "iat": now, "exp": now + 15 * 60, "aud": "appstoreconnect-v1"},
        key,
        algorithm="ES256",
        headers={"kid": env("ASC_KEY_ID"), "typ": "JWT"},
    )


SESSION = requests.Session()


def call(method, path, body=None, params=None, ok=(200, 201, 204)):
    SESSION.headers["Authorization"] = f"Bearer {token()}"
    r = SESSION.request(method, API + path, json=body, params=params, timeout=60)
    if r.status_code not in ok:
        sys.exit(f"{method} {path} failed ({r.status_code}): {r.text[:800]}")
    return r.json() if r.content else {}


def find_app():
    data = call("GET", "/apps", params={"filter[bundleId]": BUNDLE_ID})["data"]
    if not data:
        sys.exit(f"No app with bundle id {BUNDLE_ID} in App Store Connect.")
    return data[0]["id"]


def set_test_info(app_id):
    attrs = {
        "description": DESCRIPTION,
        "feedbackEmail": env("BETA_FEEDBACK_EMAIL"),
        "privacyPolicyUrl": env("BETA_PRIVACY_URL"),
    }
    existing = call("GET", f"/apps/{app_id}/betaAppLocalizations")["data"]
    mine = next((l for l in existing if l["attributes"]["locale"] == "en-US"), None)
    if mine:
        call("PATCH", f"/betaAppLocalizations/{mine['id']}",
             {"data": {"type": "betaAppLocalizations", "id": mine["id"], "attributes": attrs}})
    else:
        call("POST", "/betaAppLocalizations", {"data": {
            "type": "betaAppLocalizations",
            "attributes": {"locale": "en-US", **attrs},
            "relationships": {"app": {"data": {"type": "apps", "id": app_id}}},
        }})
    print("Test information set.")


def set_review_details(app_id):
    detail = call("GET", f"/apps/{app_id}/betaAppReviewDetail")["data"]
    call("PATCH", f"/betaAppReviewDetails/{detail['id']}", {"data": {
        "type": "betaAppReviewDetails",
        "id": detail["id"],
        "attributes": {
            "contactFirstName": env("BETA_CONTACT_FIRST"),
            "contactLastName": env("BETA_CONTACT_LAST"),
            "contactPhone": env("BETA_CONTACT_PHONE"),
            "contactEmail": env("BETA_CONTACT_EMAIL"),
            "demoAccountRequired": False,
            "notes": REVIEW_NOTES,
        },
    }})
    print("Beta App Review details set.")


def friends_group(app_id):
    groups = call("GET", "/betaGroups", params={"filter[app]": app_id, "filter[name]": GROUP_NAME})["data"]
    groups = [g for g in groups if not g["attributes"].get("isInternalGroup")]
    if groups:
        return groups[0]["id"]
    created = call("POST", "/betaGroups", {"data": {
        "type": "betaGroups",
        "attributes": {"name": GROUP_NAME, "feedbackEnabled": True},
        "relationships": {"app": {"data": {"type": "apps", "id": app_id}}},
    }})["data"]
    print(f"Created external group '{GROUP_NAME}'.")
    return created["id"]


def public_link(group_id):
    """Turns on the public link. Apple can refuse until a build is approved."""
    SESSION.headers["Authorization"] = f"Bearer {token()}"
    r = SESSION.patch(f"{API}/betaGroups/{group_id}", timeout=60, json={"data": {
        "type": "betaGroups", "id": group_id,
        "attributes": {"publicLinkEnabled": True, "publicLinkLimitEnabled": True,
                       "publicLinkLimit": LINK_LIMIT},
    }})
    if r.status_code != 200:
        print(f"Public link not available yet ({r.status_code}): {r.text[:300]}")
        return None
    return r.json()["data"]["attributes"].get("publicLink")


def pick_build(app_id):
    params = {"filter[app]": app_id, "filter[processingState]": "VALID",
              "filter[expired]": "false", "sort": "-uploadedDate", "limit": 1}
    number = env("BUILD_NUMBER", required=False)
    if number:
        params["filter[version]"] = number
    data = call("GET", "/builds", params=params)["data"]
    if not data:
        sys.exit("No processed build found yet. Wait for Apple to finish processing, then run again.")
    build = data[0]
    print(f"Build {build['attributes']['version']} ({build['id']}).")
    return build["id"]


def set_what_to_test(build_id):
    existing = call("GET", f"/builds/{build_id}/betaBuildLocalizations")["data"]
    mine = next((l for l in existing if l["attributes"]["locale"] == "en-US"), None)
    if mine:
        call("PATCH", f"/betaBuildLocalizations/{mine['id']}",
             {"data": {"type": "betaBuildLocalizations", "id": mine["id"], "attributes": {"whatsNew": WHAT_TO_TEST}}})
    else:
        call("POST", "/betaBuildLocalizations", {"data": {
            "type": "betaBuildLocalizations",
            "attributes": {"locale": "en-US", "whatsNew": WHAT_TO_TEST},
            "relationships": {"build": {"data": {"type": "builds", "id": build_id}}},
        }})


def send_build(group_id, build_id):
    call("POST", f"/betaGroups/{group_id}/relationships/builds",
         {"data": [{"type": "builds", "id": build_id}]})
    current = call("GET", f"/builds/{build_id}/betaAppReviewSubmission", ok=(200, 404))
    state = ((current or {}).get("data") or {}).get("attributes", {}).get("betaReviewState")
    if state:
        print(f"Already submitted to Beta App Review: {state}.")
        return
    call("POST", "/betaAppReviewSubmissions", {"data": {
        "type": "betaAppReviewSubmissions",
        "relationships": {"build": {"data": {"type": "builds", "id": build_id}}},
    }}, ok=(200, 201, 409))
    print("Sent to Beta App Review. Apple usually answers within a day.")


def status():
    """Read-only: prints where each recent build and the Friends group stand."""
    app_id = find_app()
    builds = call("GET", "/builds", params={"filter[app]": app_id, "sort": "-uploadedDate", "limit": 5,
                                            "include": "buildBetaDetail,betaAppReviewSubmission,preReleaseVersion"})
    included = {(i["type"], i["id"]): i["attributes"] for i in builds.get("included", [])}
    print("Recent builds:")
    for b in builds["data"]:
        rel = b.get("relationships", {})
        def attrs(name, kind):
            data = (rel.get(name) or {}).get("data")
            return included.get((kind, data["id"]), {}) if data else {}
        detail = attrs("buildBetaDetail", "buildBetaDetails")
        review = attrs("betaAppReviewSubmission", "betaAppReviewSubmissions")
        version = attrs("preReleaseVersion", "preReleaseVersions").get("version", "?")
        a = b["attributes"]
        print(f"  {version} ({a['version']}): processing {a.get('processingState')}, "
              f"external {detail.get('externalBuildState')}, internal {detail.get('internalBuildState')}, "
              f"beta review {review.get('betaReviewState', 'not submitted')}, uploaded {a.get('uploadedDate')}")
    groups = call("GET", "/betaGroups", params={"filter[app]": app_id, "filter[name]": GROUP_NAME})["data"]
    for g in groups:
        ga = g["attributes"]
        gb = call("GET", f"/betaGroups/{g['id']}/builds", params={"fields[builds]": "version"})["data"]
        testers = call("GET", f"/betaGroups/{g['id']}/betaTesters", params={"limit": 200})["data"]
        print(f"Group {ga['name']} (internal={ga.get('isInternalGroup')}): builds {[x['attributes']['version'] for x in gb]}, "
              f"public link {ga.get('publicLink')} enabled={ga.get('publicLinkEnabled')} limit={ga.get('publicLinkLimit')}, "
              f"testers {len(testers)}")
    info = call("GET", f"/apps/{app_id}/betaAppLocalizations")["data"]
    for l in info:
        la = l["attributes"]
        print(f"Test info {la['locale']}: description {'set' if la.get('description') else 'MISSING'}, "
              f"feedback email {'set' if la.get('feedbackEmail') else 'MISSING'}, privacy URL {la.get('privacyPolicyUrl')}")
    rd = call("GET", f"/apps/{app_id}/betaAppReviewDetail")["data"]["attributes"]
    missing = [k for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail") if not rd.get(k)]
    print(f"Review contact: {'complete' if not missing else 'MISSING ' + ', '.join(missing)}, "
          f"demo account required={rd.get('demoAccountRequired')}, notes {'set' if rd.get('notes') else 'MISSING'}")


def main():
    if os.environ.get("STATUS_ONLY") == "true":
        status()
        return
    app_id = find_app()
    set_test_info(app_id)
    set_review_details(app_id)
    group_id = friends_group(app_id)
    build_id = pick_build(app_id)
    set_what_to_test(build_id)
    send_build(group_id, build_id)
    link = public_link(group_id)
    if link:
        print(f"::notice::Friends' TestFlight link: {link}")
    else:
        print("::notice::Public link appears once Apple approves the first build. Run this again then to print it.")
    print(json.dumps({"group": GROUP_NAME, "publicLink": link, "limit": LINK_LIMIT}))


if __name__ == "__main__":
    main()
