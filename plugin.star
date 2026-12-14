# Plugin deadlines: a daily digest of the KB pages whose review_after is today or past, sent to the
# configured channels. It reads the KBs (concept_list); the only page it writes is its own status page
# (services/deadlines in the KB named by status_kb, when set). It runs from the sync.after event, so the
# Cartographer sync timer drives it; `cartographer deadlines check` serves any other scheduler.
load("lib/util.star", "clip", "csv")
load("lib/dates.star", "valid_tz", "local_now", "parse_hhmm")
load("lib/collect.star", "collect")
load("lib/render.star", "LANGS", "counts", "render", "render_invalid", "as_text", "tr")
load("lib/providers.star", "CHANNELS", "send")
load("lib/schedule.star", "read_state", "write_state", "pending_channels", "due")
load("lib/status.star", "KEYS", "PAGE", "page_fields", "publish", "secrets_info")
load("lib/selftest.star", selftest_run = "run")

def _cfg():
    """The settings, checked; a wrong one fails with the key to fix."""
    c = {
        "kbs": csv(settings.kbs),
        "channels": csv(settings.channels),
        "telegram_chat_id": settings.telegram_chat_id.strip(),
        "telegram_topic_id": settings.telegram_topic_id.strip(),
        "ntfy_topic": settings.ntfy_topic.strip(),
        "send_at": settings.send_at.strip(),
        "timezone": settings.timezone.strip() or "UTC",
        "language": settings.language.strip() or "en",
        "atlas_url": settings.atlas_url.strip(),
        "upcoming_days": settings.upcoming_days,
        "exclude_statuses": csv(settings.exclude_statuses),
        "status_kb": settings.status_kb.strip(),
        "run_on_sync": settings.run_on_sync,
    }
    if not c["kbs"]:
        fail("setting kbs is empty: cartographer plugin config deadlines kbs=<kb>[,<kb>...]")
    for ch in c["channels"]:
        if ch not in CHANNELS:
            fail("setting channels: unknown channel %r (known: %s)" % (ch, ", ".join(CHANNELS)))
    if not valid_tz(c["timezone"]):
        fail("setting timezone: %r is not an IANA time zone (for example Europe/Rome)" % c["timezone"])
    c["send_at_min"] = -1
    if c["send_at"]:
        c["send_at_min"] = parse_hhmm(c["send_at"])
        if c["send_at_min"] < 0:
            fail("setting send_at: %r is not HH:MM (empty sends on every run)" % c["send_at"])
    if c["language"] not in LANGS:
        fail("setting language: %r is not one of %s" % (c["language"], ", ".join(LANGS)))
    if c["upcoming_days"] < 0 or c["upcoming_days"] > 365:
        fail("setting upcoming_days must be between 0 and 365")
    if c["atlas_url"] and not (c["atlas_url"].startswith("https://") or c["atlas_url"].startswith("http://")):
        fail("setting atlas_url must start with https:// or http://")
    return c

def _now(cfg):
    n = local_now(cfg["timezone"])
    return n.format("2006-01-02"), n.hour * 60 + n.minute

def _digest(cfg, today):
    r = collect(cfg["kbs"], today, cfg["upcoming_days"], cfg["exclude_statuses"])
    return r, render(r["items"], cfg["language"], cfg["atlas_url"], today)

def _say(quiet, s):
    if not quiet:
        print(s)

def _publish(cfg, state):
    """Refreshes the status page when status_kb is set; returns what happened, for the caller to report."""
    if not cfg["status_kb"]:
        return ""
    return publish(cfg["status_kb"], cfg, state)

def run_check(cfg, dry, force, quiet):
    """One check: sends today's digest when it is due. quiet (the sync event) prints only what was sent."""
    today, minutes = _now(cfg)
    daily = cfg["send_at_min"] >= 0 and not force
    state = read_state()
    if not daily:
        state = {"day": "", "done": [], "result": state["result"], "level": state["level"]}
    targets = pending_channels(cfg["channels"], state, today)
    if not cfg["channels"]:
        dry = True
    if daily and not dry:
        if not due(cfg["send_at_min"], minutes):
            _say(quiet, "not yet: the digest goes out after %s %s" % (cfg["send_at"], cfg["timezone"]))
            _publish(cfg, read_state())
            return 0
        if not targets:
            _say(quiet, "already sent today (%s)" % today)
            _publish(cfg, read_state())
            return 0
    if quiet and dry:
        _publish(cfg, read_state())
        return 0
    r, msg = _digest(cfg, today)
    _say(quiet, as_text(msg))
    inv = render_invalid(r["invalid"], cfg["language"])
    if inv:
        log.warn(inv)
    if dry:
        if cfg["channels"]:
            print("(dry run: nothing sent; would send to: %s)" % (", ".join(targets) or "none, already sent today"))
        else:
            print("(nothing sent: setting channels is empty)")
        return 0
    if not r["items"]:
        write_state(today, cfg["channels"], "nothing due on %s" % today, "ok")
        _publish(cfg, read_state())
        return 0
    done = list(state["done"]) if state["day"] == today else []
    sent = []
    errors = []
    for ch in targets:
        err = send(ch, cfg, msg)
        if err:
            errors.append("%s: %s" % (ch, err))
            log.error("deadlines %s: %s" % (ch, err))
        else:
            done.append(ch)
            sent.append(ch)
            print("deadlines: sent to %s" % ch)
    o, d, u = counts(r["items"])
    result = "%d overdue, %d due today, %d upcoming" % (o, d, u)
    if sent:
        result += "; sent to " + ", ".join(sent)
    if errors:
        result += "; failed: " + "; ".join(errors)
    write_state(today, done, clip(result, 280), "error" if errors else "ok")
    _publish(cfg, read_state())
    return 1 if errors else 0

def cmd_check(args):
    dry = "--dry-run" in args
    force = "--force" in args
    for a in args:
        if a not in ["--dry-run", "--force"]:
            fail("unknown argument %r (usage: check [--dry-run] [--force])" % a)
    return run_check(_cfg(), dry, force, False)

def on_sync(ctx):
    """sync.after: the sync timer (or an agent's session hook) drives the daily digest."""
    if not settings.run_on_sync:
        return
    cfg = _cfg()
    if cfg["send_at_min"] < 0 and cfg["channels"]:
        log.warn("deadlines: send_at is empty, so nothing is sent from sync (it would send on every sync); set send_at=HH:MM")
        _publish(cfg, read_state())
        return
    run_check(cfg, False, False, True)

def cmd_status(args):
    for a in args:
        if a != "--publish":
            fail("unknown argument %r (usage: status [--publish])" % a)
    cfg = _cfg()
    vals = page_fields(cfg, read_state(), secrets_info(cfg["channels"]))
    for k in KEYS:
        print(k + ": " + vals[k])
    if "--publish" in args:
        if not cfg["status_kb"]:
            fail("setting status_kb is empty: cartographer plugin config deadlines status_kb=<kb>")
        print("status page %s/%s: %s" % (cfg["status_kb"], PAGE, publish(cfg["status_kb"], cfg, read_state())))

def cmd_list(args):
    cfg = _cfg()
    today, _ = _now(cfg)
    r, msg = _digest(cfg, today)
    if "--json" in args:
        print(json.encode({"today": today, "items": r["items"], "invalid": r["invalid"]}))
    else:
        print(as_text(msg))
        inv = render_invalid(r["invalid"], cfg["language"])
        if inv:
            print(inv)

def cmd_test(args):
    cfg = _cfg()
    targets = args if args else cfg["channels"]
    if not targets:
        fail("no channel: set channels or name one (test telegram)")
    t = tr(cfg["language"])
    msg = {"title": t["title"], "lines": [t["test"]]}
    failed = 0
    for ch in targets:
        if ch not in CHANNELS:
            fail("unknown channel %r (known: %s)" % (ch, ", ".join(CHANNELS)))
        err = send(ch, cfg, msg)
        if err:
            failed += 1
            log.error("%s: %s" % (ch, err))
        else:
            print("%s: ok" % ch)
    return 1 if failed else 0

def cmd_selftest(args):
    errs = selftest_run()
    for e in errs:
        print("FAILED: " + e)
    print("selftest: %s" % ("%d checks failed" % len(errs) if errs else "ok"))
    return 1 if errs else 0

def tool_list(p):
    cfg = _cfg()
    today, _ = _now(cfg)
    r, _ = _digest(cfg, today)
    return {"today": today, "timezone": cfg["timezone"], "items": r["items"], "invalid": r["invalid"]}

command("check", cmd_check, "Sends the daily digest of pages whose review_after is today or past to the configured channels, once a day after send_at (sync runs it for you). --dry-run prints it without sending; --force ignores send_at and the daily state", usage = "[--dry-run] [--force]")
command("status", cmd_status, "Prints the configuration and the last run as the status page shows them (secrets masked); --publish writes the page to status_kb now", usage = "[--publish]")
command("list", cmd_list, "Prints the pages that are due (today, past, and the next upcoming_days), without sending", usage = "[--json]")
command("test", cmd_test, "Sends a test message to the named channels, or to every configured one", usage = "[telegram|ntfy|discord|slack|pushover|teams ...]")
command("selftest", cmd_selftest, "Runs the plugin's own checks (dates, rendering, scheduling), offline")
tool("list", tool_list, "Pages of the configured KBs whose review_after is today or past (and within upcoming_days): kb, id, title, status, waiting_on, day, delta in days (negative = overdue). Read-only; sends nothing.",
     params = {"type": "object", "properties": {}}, writes = False)
on("sync.after", on_sync)
