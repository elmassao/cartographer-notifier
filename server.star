# The server side: two read-only tools for the plugin's own Atlas page (page/), on the KB the page has open.
# The page never calls them directly: the Atlas relays each call as the signed-in user, so authorization and
# audit are those of an MCP call. server.star has no load(): the date helpers are a copy of lib/dates.star.

LIST_LIMIT = 1000
STATUS_PAGE = "services/deadlines"
STATUS_KEYS = ["notify_state", "last_check", "last_result", "destinations", "kbs", "schedule", "options"]

def _text(v):
    if v == None:
        return ""
    return v if type(v) == "string" else str(v)

def _norm(r):
    # kb.call may answer a list: the result and, with a pending push, {"sync_state", "last_error"}
    if type(r) == "list":
        for x in r:
            if type(x) == "dict" and "sync_state" not in x:
                return x
        return r[0] if r else None
    return r

# ---- dates (lib/dates.star)

def _digits(s):
    return len(s) > 0 and s.isdigit()

def _ymd(y, m, d):
    if not (_digits(y) and _digits(m) and _digits(d)) or len(y) != 4 or len(m) != 2 or len(d) != 2:
        return ""
    t = time.time(year = int(y, 10), month = int(m, 10), day = int(d, 10), location = "UTC")
    s = t.format("2006-01-02")
    return s if s == y + "-" + m + "-" + d else ""

def _utc_day(v):
    s = v.strip() if type(v) == "string" else ""
    if len(s) == 10 and s[4] == "-" and s[7] == "-":
        return _ymd(s[0:4], s[5:7], s[8:10])
    if len(s) < 20 or s[4] != "-" or s[7] != "-" or s[10] not in "Tt" or s[13] != ":" or s[16] != ":":
        return ""
    day = _ymd(s[0:4], s[5:7], s[8:10])
    hh, mm, ss = s[11:13], s[14:16], s[17:19]
    if not day or not (_digits(hh) and _digits(mm) and _digits(ss)) or int(hh, 10) > 23 or int(mm, 10) > 59 or int(ss, 10) > 60:
        return ""
    rest = s[19:]
    if rest[:1] == ".":
        frac = rest[1:]
        n = 0
        for c in frac.elems():
            if not c.isdigit():
                break
            n += 1
        if n == 0:
            return ""
        rest = frac[n:]
    offset = 0
    if rest in ["Z", "z"]:
        offset = 0
    elif len(rest) == 6 and rest[0] in "+-" and rest[3] == ":" and _digits(rest[1:3]) and _digits(rest[4:6]) and int(rest[1:3], 10) < 24 and int(rest[4:6], 10) < 60:
        offset = (int(rest[1:3], 10) * 60 + int(rest[4:6], 10)) * (1 if rest[0] == "+" else -1)
    else:
        return ""
    t = time.time(year = int(s[0:4], 10), month = int(s[5:7], 10), day = int(s[8:10], 10), hour = int(hh, 10), minute = int(mm, 10) - offset, location = "UTC")
    return t.format("2006-01-02")

def _days_between(a, b):
    ta = time.time(year = int(a[0:4], 10), month = int(a[5:7], 10), day = int(a[8:10], 10), location = "UTC")
    tb = time.time(year = int(b[0:4], 10), month = int(b[5:7], 10), day = int(b[8:10], 10), location = "UTC")
    return (tb.unix - ta.unix) // 86400

# ---- reading the KB

def _list(scope):
    args = {"limit": LIST_LIMIT, "fields": ["review_after", "waiting_on"]}
    if scope:
        args["scope"] = scope
    r = _norm(kb.call("concept_list", **args))
    if type(r) == "dict" and "results" in r:
        return r["results"], bool(r.get("truncated"))
    shape = type(r) + ((" " + ",".join(sorted(r.keys()))[:120]) if type(r) == "dict" else "")
    fail("concept_list: unexpected answer (%s)" % shape)

def _dated(rows):
    return [x for x in rows if type(x.get("fields")) == "dict" and "review_after" in x["fields"]]

def _rows():
    rows, truncated = _list("")
    if not truncated:
        return _dated(rows), False
    out = {}
    cut_any = False
    maps = _norm(kb.call("map_list"))
    if type(maps) == "dict":
        maps = maps.get("maps", [])
    for m in (maps if type(maps) == "list" else []):
        name = _text(m.get("map") or m.get("name")) if type(m) == "dict" else ""
        if not name:
            continue
        part, cut = _list(name + "/")
        cut_any = cut_any or cut
        for x in _dated(part):
            out[x["id"]] = x
    for x in _dated(rows):
        out[x["id"]] = x
    return [out[k] for k in sorted(out)], cut_any

def _today(tz):
    if tz and time.is_valid_timezone(tz):
        return time.now().in_location(tz).format("2006-01-02"), tz
    return time.now().in_location("UTC").format("2006-01-02"), "UTC"

def _int_arg(args, key, default, lo, hi):
    v = args.get(key, default)
    if type(v) == "string" and v.isdigit():
        v = int(v, 10)
    if type(v) == "float":
        v = int(v)
    if type(v) != "int":
        return default
    return max(lo, min(hi, v))

def deadlines(args):
    """The pages of this KB with a review_after, nearest first: overdue, today and within `upcoming_days`."""
    today, tz = _today(_text(args.get("timezone")))
    upcoming = _int_arg(args, "upcoming_days", 7, 0, 365)
    exclude = [s.strip() for s in _text(args.get("exclude_statuses")).split(",") if s.strip()]
    rows, truncated = _rows()
    items = []
    invalid = []
    later = 0
    for x in rows:
        status = _text(x.get("status"))
        if status in exclude:
            continue
        raw = _text(x["fields"].get("review_after"))
        day = _utc_day(raw)
        if not day:
            invalid.append({"id": _text(x.get("id")), "value": raw[:80]})
            continue
        delta = _days_between(today, day)
        if delta > upcoming:
            later += 1
            continue
        items.append({
            "id": _text(x.get("id")),
            "title": _text(x.get("title")) or _text(x.get("id")),
            "status": status,
            "waiting_on": _text(x["fields"].get("waiting_on"))[:300],
            "day": day,
            "delta": delta,
        })
    items = sorted(items, key = lambda i: (i["day"], i["id"]))
    return {"today": today, "timezone": tz, "upcoming_days": upcoming, "items": items, "later": later,
            "invalid": invalid[:20], "invalid_count": len(invalid), "truncated": truncated}

def status(args):
    """The plugin's status page in this KB (settings and last run, secrets masked), or found=false."""
    r = _norm(kb.call("concept_list", scope = STATUS_PAGE, fields = STATUS_KEYS, limit = 5))
    rows = r.get("results", []) if type(r) == "dict" else []
    for x in rows:
        if type(x) == "dict" and x.get("id") == STATUS_PAGE:
            f = x.get("fields") if type(x.get("fields")) == "dict" else {}
            return {"found": True, "id": STATUS_PAGE, "fields": {k: _text(f.get(k)) for k in STATUS_KEYS}}
    return {"found": False, "id": STATUS_PAGE}

_OBJ = {"type": "object"}

tool("due", deadlines, "Pages of this KB whose review_after is past, today or within upcoming_days (default 7), nearest first. Read-only.",
     params = {"type": "object", "properties": {
         "timezone": {"type": "string", "description": "IANA zone for what counts as today (default UTC)"},
         "upcoming_days": {"type": "integer", "description": "Also list pages due within this many days (0-365)"},
         "exclude_statuses": {"type": "string", "description": "Statuses to skip, comma separated"},
     }}, writes = False, atlas = True)
tool("status", status, "The deadlines plugin's status page in this KB: settings and last run, secrets masked. Read-only.",
     params = _OBJ, writes = False, atlas = True)
