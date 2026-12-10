# Builds FrontierSoundpack.mpackage (a zip Mudlet installs) from frontier.lua.
# Run: python build.py   (from this folder). Bump SP.pkgversion in frontier.lua first;
# version.txt is written from it, and installed copies offer spupdate when it changes.
import os, re, zipfile, datetime
from xml.sax.saxutils import escape

here = os.path.dirname(os.path.abspath(__file__))
src = open(os.path.join(here, "frontier.lua"), encoding="utf-8").read()
if any(ord(c) > 127 for c in src):
    raise SystemExit("frontier.lua must be plain ASCII")
ver = re.search(r'SP\.pkgversion = "([\d.]+)"', src).group(1)

xml = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE MudletPackage>
<MudletPackage version="1.001">
    <ScriptPackage>
        <Script isActive="yes" isFolder="no">
            <name>Starfall Frontier Soundpack</name>
            <packageName>FrontierSoundpack</packageName>
            <script>%s</script>
            <eventHandlerList />
        </Script>
    </ScriptPackage>
</MudletPackage>
""" % escape(src, {'"': "&quot;"})

config = """mpackage = [[FrontierSoundpack]]
author = [[Starfall Frontier]]
title = [[Starfall Frontier Soundpack]]
description = [[Sounds for Starfall Frontier (adultlife.chrisduffley.com port 4000): the game's sounds, ambience and music, downloaded by itself from GitHub. Type sphelp in the game for the commands.]]
version = [[%s]]
created = [[%s]]
""" % (ver, datetime.date.today().isoformat())

out = os.path.join(here, "FrontierSoundpack.mpackage")
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("config.lua", config)
    z.writestr("FrontierSoundpack.xml", xml)
open(os.path.join(here, "version.txt"), "w", newline="\n").write(ver + "\n")
print("Built", out, "version", ver)
