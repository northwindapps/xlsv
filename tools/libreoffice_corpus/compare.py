#!/usr/bin/env python3
"""Diff XLSV's readExcel2 output (results/out) against the reference manifest.

Writes results/report.md (summary + worst sheets) and results/details.json.
Empty-string contents are ignored on both sides (styled blanks).
"""
import collections
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
RESULTS = os.path.join(HERE, "results")
OUT = os.path.join(RESULTS, "out")


def col_letters(n):
    s = ""
    while n > 0:
        n, r = divmod(n - 1, 26)
        s = chr(65 + r) + s
    return s


def same_number(a, b):
    try:
        return float(a) == float(b)
    except ValueError:
        return False


def main():
    manifest = json.load(open(os.path.join(RESULTS, "manifest.json")))
    failures = {}
    fpath = os.path.join(RESULTS, "failures.tsv")
    if os.path.exists(fpath):
        for line in open(fpath):
            if "\t" in line:
                k, v = line.rstrip("\n").split("\t", 1)
                failures[k] = v

    rows, totals = [], collections.Counter()
    for entry in manifest:
        base = os.path.basename(entry["file"])
        for sh in entry["sheets"]:
            if "skip" in sh or sh.get("n") is None:
                totals["not loadable by design (%s)" % sh.get("skip", "non-sheetN.xml path")] += 1
                continue
            sid = "%s#%d" % (base, sh["n"])
            row = {"id": sid, "sheet": sh["name"], "target": sh["target"],
                   "flags": [k for k in ("noRefCells", "implicitRows", "prefixedXml") if sh.get(k)]}
            res_path = os.path.join(OUT, sid.replace("/", "_") + ".json")
            if sid in failures:
                row["status"] = failures[sid]
            elif not os.path.exists(res_path):
                row["status"] = "not run"
            else:
                res = json.load(open(res_path))
                row["seconds"] = round(res.get("seconds", 0), 3)
                if "tableStyle" in res:
                    row["tableStyle"] = res["tableStyle"]
                if "conditionalFormat" in res:
                    row["conditionalFormat"] = res["conditionalFormat"]
                if res.get("noOutput"):
                    row["status"] = "no output (readExcel2 threw / bailed)"
                else:
                    got, dup = {}, 0
                    for loc, val in zip(res["location"], res["content"]):
                        c, r = loc.split(",")
                        ref = col_letters(int(c)) + r
                        if ref in got:
                            dup += 1
                        if val != "":
                            got[ref] = val
                    if len(res["location"]) != len(res["content"]):
                        row["lengthMismatch"] = [len(res["location"]), len(res["content"])]
                    exp = sh["cells"]
                    missing = sorted(set(exp) - set(got))
                    extra = sorted(set(got) - set(exp))
                    wrong = [(k, exp[k], got[k]) for k in sorted(set(exp) & set(got)) if exp[k] != got[k]]
                    numfmt = [w for w in wrong if same_number(w[1], w[2])]
                    wrong = [w for w in wrong if not same_number(w[1], w[2])]
                    loaded = res.get("loadedSheetArchivePath", "")
                    row.update(expected=len(exp), missing=len(missing), extra=len(extra),
                               wrong=len(wrong), numberFormatOnly=len(numfmt), duplicateLocations=dup,
                               samples={"missing": [(k, exp[k][:60]) for k in missing[:5]],
                                        "extra": [(k, got[k][:60]) for k in extra[:5]],
                                        "wrong": [(k, e[:60], g[:60]) for k, e, g in wrong[:5]]})
                    if loaded and loaded != sh["target"]:
                        row["wrongSheetLoaded"] = loaded
                    if sh.get("noReference"):
                        row["status"] = "loaded, no reference (%s)" % sh["noReference"][:40]
                        totals[row["status"]] += 1
                        rows.append(row)
                        continue
                    bad = missing or extra or wrong or dup or "wrongSheetLoaded" in row or "lengthMismatch" in row
                    row["status"] = "MISMATCH" if bad else "ok"
            totals[row["status"]] += 1
            rows.append(row)

    json.dump(rows, open(os.path.join(RESULTS, "details.json"), "w"), ensure_ascii=False, indent=1)

    def score(r):
        return (r["status"] != "ok", r.get("missing", 0) + r.get("extra", 0) + r.get("wrong", 0))

    lines = ["# XLSV vs LibreOffice xlsx corpus\n", "| status | sheets |", "|---|---|"]
    lines += ["| %s | %d |" % kv for kv in totals.most_common()]
    lines.append("\n## Problem sheets (worst first)\n")
    for r in sorted((r for r in rows if r["status"] != "ok"), key=score, reverse=True):
        lines.append("### %s  (%s)  %s" % (r["id"], r["sheet"], r["status"]))
        if r["flags"]:
            lines.append("- flags: %s" % ", ".join(r["flags"]))
        if "expected" in r:
            lines.append("- expected %d, missing %d, extra %d, wrong %d, dupLocations %d, numFmtOnly %d"
                         % (r["expected"], r["missing"], r["extra"], r["wrong"], r["duplicateLocations"], r["numberFormatOnly"]))
            for kind in ("missing", "extra", "wrong"):
                if r["samples"][kind]:
                    lines.append("- %s: %s" % (kind, json.dumps(r["samples"][kind], ensure_ascii=False)))
        for k in ("wrongSheetLoaded", "lengthMismatch"):
            if k in r:
                lines.append("- %s: %s" % (k, r[k]))
        lines.append("")
    styled = [r for r in rows if "tableStyle" in r]
    if styled:
        lines.append("## Sheets with Excel table styles (loaded cells in a table / with table fill / bold)\n")
        lines += ["- %s (%s): %d / %d / %d" % ((r["id"], r["sheet"]) + tuple(r["tableStyle"])) for r in styled]
        lines.append("")
    cf = [r for r in rows if "conditionalFormat" in r]
    if cf:
        lines.append("## Sheets with conditional formatting (supported rules / cells matched)\n")
        lines += ["- %s (%s): %d / %d" % ((r["id"], r["sheet"]) + tuple(r["conditionalFormat"])) for r in cf]
        lines.append("")
    slow = sorted((r for r in rows if r.get("seconds", 0) > 2), key=lambda r: -r["seconds"])[:10]
    if slow:
        lines.append("## Slowest loads\n")
        lines += ["- %s: %.2fs" % (r["id"], r["seconds"]) for r in slow]
    open(os.path.join(RESULTS, "report.md"), "w").write("\n".join(lines) + "\n")
    print("\n".join(lines[:3 + len(totals)]))
    print("report: %s" % os.path.join(RESULTS, "report.md"))


if __name__ == "__main__":
    main()
