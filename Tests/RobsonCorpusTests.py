"""Public-domain Robson index invariants; no access to a private interpretation file."""
from collections import Counter
import json
from pathlib import Path
import re
import hashlib

ROOT = Path(__file__).resolve().parents[1]
P = ROOT / "Resources/Robson1923.json"
corpus = json.loads(P.read_text())
assert corpus["schemaVersion"] == 1 and len(corpus["sources"]) == 1
source = corpus["sources"][0]
assert source["sha256"] == "c958ef03ff353b2a8f801267884c1048b7bbf9296c52678c310d67387b8c73c0"
assert source["publicationYear"] == 1923 and source["publisher"] == "Cecil Palmer, London"
assert source["originalURL"] == "https://archive.org/details/in.ernet.dli.2015.128091"
records = corpus["records"]
assert len(records) == source["sectionCount"] == 333
assert len({r["id"] for r in records}) == 333
covered = {r["starID"] for r in records}
assert covered == {84, 85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 95, 96, 97, 98,
                   99, 100, 101, 102, 104, 106, 108, 110, 111, 120, 122, 125, 126,
                   127, 129, 130}
counts = Counter(r["condition"] for r in records)
assert counts == Counter(general=30, conjunction=213, conditional=65,
                         rising=9, culminating=12, historical_example=2, source_gap=2)
pairs = []
for r in records:
    sid, cond, start, end = [r[k] for k in ("starID", "condition", "paragraphStart", "paragraphEnd")]
    assert r["source"] == source["fileName"] and r["sourceSHA256"] == source["sha256"]
    assert re.search(r"[А-ЯЁа-яё]", r["title"]) and re.search(r"[А-ЯЁа-яё]", r["body"])
    assert r["id"].startswith("robson1923-")
    assert (116 <= start <= end <= 219) or (sid, cond, start, end) == (95, "source_gap", 257, 257)
    assert not any(start <= missing <= end for missing in (120, 135))
    if cond == "conjunction":
        assert len(r["planetIDs"]) == 1 and 1 <= r["planetIDs"][0] <= 9
        pair = f"star-conjunction:{r['planetIDs'][0]}:{sid}"
        assert r["bindings"] == [pair] and r["aspectAngle"] == 0
        pairs.append(pair)
    elif cond in ("general", "source_gap"):
        assert r["bindings"] == [f"star:{sid}"] and r["aspectAngle"] is None
    else:
        assert r["bindings"] == [] and r["aspectAngle"] is None
    if cond not in ("source_gap",):
        assert "Не медицинская рекомендация и не научно подтверждённый прогноз." in r["body"]
    if cond == "conditional":
        assert "приложение не проверяет его выполнение" in r["body"]
assert len(pairs) == len(set(pairs)) == 213
assert {r["starID"] for r in records if r["condition"] == "general"} == covered - {95, 97}
assert {r["starID"] for r in records if r["condition"] == "source_gap"} == {95, 97}
assert all("Плеяды (по Альционе)" in r["title"] and "стр. 182" in r["body"]
           for r in records if r["condition"] == "conjunction" and r["starID"] == 129)
assert any("104. Vertex" in r["originalTitle"] and r["starID"] == 130 and r["bindings"] == ["star:130"] for r in records)
assert not any("star:20" in r["bindings"] for r in records)
print(json.dumps({"suite":"robson-1923-index","passed":8,"records":len(records),
                  "verifiedCatalogIDs":len(covered),"exactConjunctions":len(pairs),
                  "conditionalNotAutoBound":counts["conditional"]+counts["rising"]+counts["culminating"],
                  "indexSHA256":hashlib.sha256(P.read_bytes()).hexdigest()}))
