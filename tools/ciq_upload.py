#!/usr/bin/env python3
"""Upload a new version of an existing app to the Garmin Connect IQ store.

Garmin has no public upload API. This script signs in through Garmin SSO and
calls the same endpoints the developer dashboard's "Upload new version" page
uses, so it can break if Garmin changes the dashboard. Approach based on
NxT-Solutions/Traceway (MIT), tools/connectiq_store.py.

Environment:
  GARMIN_USERNAME, GARMIN_PASSWORD  Garmin account that owns the app (no 2FA)
  CIQ_STORE_APP_ID                  Store app id: the UUID in the app's store URL,
                                    https://apps.garmin.com/apps/<this-id>

Usage:
  ciq_upload.py check                               sign in and find the app; no changes
  ciq_upload.py status                              print what Garmin reports for the app
  ciq_upload.py screenshots A.png [B.png ...]       replace the store screenshots (old ones backed up)
  ciq_upload.py upload --iq App.iq --version 1.2.3  upload a new version
"""
import argparse
import http.cookiejar
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
import uuid

API = "https://apps.garmin.com/api/ciq-developerservices"
SERVICE = "https://apps.garmin.com/api/auth/login?returnTo=%2Fen-US%2Fdeveloper%2Fdashboard"
SIGN_IN = "https://sso.garmin.com/sso/signin?" + urllib.parse.urlencode(
    {"service": SERVICE, "clientId": "APPS_LIBRARY", "embedWidget": "true"})
UA = ("Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/130.0 Safari/537.36")
UUID_RE = re.compile(r"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}")


def fail(msg):
    print(f"::error::{msg}")
    sys.exit(1)


def redact(text):
    return re.sub(r"(ticket|token|session|cookie)=[^&\s\"']+", r"\1=***", text, flags=re.I)


class Store:
    def __init__(self):
        self.jar = http.cookiejar.CookieJar()
        self.opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(self.jar))

    def request(self, method, url, body=None, headers=None):
        h = {"User-Agent": UA}
        h.update(headers or {})
        req = urllib.request.Request(url, data=body, headers=h, method=method)
        try:
            with self.opener.open(req, timeout=120) as resp:
                return resp.read()
        except urllib.error.HTTPError as e:
            detail = e.read()[:500].decode("utf-8", "replace")
            fail(f"{method} {redact(url.split('?')[0])} -> HTTP {e.code}: {redact(detail)}")

    def json(self, method, url, payload=None):
        body = None if payload is None else json.dumps(payload).encode()
        headers = {"Accept": "application/json"}
        if body is not None:
            headers["Content-Type"] = "application/json"
        raw = self.request(method, url, body, headers)
        return json.loads(raw) if raw.strip() else None

    def sign_in(self, username, password):
        page = self.request("GET", SIGN_IN).decode("utf-8", "replace")
        fields = {}
        for tag in re.findall(r"<input\b[^>]*>", page, flags=re.I):
            if re.search(r'type\s*=\s*["\']hidden["\']', tag, flags=re.I):
                name = re.search(r'name\s*=\s*["\']([^"\']*)["\']', tag)
                value = re.search(r'value\s*=\s*["\']([^"\']*)["\']', tag)
                if name:
                    fields[name.group(1)] = value.group(1) if value else ""
        fields.update({"username": username, "password": password, "embed": "true"})
        result = self.request("POST", SIGN_IN, urllib.parse.urlencode(fields).encode(), {
            "Content-Type": "application/x-www-form-urlencoded",
            "Origin": "https://sso.garmin.com",
            "Referer": SIGN_IN,
        }).decode("utf-8", "replace")
        ticket = re.search(r"ticket=([A-Za-z0-9-]+)", result)
        if not ticket:
            status = re.search(r'var status\s*=\s*"([^"]*)"', result)
            if status and status.group(1) == "FAIL":
                fail("Garmin rejected the username or password.")
            fail("Garmin sign-in returned no ticket. Two-step verification, a captcha, "
                 "or a changed sign-in page can cause this.")
        self.request("GET", SERVICE + "&ticket=" + ticket.group(1))
        if not any("apps.garmin.com" in c.domain for c in self.jar):
            fail("Signed in to Garmin SSO but got no apps.garmin.com session.")

    def developer_for(self, app_id):
        info = self.json("GET", f"{API}/developers")
        candidates = list(dict.fromkeys(UUID_RE.findall(json.dumps(info))))
        for dev in candidates:
            raw = self.request("GET", f"{API}/developers/{dev}/apps?locale=en-US")
            if app_id.lower() in raw.decode("utf-8", "replace").lower():
                return dev
        fail(f"No developer on this Garmin account owns app {app_id}. "
             "Check CIQ_STORE_APP_ID and the Garmin account.")

    def status(self, dev, app_id):
        """Print version/status/date fields Garmin reports for the app (read-only)."""
        def walk(node, path, out):
            if isinstance(node, dict):
                for k, v in node.items():
                    walk(v, f"{path}.{k}" if path else k, out)
            elif isinstance(node, list):
                for i, v in enumerate(node[:20]):
                    walk(v, f"{path}[{i}]", out)
            elif re.search(r"version|status|state|date|published|beta|pending|review|screenshot|hero|icon",
                           path.split(".")[-1], re.I) and len(str(node)) < 200:
                out.append(f"  {path} = {node}")
        query = urllib.parse.urlencode({"isShadowApp": "false"})
        for label, url in [
            ("metadata", f"{API}/developers/{dev}/apps/{app_id}/metadata?{query}"),
            ("apps list", f"{API}/developers/{dev}/apps?locale=en-US"),
        ]:
            data = self.json("GET", url)
            if label == "apps list":
                apps = data if isinstance(data, list) else next(
                    (v for v in (data or {}).values() if isinstance(v, list)), [])
                data = [a for a in apps if app_id.lower() in json.dumps(a).lower()]
            out = []
            walk(data, "", out)
            print(f"--- {label} ---")
            print("\n".join(out[:150]) or "  (no matching fields)")

    @staticmethod
    def multipart(field, path, content_type):
        boundary = "ciq" + uuid.uuid4().hex
        with open(path, "rb") as f:
            data = f.read()
        body = (f"--{boundary}\r\n"
                f'Content-Disposition: form-data; name="{field}"; '
                f'filename="{os.path.basename(path)}"\r\n'
                f"Content-Type: {content_type}\r\n\r\n").encode() + data + \
               f"\r\n--{boundary}--\r\n".encode()
        return body, {"Accept": "application/json", "Content-Type": f"multipart/form-data; boundary={boundary}"}

    def screenshots(self, dev, app_id, paths, backup_dir):
        """Replace the store screenshots: back up the old ones, upload the new ones,
        then delete the old ones (only after every upload succeeded)."""
        app = f"{API}/developers/{dev}/apps/{app_id}"
        meta = self.json("GET", f"{app}/metadata?isShadowApp=false") or {}
        old = meta.get("screenshotIds") or []
        urls = (meta.get("appFileCoordinates") or {}).get("screenshotUrls") or []
        os.makedirs(backup_dir, exist_ok=True)
        for i, url in enumerate(urls):
            with open(os.path.join(backup_dir, f"old-screenshot-{i}.img"), "wb") as f:
                f.write(self.request("GET", url))
        print(f"Backed up {len(urls)} existing screenshot(s).")
        for n, path in enumerate(paths):
            body, headers = self.multipart("screenshotFile", path, "image/png")
            self.request("POST", f"{app}/screenshots?orderValue={n}&juniorAppUpdate=false", body, headers)
            print(f"Uploaded {os.path.basename(path)}.")
        for sid in old:
            self.request("DELETE", f"{app}/screenshots/{sid}?juniorAppUpdate=false")
        print(f"Removed {len(old)} old screenshot(s).")

    def metadata(self, dev, app_id, out_path):
        """Save the full store listing JSON (read-only) and print its shape."""
        meta = self.json("GET", f"{API}/developers/{dev}/apps/{app_id}/metadata?isShadowApp=false")
        with open(out_path, "w") as f:
            json.dump(meta, f, indent=1)

        def shape(node, path, depth):
            if depth > 3:
                return
            if isinstance(node, dict):
                for k, v in node.items():
                    kind = type(v).__name__
                    extra = f" = {str(v)[:70]!r}" if not isinstance(v, (dict, list)) else ""
                    print(f"{'  ' * depth}{k}: {kind}{extra}")
                    shape(v, f"{path}.{k}", depth + 1)
            elif isinstance(node, list) and node:
                print(f"{'  ' * depth}[0] of {len(node)}")
                shape(node[0], path + "[0]", depth + 1)
        shape(meta, "", 0)

    # Fields the dashboard's "Edit Details" form sends back unchanged (as in Traceway's sync).
    KEPT_FIELDS = ("additionalAndroidAppUrls", "additionalIosAppUrls", "betaApp", "shadowApp",
                   "selectedActivityTypes", "requiringExternalSubscription", "requestingTips",
                   "category", "subCategory", "policyUrl", "devEmail", "sourceUrl", "videoUrl",
                   "reviewNotificationActive", "migrationAllowed", "hardwareProductUrl",
                   "iosAppUrl", "androidAppUrl", "externalAppVersion")

    def listing(self, dev, app_id, description, cover, whats_new, apply, public=False, policy_url=None, email=None):
        """Change only the English description, What's New and the cover image. Everything
        else is copied from the current listing. Without apply, only prints the plan."""
        app = f"{API}/developers/{dev}/apps/{app_id}"
        current = self.json("GET", f"{app}/metadata?isShadowApp=false")
        if not isinstance(current, dict) or not isinstance(current.get("localizedAppModel"), list):
            fail("The listing does not look like what the dashboard reads; not changing anything.")
        details = {k: current[k] for k in self.KEPT_FIELDS if k in current}
        details["paymentModel"] = current.get("paymentModel") or 0
        if public:
            details["betaApp"] = False
        if policy_url:
            details["policyUrl"] = policy_url
        if email:
            details["devEmail"] = email
        details["selectedAntPlusProfiles"] = {
            "selectedAntPlusProfiles": (current.get("selectedAntPlusProfiles") or {}).get("selectedAntPlusProfiles") or []}
        # An empty country list means "everywhere"; the form then sends every country.
        countries = current.get("selectedCountries") or []
        if not countries:
            countries = [c["id"] for c in self.json("GET", f"{API}/references/countries")]
        details["selectedCountries"] = countries
        models = []
        for model in current["localizedAppModel"]:
            model = {k: v for k, v in model.items() if k != "heroImageBase64Encoded"}
            if model.get("appLocale") == "en":
                if description is not None:
                    model["appDescription"] = description
                if whats_new is not None:
                    model["appWhatsNew"] = whats_new
            model.setdefault("deleteHeroImage", False)
            models.append(model)
        details["localizedAppModel"] = models

        print("Current description:\n  " + (current["localizedAppModel"][0].get("appDescription") or "")[:200])
        print(f"New description: {len(description or '')} characters")
        print(f"Cover image: {cover or 'unchanged'}")
        print("Fields sent: " + ", ".join(sorted(details)))
        print(f"Countries sent: {len(countries)}")
        print(f"Beta: {current.get('betaApp')} -> {details.get('betaApp')}; privacy policy: {details.get('policyUrl')}")
        print("Contact email: " + ("changed" if email and email != current.get("devEmail") else "unchanged"))
        if not apply:
            print("Preview only; nothing changed.")
            return
        parts = []
        boundary = "ciq" + uuid.uuid4().hex
        body = b""
        if cover:
            with open(cover, "rb") as f:
                data = f.read()
            ctype = "image/png" if cover.endswith(".png") else "image/jpeg"
            body += (f"--{boundary}\r\nContent-Disposition: form-data; name=\"iconFile\"; "
                     f"filename=\"{os.path.basename(cover)}\"\r\nContent-Type: {ctype}\r\n\r\n").encode() + data + b"\r\n"
        body += (f"--{boundary}\r\nContent-Disposition: form-data; name=\"appMetadata\"; filename=\"blob\"\r\n"
                 f"Content-Type: application/json\r\n\r\n").encode() + json.dumps(details).encode() + b"\r\n"
        body += f"--{boundary}--\r\n".encode()
        self.request("PUT", app, body, {"Accept": "application/json",
                                        "Content-Type": f"multipart/form-data; boundary={boundary}"})
        print("Listing saved.")

    def upload(self, dev, app_id, iq_path, version):
        body, headers = self.multipart("appBinaryFile", iq_path, "application/octet-stream")
        query = urllib.parse.urlencode(
            {"isNewAppVersion": "true", "appVersion": version, "appId": app_id})
        raw = self.request("POST", f"{API}/iqFiles/validate?{query}", body, headers)
        temp = re.search(r'"tempFileId"\s*:\s*"?([^",}\s]+)', raw.decode("utf-8", "replace"))
        if not temp:
            fail("Garmin did not accept the .iq file: " + redact(raw[:500].decode("utf-8", "replace")))
        query = urllib.parse.urlencode({"locale": "en-US", "juniorAppUpdate": "false"})
        self.json("POST", f"{API}/developers/{dev}/apps/{app_id}/version?{query}",
                  {"tempFileId": temp.group(1), "appVersion": version})


def main():
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("check")
    sub.add_parser("status")
    ls = sub.add_parser("listing")
    ls.add_argument("--description", help="text file with the new English description")
    ls.add_argument("--whats-new", help="text for What's New")
    ls.add_argument("--cover", help="500x500 PNG/JPEG cover image (under 300 KB)")
    ls.add_argument("--apply", action="store_true", help="actually save; default is a preview")
    ls.add_argument("--public", action="store_true", help="switch the listing out of beta")
    ls.add_argument("--policy-url", help="privacy policy link")
    ls.add_argument("--email", help="developer contact email shown on the listing")
    md = sub.add_parser("metadata")
    md.add_argument("out")
    shots = sub.add_parser("screenshots")
    shots.add_argument("--backup-dir", default="store-backup")
    shots.add_argument("png", nargs="+")
    up = sub.add_parser("upload")
    up.add_argument("--iq", required=True)
    up.add_argument("--version", required=True)
    args = p.parse_args()

    user, pw = os.environ.get("GARMIN_USERNAME"), os.environ.get("GARMIN_PASSWORD")
    app_id = os.environ.get("CIQ_STORE_APP_ID", "").strip()
    if not user or not pw:
        fail("GARMIN_USERNAME and GARMIN_PASSWORD must be set.")
    if not UUID_RE.fullmatch(app_id):
        fail("CIQ_STORE_APP_ID must be the app's store UUID (from https://apps.garmin.com/apps/<id>).")
    if args.cmd == "upload" and not re.fullmatch(r"\d+\.\d+\.\d+", args.version):
        fail(f"Version must look like 1.2.3, got {args.version!r}.")

    store = Store()
    store.sign_in(user, pw)
    print("Signed in to Garmin.")
    dev = store.developer_for(app_id)
    print("Found the app on this developer account.")
    if args.cmd == "status":
        store.status(dev, app_id)
    if args.cmd == "listing":
        desc = open(args.description).read().strip() if args.description else None
        if desc is not None and len(desc) > 4000:
            fail("Description is over 4000 characters.")
        if args.cover and os.path.getsize(args.cover) > 300 * 1024:
            fail("Cover image is over 300 KB.")
        store.listing(dev, app_id, desc, args.cover, args.whats_new, args.apply, args.public, args.policy_url,
                      os.environ.get("CIQ_CONTACT_EMAIL") or None)
    if args.cmd == "metadata":
        store.metadata(dev, app_id, args.out)
    if args.cmd == "screenshots":
        store.screenshots(dev, app_id, args.png, args.backup_dir)
        store.status(dev, app_id)
    if args.cmd == "upload":
        store.upload(dev, app_id, args.iq, args.version)
        print(f"Uploaded version {args.version}. Garmin may take a few minutes to process it.")


if __name__ == "__main__":
    main()
