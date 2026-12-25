"""Generate separate AltStore Classic feeds from published stable GitHub releases."""
import hashlib
import json
import os
import plistlib
import re
import subprocess
import tempfile
import zipfile
from pathlib import Path

REPO = os.environ.get("GITHUB_REPOSITORY", "yangang01/LiveContainer")
SITE = "https://github.com/" + REPO
RAW = "https://raw.githubusercontent.com/" + REPO
ICON = RAW + "/main/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon1024.png"
ROOT = "Payload/LiveContainer.app/"
OUTPUT = Path(os.environ.get("SOURCE_DIR", "feeds"))


def stable(release):
    return (not release["draft"] and not release["prerelease"]
            and re.fullmatch(r"(?:fullscreen-)?v?\d+\.\d+\.\d+", release["tag_name"]))


def inspect_ipa(path):
    entitlements, privacy = set(), {}
    with zipfile.ZipFile(path) as z, tempfile.TemporaryDirectory() as tmp:
        paths = [ROOT] + [name[:-10] for name in z.namelist()
                          if re.fullmatch(ROOT.replace(".", r"\.") + r"PlugIns/[^/]+\.appex/Info\.plist", name)]
        for base in paths:
            info = plistlib.loads(z.read(base + "Info.plist"))
            if base == ROOT:
                app = info
            privacy.update({k: v for k, v in info.items() if "UsageDescription" in k and isinstance(v, str)})
            binary = Path(tmp) / "binary"
            binary.write_bytes(z.read(base + info["CFBundleExecutable"]))
            result = subprocess.run(["codesign", "-d", "--entitlements", "-", "--xml", str(binary)],
                                    capture_output=True)
            if result.stdout:
                entitlements.update(plistlib.loads(result.stdout))
            elif result.returncode and b"not signed" not in result.stderr:
                raise RuntimeError(result.stderr.decode())
    return dict(bundle=app["CFBundleIdentifier"], version=app["CFBundleShortVersionString"],
                build=str(app["CFBundleVersion"]), minimum=app.get("MinimumOSVersion", "15.0"),
                entitlements=sorted(entitlements), privacy=privacy)


def fetch(asset):
    with tempfile.TemporaryDirectory() as tmp:
        ipa = Path(tmp) / "app.ipa"
        url = asset["browser_download_url"]
        if not url.startswith(SITE + "/releases/download/"):
            raise ValueError(url)
        subprocess.run(["curl", "-fsSL", "--retry", "3", "--max-time", "180", "-o", ipa, url], check=True)
        digest = hashlib.sha256(ipa.read_bytes()).hexdigest()
        if ipa.stat().st_size != asset["size"] or (asset.get("digest") and asset["digest"] != "sha256:" + digest):
            raise ValueError("Invalid asset " + url)
        return dict(inspect_ipa(ipa), sha256=digest)


def save(name, data):
    (OUTPUT / name).write_text(json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True) + "\n")


def generate(releases, cache):
    used = {}
    for filename, suffix in [("apps.json", ""), ("sidestore.json", "+SideStore")]:
        versions, seen, entitlements, privacy = [], set(), set(), {}
        title = "LiveContainer" + suffix
        for release in releases:
            asset = next((a for a in release["assets"] if a["name"] == title + ".ipa"
                          and a["state"] == "uploaded"), None)
            if not asset:
                continue
            key = str(asset["id"]) + ":" + asset["updated_at"]
            meta = used[key] = cache.get(key) or fetch(asset)
            if meta["bundle"] != "com.kdt.livecontainer":
                raise ValueError("Unexpected bundle ID: " + meta["bundle"])
            identity = meta["version"], meta["build"]
            if identity in seen:
                continue
            seen.add(identity)
            entitlements.update(meta["entitlements"])
            privacy = {**meta["privacy"], **privacy}
            versions.append(dict(version=identity[0], buildVersion=identity[1],
                                 marketingVersion=release["tag_name"], date=release["published_at"],
                                 localizedDescription=release.get("body") or release["tag_name"],
                                 downloadURL=asset["browser_download_url"], size=asset["size"],
                                 sha256=meta["sha256"], minOSVersion=meta["minimum"]))
        if not versions:
            raise ValueError("No stable IPA for " + title)
        latest = versions[0]
        app = dict(name=title, bundleIdentifier="com.kdt.livecontainer", developerName=REPO.split("/")[0],
                   localizedDescription=title + " 正式版，跟踪 " + REPO + " 的正式发布。", iconURL=ICON,
                   versions=versions, appPermissions=dict(entitlements=sorted(entitlements), privacy=privacy),
                   version=latest["version"], versionDate=latest["date"], size=latest["size"],
                   downloadURL=latest["downloadURL"], versionDescription=latest["localizedDescription"])
        save(filename, dict(name=title + " · 正式版", identifier=REPO.replace("/", ".") + "." + filename.split(".")[0],
                            sourceURL=RAW + "/altstore/" + filename, iconURL=ICON, website=SITE + "/releases",
                            apps=[app], news=[]))
        print(filename, latest["marketingVersion"], latest["version"], latest["buildVersion"], len(versions))
    save("metadata.json", used)


if __name__ == "__main__":
    OUTPUT.mkdir(exist_ok=True)
    cache = OUTPUT / "metadata.json"
    pages = json.loads(subprocess.check_output(["gh", "api", "--paginate", "--slurp",
                                                f"repos/{REPO}/releases?per_page=100"]))
    releases = [r for page in pages for r in page if stable(r)]
    generate(sorted(releases, key=lambda r: r["published_at"], reverse=True),
             json.loads(cache.read_text()) if cache.exists() else {})
