# The digest, in English or Italian, in the formats the channels draw: plain text, Telegram/Pushover HTML,
# Discord/ntfy Markdown, Slack mrkdwn and a Teams Adaptive Card. KB text is untrusted: it is flattened to one line, clipped and escaped
# for the format it goes into, so a title can never become markup, a mention or a link of its own.
load("lib/util.star", "clip", "one_line", "pct")
load("lib/dates.star", "days_between")

LANGS = ["en", "it"]
STYLES = ["plain", "html", "md", "slack"]

_T = {
    "en": {
        "title": "KB deadlines",
        "overdue": ["%d overdue", "%d overdue"],
        "today": ["%d due today", "%d due today"],
        "upcoming": ["%d upcoming", "%d upcoming"],
        "sec_overdue": "Overdue",
        "sec_today": "Due today",
        "sec_upcoming": "Coming up",
        "ago": ["%d day ago", "%d days ago"],
        "in": ["in %d day", "in %d days"],
        "yesterday": "yesterday",
        "tomorrow": "tomorrow",
        "is_today": "today",
        "waiting": "Waiting on: ",
        "open_atlas": "Open the Atlas",
        "nothing": "No deadlines due.",
        "invalid": "%d review_after values are not dates (YYYY-MM-DD or RFC 3339): ",
        "test": "Test message from the Cartographer deadlines plugin.",
        "status": {"in-progress": "in progress", "blocked": "blocked", "open": "to do", "done": "done", "active": "active"},
        "months": ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"],
        "months_long": ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"],
        "days": ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"],
        "date_long": "%(wd)s %(m)s %(d)d",
        "date_short": "%(m)s %(d)d",
    },
    "it": {
        "title": "Scadenze KB",
        "overdue": ["%d scaduta", "%d scadute"],
        "today": ["%d in scadenza oggi", "%d in scadenza oggi"],
        "upcoming": ["%d in arrivo", "%d in arrivo"],
        "sec_overdue": "Scadute",
        "sec_today": "Scadono oggi",
        "sec_upcoming": "In arrivo",
        "ago": ["%d giorno fa", "%d giorni fa"],
        "in": ["tra %d giorno", "tra %d giorni"],
        "yesterday": "ieri",
        "tomorrow": "domani",
        "is_today": "oggi",
        "waiting": "In attesa di: ",
        "open_atlas": "Apri l'Atlas",
        "nothing": "Nessuna scadenza.",
        "invalid": "%d valori di review_after non sono date (YYYY-MM-DD o RFC 3339): ",
        "test": "Messaggio di prova dal plugin deadlines di Cartographer.",
        "status": {"in-progress": "in corso", "blocked": "bloccata", "open": "da fare", "done": "chiusa", "active": "attiva"},
        "months": ["gen", "feb", "mar", "apr", "mag", "giu", "lug", "ago", "set", "ott", "nov", "dic"],
        "months_long": ["gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno", "luglio", "agosto", "settembre", "ottobre", "novembre", "dicembre"],
        "days": ["lunedì", "martedì", "mercoledì", "giovedì", "venerdì", "sabato", "domenica"],
        "date_long": "%(wd)s %(d)d %(m)s",
        "date_short": "%(d)d %(m)s",
    },
}

_SECTIONS = [("overdue", "🔴"), ("today", "🟠"), ("upcoming", "🔵")]
_STATUS_ICON = {"blocked": "⛔", "in-progress": "🔧", "open": "📌"}

def tr(lang):
    return _T.get(lang, _T["en"])

def _n(t, key, n):
    return t[key][0 if n == 1 else 1] % n

def atlas_link(atlas_url, kb, concept):
    if not atlas_url:
        return ""
    base = atlas_url if atlas_url.endswith("/") else atlas_url + "/"
    return base + "?kb=" + pct(kb, "/") + "&concept=" + pct(concept, "/")

# ---- dates

def _weekday(day):
    return days_between("2024-01-01", day) % 7  # 2024-01-01 was a Monday

def date_long(t, day):
    return t["date_long"] % {"wd": t["days"][_weekday(day)], "d": int(day[8:10], 10), "m": t["months_long"][int(day[5:7], 10) - 1]}

def date_short(t, day):
    return t["date_short"] % {"d": int(day[8:10], 10), "m": t["months"][int(day[5:7], 10) - 1]}

def relative(t, delta):
    if delta == 0:
        return t["is_today"]
    if delta == -1:
        return t["yesterday"]
    if delta == 1:
        return t["tomorrow"]
    return _n(t, "ago", -delta) if delta < 0 else _n(t, "in", delta)

# ---- counting

def counts(items):
    o = len([i for i in items if i["delta"] < 0])
    d = len([i for i in items if i["delta"] == 0])
    return o, d, len(items) - o - d

def headline(items, lang):
    """One line for a notification title: "Scadenze KB: 2 scadute, 1 in scadenza oggi"."""
    t = tr(lang)
    o, d, u = counts(items)
    parts = []
    if o:
        parts.append(_n(t, "overdue", o))
    if d:
        parts.append(_n(t, "today", d))
    if u:
        parts.append(_n(t, "upcoming", u))
    return t["title"] + ": " + (", ".join(parts) if parts else t["nothing"])

# ---- escaping, one function per format

def esc_html(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")

_MD_SPECIAL = "\\*_~`|[]()#>-+!<"

def esc_md(s):
    out = []
    for c in s.elems():
        out.append("\\" + c if c in _MD_SPECIAL else c)
    return "".join(out)

def esc_slack(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("|", "¦")

def _bold(style, s):
    if style == "html":
        return "<b>" + esc_html(s) + "</b>"
    if style == "md":
        return "**" + esc_md(s) + "**"
    if style == "slack":
        return "*" + esc_slack(s) + "*"
    return s

def _text(style, s):
    if style == "html":
        return esc_html(s)
    if style == "md":
        return esc_md(s)
    if style == "slack":
        return esc_slack(s)
    return s

def _link(style, label, url):
    """label linked to url; plain text has no links, so the caller prints the URL on its own line."""
    if not url or style == "plain":
        return _bold(style, label) if style != "plain" else label
    if style == "html":
        return "<a href=\"" + esc_html(url) + "\">" + esc_html(label) + "</a>"
    if style == "md":
        return "[" + esc_md(label) + "](<" + url.replace(">", "%3E") + ">)"
    return "<" + url.replace("|", "%7C").replace(">", "%3E") + "|" + esc_slack(label) + ">"

# ---- the digest

def _section(delta):
    return "overdue" if delta < 0 else ("today" if delta == 0 else "upcoming")

def _map(cid):
    i = cid.find("/")
    return cid[:i] if i > 0 else ""

def _status(t, s):
    s = one_line(s)
    label = t["status"].get(s, s)
    icon = _STATUS_ICON.get(s, "")
    return (icon + " " + label) if icon else label

def _item(style, t, i, atlas_url, many_kbs):
    title = clip(one_line(i["title"]) or i["id"], 160)
    url = atlas_link(atlas_url, i["kb"], i["id"])
    lines = ["▸ " + _link(style, title, url)]
    meta = []
    if i["delta"] != 0:
        meta.append(date_short(t, i["day"]) + " (" + relative(t, i["delta"]) + ")")
    if i["status"]:
        meta.append(_status(t, i["status"]))
    where = _map(i["id"])
    if many_kbs:
        where = i["kb"] + (" › " + where if where else "")
    if where:
        meta.append("📁 " + where)
    if meta:
        lines.append("    " + _text(style, " · ".join(meta)))
    if i["waiting_on"]:
        lines.append("    ⏳ " + _text(style, t["waiting"] + clip(one_line(i["waiting_on"]), 240)))
    if style == "plain":
        lines.append("    " + (url if url else i["id"]))
    return lines

def _format(style, items, t, atlas_url, today, lang):
    kbs = []
    for i in items:
        if i["kb"] not in kbs:
            kbs.append(i["kb"])
    many = len(kbs) > 1
    title = "📅 " + _bold(style, t["title"]) + " · " + _text(style, date_long(t, today))
    if not many and kbs:
        title += " · " + _text(style, kbs[0])
    lines = []
    o, d, u = counts(items)
    summary = []
    if o:
        summary.append("🔴 " + _n(t, "overdue", o))
    if d:
        summary.append("🟠 " + _n(t, "today", d))
    if u:
        summary.append("🔵 " + _n(t, "upcoming", u))
    lines.append(_text(style, " · ".join(summary) if summary else t["nothing"]))
    for key, icon in _SECTIONS:
        sel = [i for i in items if _section(i["delta"]) == key]
        if not sel:
            continue
        lines.append("")
        label = t["sec_" + key]
        lines.append(icon + " " + _bold(style, label.upper() if style == "plain" else label))
        for i in sel:
            lines.extend(_item(style, t, i, atlas_url, many))
    if atlas_url and style != "plain" and items:
        lines.append("")
        lines.append("🗺 " + _link(style, t["open_atlas"], atlas_url))
    return {"title": title, "lines": lines}

# ---- Teams: an Adaptive Card. KB text goes only into TextRun elements of a RichTextBlock, which Teams draws as
# plain text (a TextBlock would read Markdown), so a title needs no escaping and cannot become markup or a link.

_CARD_MAX_ITEMS = 40
_SECTION_COLOR = {"overdue": "Attention", "today": "Warning", "upcoming": "Accent"}

def _runs(*runs):
    return {"type": "RichTextBlock", "inlines": [r for r in runs if r], "spacing": "None"}

def _run(s, **kw):
    r = {"type": "TextRun", "text": s}
    r.update(kw)
    return r

def _card_item(t, i, atlas_url, many_kbs):
    title = clip(one_line(i["title"]) or i["id"], 160)
    url = atlas_link(atlas_url, i["kb"], i["id"])
    head = _run(title, weight = "Bolder")
    if url.startswith("https://"):
        head["color"] = "Accent"
        head["selectAction"] = {"type": "Action.OpenUrl", "url": url}
    meta = []
    if i["delta"] != 0:
        meta.append(date_short(t, i["day"]) + " (" + relative(t, i["delta"]) + ")")
    if i["status"]:
        meta.append(_status(t, i["status"]))
    where = _map(i["id"])
    if many_kbs:
        where = i["kb"] + (" › " + where if where else "")
    if where:
        meta.append("📁 " + where)
    out = [_runs(head)]
    if meta:
        out.append(_runs(_run(" · ".join(meta), isSubtle = True, size = "Small")))
    if i["waiting_on"]:
        out.append(_runs(_run("⏳ " + t["waiting"] + clip(one_line(i["waiting_on"]), 240), isSubtle = True, size = "Small")))
    return {"type": "Container", "items": out, "spacing": "Small"}

def card(items, lang, atlas_url, today):
    """The digest as an Adaptive Card 1.4 (the content of a Teams message attachment)."""
    t = tr(lang)
    kbs = []
    for i in items:
        if i["kb"] not in kbs:
            kbs.append(i["kb"])
    many = len(kbs) > 1
    sub_title = date_long(t, today) + ((" · " + kbs[0]) if (not many and kbs) else "")
    o, d, u = counts(items)
    summary = []
    if o:
        summary.append("🔴 " + _n(t, "overdue", o))
    if d:
        summary.append("🟠 " + _n(t, "today", d))
    if u:
        summary.append("🔵 " + _n(t, "upcoming", u))
    body = [
        _runs(_run("📅 " + t["title"], size = "Large", weight = "Bolder")),
        _runs(_run(sub_title, isSubtle = True)),
        {"type": "RichTextBlock", "inlines": [_run(" · ".join(summary) if summary else t["nothing"], weight = "Bolder")], "spacing": "Medium"},
    ]
    shown = 0
    for key, icon in _SECTIONS:
        sel = [i for i in items if _section(i["delta"]) == key]
        if not sel:
            continue
        sec = [_runs(_run(icon + " " + t["sec_" + key], weight = "Bolder", color = _SECTION_COLOR[key]))]
        for i in sel:
            if shown >= _CARD_MAX_ITEMS:
                break
            sec.append(_card_item(t, i, atlas_url, many))
            shown += 1
        body.append({"type": "Container", "items": sec, "separator": True, "spacing": "Medium"})
    if shown < len(items):
        body.append(_runs(_run("… +%d" % (len(items) - shown), isSubtle = True)))
    c = {"$schema": "http://adaptivecards.io/schemas/adaptive-card.json", "type": "AdaptiveCard", "version": "1.4",
         "msteams": {"width": "Full"}, "body": body}
    if atlas_url.startswith("https://") and items:
        c["actions"] = [{"type": "Action.OpenUrl", "title": "🗺 " + t["open_atlas"], "url": atlas_url}]
    return c

def text_card(title, lines):
    """A plain message (a test) as an Adaptive Card: every line a TextRun."""
    body = [_runs(_run(title, weight = "Bolder"))]
    for line in lines:
        if line:
            body.append(_runs(_run(line)))
    return {"$schema": "http://adaptivecards.io/schemas/adaptive-card.json", "type": "AdaptiveCard", "version": "1.4",
            "msteams": {"width": "Full"}, "body": body}

def render(items, lang, atlas_url, today):
    """{"title", "lines"} in plain text, plus "styles": the same digest per format, and "headline" for a
    notification title. Each line stays whole when a channel splits a long digest."""
    t = tr(lang)
    msg = _format("plain", items, t, atlas_url, today, lang)
    msg["headline"] = headline(items, lang)
    msg["styles"] = {s: _format(s, items, t, atlas_url, today, lang) for s in STYLES if s != "plain"}
    msg["card"] = card(items, lang, atlas_url, today)
    return msg

def styled(msg, style):
    """msg in the given style, or its plain text when it has none (a test message)."""
    return msg.get("styles", {}).get(style) or {"title": msg["title"], "lines": msg["lines"]}

def render_invalid(invalid, lang):
    if not invalid:
        return ""
    t = tr(lang)
    shown = [x["kb"] + ":" + x["id"] for x in invalid[:10]]
    return (t["invalid"] % len(invalid)) + ", ".join(shown) + (" …" if len(invalid) > 10 else "")

def as_text(msg):
    return msg["title"] + "\n" + "\n".join(msg["lines"])
