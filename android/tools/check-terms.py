"""Keep shared user-facing labels identical across all four languages."""
import json
from pathlib import Path
import re

root = Path(__file__).resolve().parents[2]
words = root / "android/app/src/main/java/app/vinyltone/lab/Words.kt"
rows = re.findall(r'"(\w+)" to listOf\((.*)\),', words.read_text())
android = {key: json.loads("[" + values + "]") for key, values in rows}
required = set("enable disable processing amp demo file equalizer ampTitle recordNoise appearance".split())
for i, locale in enumerate(["ru", "en", "es", "zh-Hans"]):
    path = root / "Assets/Localizations" / (locale + ".lproj") / "Localizable.strings"
    apple = dict(re.findall(r'^"(\w+)" = "(.*)";', path.read_text(), re.M))
    shared = android.keys() & apple.keys()
    if required - shared:
        raise SystemExit(f"{locale} missing {required - shared}")
    for key in sorted(shared):
        if android[key][i] != apple[key]:
            raise SystemExit(f"{locale} {key} differs between Android and Apple")
    print(f"{locale} · {len(shared)} shared labels match")
