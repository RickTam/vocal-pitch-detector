"""Check source resources and optionally a compiled iOS .app against store locales."""
import json
import plistlib
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / "ios/PitchDetector"
RES = ROOT / "android/app/src/main/res"
STORE = """ar-SA bn-BD ca cs da de-DE el en-AU en-CA en-GB en-US es-ES es-MX fi
fr-CA fr-FR gu-IN he hi hr hu id it ja kn-IN ko ml-IN mr-IN ms nl-NL no or-IN
pa-IN pl pt-BR pt-PT ro ru sk sl-SI sv ta-IN te-IN th tr uk ur-PK vi zh-Hans zh-Hant""".split()


def ios_tag(locale):
    if locale in {"en-AU", "en-CA", "en-GB", "es-MX", "fr-CA", "pt-BR",
                  "pt-PT", "zh-Hans", "zh-Hant"}:
        return locale
    return "nb" if locale == "no" else locale.split("-")[0]


def strings(file):
    pairs = []
    for line in file.read_text().splitlines():
        if not line.strip():
            continue
        key, value = line.strip().removesuffix(";").split(" = ", 1)
        pairs.append((json.loads(key), json.loads(value)))
    assert len(pairs) == len(dict(pairs)), file
    return dict(pairs)


def android(file):
    entries = list(ET.parse(file).getroot())
    values = {e.attrib["name"]: e.text for e in entries}
    assert len(entries) == len(values) and all(values.values()), file
    return values


def check():
    native = json.loads((ROOT / "shared/paywall/Lifetime.json").read_text())
    assert set(native) == set("bn gu kn ml mr or pa ta te ur".split())
    for tag, copy in native.items():
        assert set(copy) == set("name description billing buy restore terms privacy close error".split()), tag
        assert all(value.strip() for value in copy.values()), tag
    if len(sys.argv) > 1:
        assert json.loads((Path(sys.argv[1]) / "Lifetime.json").read_text()) == native
    expected = strings(IOS / "en.lproj/Localizable.strings")
    default = android(RES / "values/strings.xml")
    config = {next(iter(e.attrib.values())) for e in ET.parse(RES / "xml/locales_config.xml").getroot()}
    tags = {ios_tag(loc) for loc in STORE}
    assert len(tags) == 50
    assert config == (tags - {"pt-BR"}) | {"pt"}
    assert default == android(RES / "values-en/strings.xml")
    for file in IOS.glob("*.swift"):
        source = file.read_text()
        keys = set(re.findall(r'String\(localized: "([^"]+)"', source))
        assert not (keys - expected.keys()), (file, keys - expected.keys())
    for tag in sorted(tags):
        folder = tag + ".lproj"
        for name in ["InfoPlist.strings", "Localizable.strings"]:
            values = strings(IOS / folder / name)
            assert all(v.strip() for v in values.values()), (tag, name)
            if name == "InfoPlist.strings":
                assert {"CFBundleDisplayName", "NSMicrophoneUsageDescription"} <= values.keys(), tag
            else:
                assert values.keys() == expected.keys(), tag
            if len(sys.argv) > 1:
                with open(Path(sys.argv[1]) / folder / name, "rb") as f:
                    assert plistlib.load(f) == values, (tag, name)
        suffix = {"zh-Hans": "zh", "zh-Hant": "b+zh+Hant", "id": "in",
                  "he": "iw", "pt-BR": "pt"}.get(tag, tag.replace("-", "-r"))
        translated = android(RES / ("values-" + suffix) / "strings.xml")
        assert translated.keys() == default.keys(), tag
    print(f"{len(tags)} locales checked, {len(expected)} iOS keys plus app name and microphone, {len(default)} Android keys")


if __name__ == "__main__":
    check()
