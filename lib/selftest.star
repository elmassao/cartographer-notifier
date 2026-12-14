# Offline checks: no KB, no network, no file.
load("lib/util.star", "csv", "clip", "clip_bytes", "one_line", "pct", "form", "norm_response", "cplen")
load("lib/dates.star", "utc_day", "days_between", "parse_hhmm")
load("lib/collect.star", "select")
load("lib/render.star", "render", "headline", "atlas_link", "date_long", "relative", "tr")
load("lib/providers.star", "chunks", "fit_lines", "teams_url")
load("lib/schedule.star", "pending_channels", "due")
load("lib/secrets.star", "parse_env", "mask")
load("lib/status.star", "page_fields")

def _eq(errs, name, got, want):
    if got != want:
        errs.append("%s: got %r, want %r" % (name, got, want))

def run():
    errs = []

    # review_after as Cartographer reads it
    _eq(errs, "date", utc_day("2026-12-07"), "2026-12-07")
    _eq(errs, "date spaces", utc_day(" 2026-12-07 "), "2026-12-07")
    _eq(errs, "not a day", utc_day("2026-02-31"), "")
    _eq(errs, "month 13", utc_day("2026-13-01"), "")
    _eq(errs, "rfc3339 Z", utc_day("2026-12-07T23:30:00Z"), "2026-12-07")
    _eq(errs, "rfc3339 +01:00 to previous UTC day", utc_day("2026-12-08T00:30:00+01:00"), "2026-12-07")
    _eq(errs, "rfc3339 -05:00 to next UTC day", utc_day("2026-12-07T22:00:00-05:00"), "2026-12-08")
    _eq(errs, "rfc3339 fraction", utc_day("2026-12-07T10:00:00.123Z"), "2026-12-07")
    _eq(errs, "no zone is not a date", utc_day("2026-12-07T10:00:00"), "")
    _eq(errs, "words", utc_day("next week"), "")
    _eq(errs, "not a string", utc_day(None), "")
    _eq(errs, "days forward", days_between("2026-12-11", "2026-12-18"), 7)
    _eq(errs, "days back across a year", days_between("2027-01-02", "2026-12-30"), -3)
    _eq(errs, "hhmm", parse_hhmm("09:05"), 545)
    _eq(errs, "hhmm bad", parse_hhmm("9:05"), -1)
    _eq(errs, "hhmm 24", parse_hhmm("24:00"), -1)

    # helpers
    _eq(errs, "csv", csv(" a, b,,a ,c "), ["a", "b", "c"])
    _eq(errs, "clip", clip("àèìòù", 3), "àè…")
    _eq(errs, "clip_bytes", clip_bytes("àèìòù", 7), "àè…")
    _eq(errs, "one_line", one_line("a\nb\t c\x00"), "a b c")
    _eq(errs, "pct", pct("a b/è", "/"), "a%20b/%C3%A8")
    _eq(errs, "form", form([("k", "a&b=c")]), "k=a%26b%3Dc")
    _eq(errs, "sync state dropped", norm_response([{"results": []}, {"sync_state": "pending", "last_error": ""}]), {"results": []})
    _eq(errs, "json default", json.decode("{bad", default = None), None)

    # selection
    rows = [
        {"id": "a/old", "title": "Old", "status": "blocked", "fields": {"review_after": "2026-12-07", "waiting_on": "someone"}},
        {"id": "a/today", "title": "Today", "status": "open", "fields": {"review_after": "2026-12-11"}},
        {"id": "a/soon", "title": "Soon", "status": "open", "fields": {"review_after": "2026-12-13"}},
        {"id": "a/done", "title": "Done", "status": "done", "fields": {"review_after": "2026-12-01"}},
        {"id": "a/bad", "title": "Bad", "status": "open", "fields": {"review_after": "soon"}},
    ]
    items, invalid = select("kb1", rows, "2026-12-11", 0, ["done"])
    _eq(errs, "select ids", [i["id"] for i in items], ["a/old", "a/today"])
    _eq(errs, "select delta", [i["delta"] for i in items], [-4, 0])
    _eq(errs, "select invalid", [x["id"] for x in invalid], ["a/bad"])
    items2, _ = select("kb1", rows, "2026-12-11", 2, [])
    _eq(errs, "select upcoming + all statuses", [i["id"] for i in items2], ["a/done", "a/old", "a/today", "a/soon"])

    # rendering
    _eq(errs, "headline en", headline(items, "en"), "KB deadlines: 1 overdue, 1 due today")
    _eq(errs, "headline it", headline(items2, "it"), "Scadenze KB: 2 scadute, 1 in scadenza oggi, 1 in arrivo")
    _eq(errs, "headline empty", headline([], "en"), "KB deadlines: No deadlines due.")
    _eq(errs, "atlas link", atlas_link("https://x.example/ui", "kb 1", "a/b"), "https://x.example/ui/?kb=kb%201&concept=a/b")
    msg = render(items, "en", "", "2026-12-11")
    _eq(errs, "render title", msg["title"], "📅 KB deadlines · Friday December 11 · kb1")
    _eq(errs, "render lines", msg["lines"], [
        "🔴 1 overdue · 🟠 1 due today",
        "", "🔴 OVERDUE",
        "▸ Old", "    Dec 7 (4 days ago) · ⛔ blocked · 📁 a", "    ⏳ Waiting on: someone", "    a/old",
        "", "🟠 DUE TODAY",
        "▸ Today", "    📌 to do · 📁 a", "    a/today",
    ])
    _eq(errs, "date it", date_long(tr("it"), "2026-12-12"), "sabato 12 dicembre")
    _eq(errs, "relative", [relative(tr("it"), d) for d in [-5, -1, 0, 1, 3]], ["5 giorni fa", "ieri", "oggi", "domani", "tra 3 giorni"])
    evil = [{"kb": "k", "id": "m/x", "title": "<b>a</b> & [x](y) *z* <!channel>", "status": "", "waiting_on": "", "day": "2026-12-11", "delta": 0}]
    m = render(evil, "en", "https://a.example/ui/", "2026-12-11")
    _eq(errs, "html escaped", m["styles"]["html"]["lines"][3], "▸ <a href=\"https://a.example/ui/?kb=k&amp;concept=m/x\">&lt;b&gt;a&lt;/b&gt; &amp; [x](y) *z* &lt;!channel&gt;</a>")
    _eq(errs, "md escaped", m["styles"]["md"]["lines"][3], "▸ [\\<b\\>a\\</b\\> & \\[x\\]\\(y\\) \\*z\\* \\<\\!channel\\>](<https://a.example/ui/?kb=k&concept=m/x>)")
    _eq(errs, "slack escaped", m["styles"]["slack"]["lines"][3], "▸ <https://a.example/ui/?kb=k&concept=m/x|&lt;b&gt;a&lt;/b&gt; &amp; [x](y) *z* &lt;!channel&gt;>")
    _eq(errs, "fit lines", fit_lines(["aaa", "bbb", "ccc"], 7), "aaa\nbbb")

    # Teams: KB text only in TextRun (never parsed as Markdown), title linked through selectAction
    c = m["card"]
    _eq(errs, "card type", (c["type"], c["version"]), ("AdaptiveCard", "1.4"))
    sec = c["body"][3]["items"]
    head = sec[1]["items"][0]["inlines"][0]
    _eq(errs, "card title raw", (head["type"], head["text"]), ("TextRun", "<b>a</b> & [x](y) *z* <!channel>"))
    _eq(errs, "card link", head["selectAction"]["url"], "https://a.example/ui/?kb=k&concept=m/x")
    _eq(errs, "card no TextBlock", "\"TextBlock\"" in json.encode(c), False)
    _eq(errs, "card atlas action", c["actions"][0]["url"], "https://a.example/ui/")
    many = [{"kb": "k", "id": "m/%d" % n, "title": "t", "status": "", "waiting_on": "", "day": "2026-12-01", "delta": -1} for n in range(45)]
    cm = render(many, "en", "", "2026-12-11")["card"]
    _eq(errs, "card capped", (len(cm["body"][3]["items"]), cm["body"][-1]["inlines"][0]["text"]), (41, "… +5"))
    _eq(errs, "teams url ok", teams_url("https://abc.d1.environment.api.powerplatform.com:443/powerautomate/x?sig=s"), "https://abc.d1.environment.api.powerplatform.com/powerautomate/x?sig=s")
    _eq(errs, "teams url bad", [teams_url(u) for u in ["http://a.environment.api.powerplatform.com/x", "https://evil.example/x.environment.api.powerplatform.com/", "https://a.environment.api.powerplatform.com.evil.example/x", "https://u@a.environment.api.powerplatform.com/x", "https://x.webhook.office.com/a"]], ["", "", "", "", ""])

    # splitting
    big = {"title": "T", "lines": ["x" * 50 for _ in range(10)]}
    parts = chunks(big, 120)
    _eq(errs, "chunks count", len(parts), 5)
    _eq(errs, "chunks keep lines", "\n".join(parts).count("x" * 50), 10)
    _eq(errs, "chunks clip a long line", [cplen(p) <= 100 for p in chunks({"title": "T", "lines": ["y" * 500]}, 100)], [True, True])

    # scheduling
    _eq(errs, "pending new day", pending_channels(["a", "b"], {"day": "2026-12-10", "done": ["a"]}, "2026-12-11"), ["a", "b"])
    _eq(errs, "pending same day", pending_channels(["a", "b"], {"day": "2026-12-11", "done": ["a"]}, "2026-12-11"), ["b"])
    _eq(errs, "due before", due(540, 539), False)
    _eq(errs, "due after", due(540, 600), True)
    _eq(errs, "due always", due(-1, 0), True)

    # secrets: the file format, and never more than the last 4 characters shown
    _eq(errs, "env file", parse_env("# c\nexport A=1\nB = 'two'\nC=\"x=y\"\nbad\n=v\n"), {"A": "1", "B": "two", "C": "x=y"})
    _eq(errs, "mask long", mask("123456789:ABCDEFGHIJKLMNOP"), "…MNOP")
    _eq(errs, "mask short", mask("abc"), "set (3 chars)")
    _eq(errs, "mask empty", mask(""), "")

    # status page values
    cfg = {"channels": ["telegram", "ntfy"], "telegram_chat_id": "-100", "telegram_topic_id": "", "ntfy_topic": "t1",
           "send_at": "09:00", "timezone": "Europe/Rome", "run_on_sync": True, "language": "it", "upcoming_days": 0,
           "exclude_statuses": [], "atlas_url": "https://x", "kbs": ["a", "b"]}
    st = {"day": "2026-12-11", "done": ["telegram"], "result": "1 overdue; sent to telegram", "level": "ok"}
    v = page_fields(cfg, st, {"DEADLINES_TELEGRAM_TOKEN": "…MNOP (file)", "DEADLINES_NTFY_TOKEN": ""})
    _eq(errs, "status dest", v["destinations"], "telegram: chat -100, token …MNOP (file); ntfy: topic t1")
    _eq(errs, "status ok", v["notify_state"], "ok")
    _eq(errs, "status schedule", v["schedule"], "daily after 09:00 Europe/Rome, on each cartographer sync")
    v = page_fields(cfg, st, {})
    _eq(errs, "status missing token", (v["notify_state"], "token MISSING" in v["destinations"]), ("error", True))
    cfg["channels"] = []
    _eq(errs, "status no channel", page_fields(cfg, st, {})["notify_state"], "warn")
    return errs
