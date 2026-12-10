#!/usr/bin/env bash
# Uploads installer/build/MUSHclient-Setup.exe and installer/build/mushclient-version.txt
# to the GitHub release 'mushclient' of jlvp1998/frontier-soundpack (made if missing,
# never marked "latest"). Existing assets are swapped: upload as new-<name>, delete old, rename.
# Run in Git Bash after build-installer.ps1:  bash installer/publish.sh
# Uses the GitHub token from git's credential helper (never printed).
set -euo pipefail
REPO="jlvp1998/frontier-soundpack"
TAG="mushclient"
HERE="$(cd "$(dirname "$0")" && pwd)"
BUILD="$HERE/build"
API="https://api.github.com/repos/$REPO"
T="$BUILD/tmp"

TOKEN="$(printf 'protocol=https\nhost=github.com\n\n' | git credential fill | sed -n 's/^password=//p')"
[ -n "$TOKEN" ] || { echo "No GitHub token from git credential fill"; exit 1; }
AUTH=(-H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" -H "X-GitHub-Api-Version: 2022-11-28")

for f in MUSHclient-Setup.exe mushclient-version.txt; do
  [ -f "$BUILD/$f" ] || { echo "Missing $BUILD/$f - run build-installer.ps1 first"; exit 1; }
done
mkdir -p "$T"
VERSION="$(head -n1 "$BUILD/mushclient-version.txt" | tr -d '\r\n')"

json() { python -c "import sys,json; d=json.load(sys.stdin); print($1)"; }

code=$(curl -s -o "$T/rel.json" -w '%{http_code}' "${AUTH[@]}" "$API/releases/tags/$TAG")
if [ "$code" = "404" ]; then
  echo "Making release $TAG"
  body=$(python -c "import json;print(json.dumps({'tag_name':'$TAG','target_commitish':'main','name':'MUSHclient for Starfall Frontier','body':'Installer for MUSHclient with the Starfall Frontier soundpack. Download MUSHclient-Setup.exe and run it. MUSHclient checks this release for updates (mushcheck, mushupdate, Help > Check for Updates).','draft':False,'prerelease':False,'make_latest':'false'}))")
  curl -sf "${AUTH[@]}" -X POST "$API/releases" -d "$body" -o "$T/rel.json"
elif [ "$code" != "200" ]; then
  echo "GitHub said $code for the release"; exit 1
fi
RID=$(json "d['id']" < "$T/rel.json")
echo "Release id $RID, version $VERSION"

for f in MUSHclient-Setup.exe mushclient-version.txt; do
  curl -sf "${AUTH[@]}" "$API/releases/$RID/assets?per_page=100" -o "$T/assets.json"
  old=$(python -c "import json,sys;a=[x['id'] for x in json.load(sys.stdin) if x['name']=='$f'];print(a[0] if a else '')" < "$T/assets.json")
  stale=$(python -c "import json,sys;a=[x['id'] for x in json.load(sys.stdin) if x['name']=='new-$f'];print(a[0] if a else '')" < "$T/assets.json")
  [ -n "$stale" ] && curl -sf "${AUTH[@]}" -X DELETE "$API/releases/assets/$stale"
  ctype="application/octet-stream"; [ "${f##*.}" = "txt" ] && ctype="text/plain"
  up="$f"; [ -n "$old" ] && up="new-$f"
  echo "Uploading $f"
  curl -sf "${AUTH[@]}" -H "Content-Type: $ctype" --data-binary @"$BUILD/$f" \
    "https://uploads.github.com/repos/$REPO/releases/$RID/assets?name=$up" -o "$T/up.json"
  if [ -n "$old" ]; then
    new=$(json "d['id']" < "$T/up.json")
    curl -sf "${AUTH[@]}" -X DELETE "$API/releases/assets/$old"
    curl -sf "${AUTH[@]}" -X PATCH "$API/releases/assets/$new" -d "{\"name\":\"$f\"}" -o /dev/null
  fi
done
rm -rf "$T"

for f in MUSHclient-Setup.exe mushclient-version.txt; do
  echo "$(curl -sIL -o /dev/null -w '%{http_code}' "https://github.com/$REPO/releases/download/$TAG/$f") https://github.com/$REPO/releases/download/$TAG/$f"
done
