#!/usr/bin/env python3
"""Apply Blizzard's hotfixes to the DB2 tables PB reads from wago.tools.

    python tools/hotfixes.py --check
    python tools/hotfixes.py --record
    python tools/hotfixes.py --show <build> <Table> [record ...]
    python tools/hotfixes.py --selftest

A hotfix changes the game's data with no new build number: the 12-08
WoW: Forever hotfix cut the reagents of 191 reputation recipes and the
build stayed 1.60.1.71346. wago.tools' DB2 CSVs (db2/<Table>/csv) are the
build's own files and leave hotfixes out, so every tool that reads one
passes the CSV text through patch_text() before it reads a row.

wago.tools also gives each CSV with the hotfixes applied (the DB2 page's
Use Hotfixes box, useHotfixes=1). patch_text() reads the table both ways
and applies the rows that differ, by ID, to the text it is given, so a
CSV a tool keeps on disk gets them too. Two downloads a table, cached for
the run.

--check is a release gate. For the build each client's data is baked
from and every table PB reads, it hashes the rows the hotfixes change and
compares them with tools/hotfixes_baked.json, which --record writes after
the data refresh. Anything new exits 10: run the data refresh again
before the release.
"""
import argparse, csv, hashlib, io, json, os, re, sys, time, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, ".."))
BAKED = os.path.join(HERE, "hotfixes_baked.json")
URL = "https://wago.tools/db2/%s/csv?build=%s"
UA = {"User-Agent": "ProfessionBuddy-bake"}

# Every DB2 table a PB tool reads, by client (--check reads these).
TABLES = {
    "forever": ["SkillLineAbility", "SkillLine", "SpellName", "SpellEffect", "SpellReagents",
                "SpellTotems", "TotemCategory", "ItemXBonusTree", "SpellCastingRequirements",
                "SpellFocusObject", "TradeSkillCategory", "ItemSparse", "ItemEffect",
                "ItemXItemEffect", "SpellCooldowns", "SpellCategories", "SpellCategory",
                "FactionTemplate", "ItemDisenchantLoot", "Item"],
    "tbc": ["SpellTotems", "TotemCategory", "ItemSparse", "SpellCastingRequirements",
            "SpellFocusObject", "SpellEffect", "SpellCooldowns", "SpellCategories",
            "SpellCategory", "FactionTemplate"],
}

_fixes = {}


def log(msg):
    print(msg, file=sys.stderr, flush=True)


def build_number(build):
    return str(build).split(".")[-1]


def download(table, build, hot):
    url = URL % (table, build) + ("&useHotfixes=1" if hot else "")
    for attempt in range(1, 7):
        try:
            req = urllib.request.Request(url, headers=UA)
            return urllib.request.urlopen(req, timeout=300).read().decode("utf-8")
        except OSError as err:   # 520-524 under load
            log("  retry %s (%d): %s" % (url, attempt, err))
            time.sleep(10 * attempt)
    sys.exit("hotfixes: could not read %s from wago.tools" % url)


def parse(text):
    reader = csv.reader(io.StringIO(text, newline=""))
    header = next(reader)
    if "ID" not in header:
        sys.exit("hotfixes: no ID column in " + ",".join(header[:5]))
    idcol = header.index("ID")
    return header, {int(float(r[idcol])): r for r in reader if r}


def same_row(a, b):
    """The two CSVs print some floats to different places (0.40000000596
    and 0.40000000596046), so a float that agrees to 1e-9 is the same."""
    if a is None or len(a) != len(b):
        return False
    for x, y in zip(a, b):
        if x != y:
            try:
                fx, fy = float(x), float(y)
            except ValueError:
                return False
            if abs(fx - fy) > 1e-9 * max(1.0, abs(fx)):
                return False
    return True


def diff(plain, hot):
    """(header, {record: its hotfixed row, None when the hotfix deletes it})
    from the build's own CSV text and the hotfixed one."""
    header, a = parse(plain)
    header2, b = parse(hot)
    if header != header2:
        sys.exit("hotfixes: the hotfixed CSV's columns differ from the build's")
    out = {rec: row for rec, row in b.items() if not same_row(a.get(rec), row)}
    out.update({rec: None for rec in a if rec not in b})
    return header, out


def fixes(build, table):
    """The rows this build's hotfixes change in the table, read once a run."""
    key = (build, table)
    if key not in _fixes:
        _fixes[key] = diff(download(table, build, False), download(table, build, True))
    return _fixes[key]


def patch_text(text, table, build, report=None):
    """The CSV text with this build's hotfixes applied. Applying them twice
    changes nothing, so a CSV already patched can pass through again."""
    fheader, fixed = fixes(build, table)
    if not fixed:
        return text
    reader = csv.reader(io.StringIO(text, newline=""))
    header = next(reader)
    if header != fheader:
        sys.exit("hotfixes: %s's columns differ from wago.tools' for build %s, so nothing "
                 "is patched" % (table, build))
    idcol = header.index("ID")
    body = [r for r in reader if r]
    pos = {int(float(r[idcol])): i for i, r in enumerate(body)}
    changed = added = deleted = 0
    gone = set()
    for rec, new in sorted(fixed.items()):
        if new is None:
            if rec in pos:
                gone.add(pos[rec])
                deleted += 1
        elif rec in pos:
            if body[pos[rec]] != new:
                body[pos[rec]] = new
                changed += 1
        else:
            pos[rec] = len(body)
            body.append(new)
            added += 1
    body = [r for i, r in enumerate(body) if i not in gone]
    out = io.StringIO(newline="")
    w = csv.writer(out, lineterminator="\n")
    w.writerow(header)
    w.writerows(body)
    msg = "  hotfixes %s %s: %d changed, %d added, %d deleted" % (
        table, build_number(build), changed, added, deleted)
    log(msg)
    if report is not None:
        report.append(msg.strip())
    return out.getvalue()


def stamp(build, table):
    """[rows the hotfixes change, a hash of them]."""
    _, fixed = fixes(build, table)
    h = hashlib.sha256(json.dumps(sorted(fixed.items())).encode("utf-8")).hexdigest()[:16]
    return [len(fixed), h]


def baked_builds():
    """{client: build} from the data files' stamps."""
    out = {}
    for client, path in (("forever", os.path.join(REPO, "ProfessionBuddy", "Data", "Forever", "Alchemy.lua")),
                         ("tbc", os.path.join(REPO, "ProfessionBuddy", "Data", "Cooldowns.lua"))):
        txt = open(path, encoding="utf-8").read()
        m = re.search(r"(\d+\.\d+\.\d+\.\d+)", txt)
        if not m:
            sys.exit("hotfixes: no build stamp in " + path)
        out[client] = m.group(1)
    return out


def snapshot():
    """{build: {table: stamp()}} for the builds the data is baked from."""
    snap = {}
    for client, build in baked_builds().items():
        for t in TABLES[client]:
            snap.setdefault(build, {})[t] = stamp(build, t)
    return snap


def check():
    baked = {}
    if os.path.isfile(BAKED):
        with open(BAKED, encoding="utf-8") as fh:
            baked = json.load(fh)
    now, stale = snapshot(), []
    for build, tables in now.items():
        for t, key in tables.items():
            was = baked.get(build, {}).get(t)
            if key != was and (key[0] or was):
                stale.append("%s %s: the hotfixes change %d rows (%s); the data was baked with %s" %
                             (build, t, key[0], key[1],
                              was and "%d rows (%s)" % tuple(was) or "none recorded"))
    for b in now:
        print("hotfixes for build %s: %d tables checked" % (b, len(now[b])))
    if stale:
        print("NEWER hotfixes than the baked data:")
        for line in stale:
            print("  " + line)
        print("Run the data refresh again (every tool applies hotfixes), then "
              "python tools/hotfixes.py --record.")
        sys.exit(10)
    print("UP TO DATE -- the data was baked with every hotfix wago.tools has.")
    sys.exit(0)


def record():
    """Write the hotfixes the data was baked with, so one that lands after
    the refresh shows up in --check."""
    snap = snapshot()
    with open(BAKED, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(snap, fh, indent=1, sort_keys=True)
        fh.write("\n")
    print("wrote", BAKED)


def selftest():
    """patch_text on made-up tables: change, add, delete, twice, a local
    CSV with other rows, columns that differ."""
    global download
    real = download
    tables = {
        ("T", False): "ID,A,B_0,B_1\n1,1,1,1\n2,2,2,2\n3,3,3,3\n",
        ("T", True): "ID,A,B_0,B_1\n1,7,5,6\n3,3,3,3\n4,8,1,2\n",
        ("U", False): "ID,A\n1,1\n",
        ("U", True): "ID,A,B\n1,1,2\n",
        ("F", False): "ID,A\n1,0.40000000596\n",
        ("F", True): "ID,A\n1,0.40000000596046\n",
    }
    download = lambda table, build, hot: tables[(table, hot)]
    _fixes.clear()
    try:
        base = tables[("T", False)]
        want = tables[("T", True)]
        got = patch_text(base, "T", "1.0.0.1")
        assert got == want, got
        assert patch_text(got, "T", "1.0.0.1") == want, "twice"
        # A kept CSV with a row wago.tools' build lacks keeps that row.
        got = patch_text("ID,A,B_0,B_1\n1,1,1,1\n9,9,9,9\n", "T", "1.0.0.1")
        assert got == "ID,A,B_0,B_1\n1,7,5,6\n9,9,9,9\n4,8,1,2\n", got
        assert stamp("1.0.0.1", "T")[0] == 3, "stamp counts changed rows"
        assert stamp("1.0.0.1", "F")[0] == 0, "a float printed longer is no change"
        try:
            patch_text("ID,A\n1,1\n", "U", "1.0.0.1")
            raise AssertionError("columns that differ must stop the patch")
        except SystemExit:
            pass
    finally:
        download = real
        _fixes.clear()
    print("hotfixes selftest PASS")


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--check", action="store_true", help="release gate: is any hotfix newer than the data?")
    ap.add_argument("--record", action="store_true", help="after a data refresh: note the hotfixes it read")
    ap.add_argument("--show", nargs="+", metavar="ARG", help="BUILD TABLE [RECORD ...]")
    ap.add_argument("--selftest", action="store_true", help="patch made-up tables, no network")
    a = ap.parse_args()
    if a.selftest:
        selftest()
    elif a.check:
        check()
    elif a.record:
        record()
    elif a.show:
        build, table, recs = a.show[0], a.show[1], {int(x) for x in a.show[2:]}
        header, fixed = fixes(build, table)
        print(",".join(header))
        for rec, row in sorted(fixed.items()):
            if not recs or rec in recs:
                print(rec, "DELETED" if row is None else ",".join(row))
    else:
        ap.error("--check, --record or --show")


if __name__ == "__main__":
    main()
