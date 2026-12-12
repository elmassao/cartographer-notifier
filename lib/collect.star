# Reads the KBs: every concept with a review_after. One concept_list per KB; the server caps a list at
# 1000 concepts, so a larger KB is read one map at a time, plus the concepts outside every map.
load("lib/util.star", "kb_call", "text")
load("lib/dates.star", "utc_day", "days_between")

LIST_LIMIT = 1000
FIELDS = ["review_after", "waiting_on"]

def _list(kb_name, scope):
    args = {"kb": kb_name, "limit": LIST_LIMIT, "fields": FIELDS}
    if scope:
        args["scope"] = scope
    r = kb_call("concept_list", args)
    if type(r) != "dict" or "results" not in r:
        fail("concept_list on %s: unexpected answer: %s" % (kb_name, str(r)[:200]))
    return r["results"], bool(r.get("truncated"))

def _maps(kb_name):
    r = kb_call("map_list", {"kb": kb_name})
    if type(r) == "dict":
        r = r.get("maps", [])
    if type(r) != "list":
        fail("map_list on %s: unexpected answer" % kb_name)
    return [text(m.get("map") or m.get("name")) for m in r if type(m) == "dict" and (m.get("map") or m.get("name"))]

def _dated(rows):
    return [x for x in rows if type(x.get("fields")) == "dict" and "review_after" in x["fields"]]

def read_kb(kb_name):
    """The concept_list rows of a KB that carry a review_after: {id, title, type, status, fields}."""
    rows, truncated = _list(kb_name, "")
    if not truncated:
        return _dated(rows)
    out = {}
    for m in _maps(kb_name):
        part, cut = _list(kb_name, m + "/")
        if cut:
            fail("concept_list on %s map %s has more than %d concepts: not supported yet" % (kb_name, m, LIST_LIMIT))
        for x in _dated(part):
            out[x["id"]] = x
    # the first page still covers what lies outside the maps, as far as it went
    for x in _dated(rows):
        out[x["id"]] = x
    return [out[k] for k in sorted(out)]

def select(kb_name, rows, today, upcoming_days, exclude_statuses):
    """The items to report from the rows of one KB, and the rows whose review_after is not a date.

    An item is {kb, id, title, status, waiting_on, day, delta}, delta being day minus today in days
    (negative = overdue, 0 = today). Kept: delta <= upcoming_days, status not excluded."""
    items = []
    invalid = []
    for x in rows:
        status = text(x.get("status"))
        if status in exclude_statuses:
            continue
        raw = text(x["fields"].get("review_after"))
        day = utc_day(raw)
        if not day:
            invalid.append({"kb": kb_name, "id": text(x.get("id")), "value": raw})
            continue
        delta = days_between(today, day)
        if delta > upcoming_days:
            continue
        items.append({
            "kb": kb_name,
            "id": text(x.get("id")),
            "title": text(x.get("title")) or text(x.get("id")),
            "status": status,
            "waiting_on": text(x["fields"].get("waiting_on")),
            "day": day,
            "delta": delta,
        })
    return sorted(items, key = lambda i: (i["day"], i["id"])), invalid

def collect(kbs, today, upcoming_days, exclude_statuses):
    """{"items": [...], "invalid": [...]} over every KB, items ordered by KB (as configured) then date."""
    items = []
    invalid = []
    for k in kbs:
        it, inv = select(k, read_kb(k), today, upcoming_days, exclude_statuses)
        items.extend(it)
        invalid.extend(inv)
    return {"items": items, "invalid": invalid}
