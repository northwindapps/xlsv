#!/usr/bin/env python3
"""Build the "expected" side of the LibreOffice-corpus import comparison.

Independent, stdlib-only reader of the raw sheet XML (no CoreXLSX, no
openpyxl) that mirrors the *conventions* of ExcelHelper.readExcel2 so the two
can be diffed cell by cell:

  * shared string (t="s")  -> concatenated <t> text of the <si>, phonetic <rPh> runs excluded
  * inline string          -> concatenated <is><t> text, <rPh> excluded
  * formula with text      -> "=" + formula text  (readExcel2 prefixes "=")
  * anything else          -> raw <v> text (numbers/bools/errors unformatted)
  * text starting with = or ' -> one extra leading apostrophe (CellText.fromFile)
  * cells with no value    -> omitted (readExcel2 emits "" for styled blanks; compare.py ignores "")

Unlike readExcel2 it honours the spec's optional `r` attributes (implicit
row/column positions) and namespace prefixes, and records when a sheet relied
on them -- those are exactly the cases worth checking XLSV against.

usage: make_expected.py <corpus_dir> <manifest.json>
"""
import json
import os
import posixpath
import re
import sys
import zipfile
import xml.etree.ElementTree as ET

REL_NS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"


def local(tag):
    return tag.rsplit("}", 1)[-1].rsplit(":", 1)[-1]


def has_prefix(raw_xml_head):
    # e.g. <x:worksheet ...> -- readExcel2's parser runs with
    # shouldProcessNamespaces=false and matches bare element names only.
    return re.search(rb"<[A-Za-z_][\w.-]*:(worksheet|sheetData|row|c)\b", raw_xml_head) is not None


def text_excluding_phonetic(elem):
    out = []

    def walk(e, in_rph):
        name = local(e.tag)
        in_rph = in_rph or name == "rPh"
        if name == "t" and not in_rph:
            out.append(e.text or "")
        for ch in e:
            walk(ch, in_rph)

    walk(elem, False)
    return "".join(out)


def col_to_letters(n):
    s = ""
    while n > 0:
        n, r = divmod(n - 1, 26)
        s = chr(65 + r) + s
    return s


def letters_to_col(s):
    n = 0
    for ch in s:
        n = n * 26 + (ord(ch.upper()) - 64)
    return n


REF_RE = re.compile(r"^\$?([A-Za-z]{1,3})\$?(\d+)$")


def resolve(base_dir, target):
    if target.startswith("/"):
        return target.lstrip("/")
    return posixpath.normpath(posixpath.join(base_dir, target))


def read_rels(z, rels_path, base_dir):
    rels = {}
    if rels_path not in z.namelist():
        return rels
    root = ET.fromstring(z.read(rels_path))
    for r in root:
        if local(r.tag) != "Relationship" or r.get("TargetMode") == "External":
            continue
        rels[r.get("Id")] = (r.get("Type", ""), resolve(base_dir, r.get("Target", "")))
    return rels


def parse_sheet(data, sst):
    root = ET.fromstring(data)
    cells = {}
    no_ref_cells = 0
    implicit_rows = 0
    row_no = 0
    for row in root.iter():
        if local(row.tag) != "row":
            continue
        r_attr = row.get("r")
        if r_attr and r_attr.isdigit():
            row_no = int(r_attr)
        else:
            row_no += 1
            implicit_rows += 1
        col_no = 0
        for c in row:
            if local(c.tag) != "c":
                continue
            ref = c.get("r")
            m = REF_RE.match(ref) if ref else None
            if m:
                col_no = letters_to_col(m.group(1))
                this_row = int(m.group(2))
            else:
                col_no += 1
                this_row = row_no
                no_ref_cells += 1
            t = c.get("t", "n")
            v = f = is_ = None
            for ch in c:
                n = local(ch.tag)
                if n == "v":
                    v = ch.text or ""
                elif n == "f":
                    f = ch.text
                elif n == "is":
                    is_ = text_excluding_phonetic(ch)
            if t == "s":
                if v is None:
                    continue
                try:
                    val = sst[int(v)]
                except (ValueError, IndexError):
                    val = "<<bad sst index %s>>" % v
            elif f:
                val = "=" + f
            elif t == "inlineStr" or is_ is not None:
                val = is_ if is_ is not None else (v or "")
            elif v is not None:
                val = v
            else:
                continue
            if val == "":
                continue
            if not f and val[0] in "='":
                val = "'" + val   # CellText.fromFile: text starting with = or ' gets an apostrophe
            cells[col_to_letters(col_no) + str(this_row)] = val
    return cells, no_ref_cells, implicit_rows


def process(path):
    entry = {"file": path, "sheets": []}
    try:
        z = zipfile.ZipFile(path)
    except Exception as e:  # encrypted (OLE container), truncated, etc.
        entry["error"] = "not a zip: %s" % e
        return entry
    with z:
        names = set(z.namelist())
        root_rels = read_rels(z, "_rels/.rels", "")
        wb_path = next((t for (ty, t) in root_rels.values() if ty.endswith("/officeDocument")), "xl/workbook.xml")
        if wb_path not in names:
            entry["error"] = "no workbook part (%s)" % wb_path
            return entry
        wb_dir = posixpath.dirname(wb_path)
        wb_rels = read_rels(z, posixpath.join(wb_dir, "_rels", posixpath.basename(wb_path) + ".rels"), wb_dir)

        sst = []
        for ty, t in wb_rels.values():
            if ty.endswith("/sharedStrings") and t in names:
                try:
                    sroot = ET.fromstring(z.read(t))
                    sst = [text_excluding_phonetic(si) for si in sroot if local(si.tag) == "si"]
                except (ET.ParseError, zipfile.BadZipFile, EOFError, OSError) as e:
                    entry["sstError"] = str(e)

        wb = ET.fromstring(z.read(wb_path))
        for s in wb.iter():
            if local(s.tag) != "sheet":
                continue
            rid = s.get("{%s}id" % REL_NS) or next((v for k, v in s.attrib.items() if local(k) == "id" and k != "sheetId"), None)
            ty, target = wb_rels.get(rid, ("", None))
            sh = {"name": s.get("name"), "target": target}
            if not ty.endswith("/worksheet"):
                sh["skip"] = "not a worksheet (%s)" % ty.rsplit("/", 1)[-1]
                entry["sheets"].append(sh)
                continue
            m = re.search(r"sheet(\d+)\.xml$", target or "")
            sh["n"] = int(m.group(1)) if m else None
            if target not in names:
                sh["skip"] = "sheet part missing"
                entry["sheets"].append(sh)
                continue
            try:
                data = z.read(target)
                cells, no_ref, implicit_rows = parse_sheet(data, sst)
            except (ET.ParseError, zipfile.BadZipFile, EOFError, OSError) as e:
                # still loadable by XLSV (it extracts with skipCRC32) -- run it for
                # crash/hang detection, there's just nothing to diff against
                sh.update(cells={}, noReference="unreadable sheet part: %s" % e)
                entry["sheets"].append(sh)
                continue
            sh.update(cells=cells, noRefCells=no_ref, implicitRows=implicit_rows,
                      prefixedXml=has_prefix(data[:4096]))
            entry["sheets"].append(sh)
    return entry


def main():
    corpus, out = sys.argv[1], sys.argv[2]
    files = sorted(os.path.join(corpus, f) for f in os.listdir(corpus)
                   if f.lower().endswith((".xlsx", ".xlsm")) and not f.startswith("."))
    manifest = [process(p) for p in files]
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    with open(out, "w") as fh:
        json.dump(manifest, fh, ensure_ascii=False)
    sheets = [s for e in manifest for s in e["sheets"]]
    print("files=%d unreadable=%d sheets=%d loadable(sheetN.xml)=%d cells=%d"
          % (len(manifest), sum("error" in e for e in manifest), len(sheets),
             sum(1 for s in sheets if s.get("n") is not None and "skip" not in s),
             sum(len(s.get("cells", {})) for s in sheets)))
    print("sheets with r-less cells: %d   implicit rows: %d   namespace-prefixed: %d   non-sheetN.xml path: %d"
          % (sum(1 for s in sheets if s.get("noRefCells")),
             sum(1 for s in sheets if s.get("implicitRows")),
             sum(1 for s in sheets if s.get("prefixedXml")),
             sum(1 for s in sheets if "cells" in s and s.get("n") is None)))
    many = [e["file"] for e in manifest if sum(1 for s in e["sheets"] if (s.get("n") or 0) >= 10)]
    print("files with sheet10+ (sheet1.xml suffix-collision candidates): %d" % len(many))


if __name__ == "__main__":
    main()
