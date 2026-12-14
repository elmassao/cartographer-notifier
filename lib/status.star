# The status page: a Service concept the plugin keeps in one KB (setting status_kb) so that the configuration
# and the last run can be read in the Atlas like any page. Every value is a flat string; a secret
# appears only masked (its last 4 characters). The page is rewritten only when a value changed, so a sync every
# few minutes does not make a commit every few minutes.
load("lib/util.star", "kb_call")
load("lib/secrets.star", "lookup", "mask")

PAGE = "services/deadlines"
KEYS = ["notify_state", "last_check", "last_result", "destinations", "kbs", "schedule", "options"]

_BODY = {
    "en": "# Deadlines notifications\n\nWritten by the Cartographer `deadlines` plugin after each run: do not edit it by hand, the next run overwrites it.\nChange the settings with `cartographer plugin config deadlines <key>=<value>` on the machine that runs it; secrets stay in the environment or in `~/.config/kb-deadlines/secrets.env` and appear here only as their last 4 characters.\n",
    "it": "# Deadlines notifications\n\nScritta dal plugin `deadlines` di Cartographer dopo ogni esecuzione: non modificarla a mano, l'esecuzione successiva la sovrascrive.\nLe impostazioni si cambiano con `cartographer plugin config deadlines <chiave>=<valore>` sulla macchina che lo esegue; i segreti restano nell'ambiente o in `~/.config/kb-deadlines/secrets.env` e qui compaiono solo con gli ultimi 4 caratteri.\n",
}

_NEEDS = {
    "telegram": ["DEADLINES_TELEGRAM_TOKEN"],
    "ntfy": ["DEADLINES_NTFY_TOKEN"],
    "discord": ["DEADLINES_DISCORD_WEBHOOK"],
    "slack": ["DEADLINES_SLACK_WEBHOOK"],
    "pushover": ["DEADLINES_PUSHOVER_TOKEN", "DEADLINES_PUSHOVER_USER"],
    "teams": ["DEADLINES_TEAMS_WEBHOOK"],
}

def secrets_info(channels):
    """name -> "…abcd (env)", "…abcd (file)" or "" for the secrets the configured channels use."""
    out = {}
    for ch in channels:
        for name in _NEEDS.get(ch, []):
            v, src = lookup(name)
            out[name] = ("%s (%s)" % (mask(v), src)) if v else ""
    return out

def _s(info, name, label, optional = False):
    v = info.get(name, "")
    if v:
        return "%s %s" % (label, v)
    return "" if optional else "%s MISSING" % label

def _dest(ch, cfg, info):
    parts = []
    if ch == "telegram":
        parts.append("chat " + (cfg["telegram_chat_id"] or "MISSING"))
        if cfg["telegram_topic_id"]:
            parts.append("topic " + cfg["telegram_topic_id"])
        parts.append(_s(info, "DEADLINES_TELEGRAM_TOKEN", "token"))
    elif ch == "ntfy":
        parts.append("topic " + (cfg["ntfy_topic"] or "MISSING"))
        parts.append(_s(info, "DEADLINES_NTFY_TOKEN", "token", optional = True))
    elif ch == "discord":
        parts.append(_s(info, "DEADLINES_DISCORD_WEBHOOK", "webhook"))
    elif ch == "slack":
        parts.append(_s(info, "DEADLINES_SLACK_WEBHOOK", "webhook"))
    elif ch == "pushover":
        parts.append(_s(info, "DEADLINES_PUSHOVER_TOKEN", "token"))
        parts.append(_s(info, "DEADLINES_PUSHOVER_USER", "user"))
    elif ch == "teams":
        parts.append(_s(info, "DEADLINES_TEAMS_WEBHOOK", "webhook"))
    return ch + ": " + ", ".join([p for p in parts if p])

def page_fields(cfg, state, info):
    """The page's values (pure: no I/O), one string per key of KEYS."""
    channels = cfg["channels"]
    if not channels:
        level, result = "warn", "no channel configured: nothing is sent"
    elif not state["day"]:
        level, result = "info", "never sent yet"
    else:
        level, result = state["level"] or "info", state["result"] or "-"
    if channels and "MISSING" in " ".join([_dest(c, cfg, info) for c in channels]):
        level = "error"
    if cfg["send_at"]:
        sched = "daily after %s %s" % (cfg["send_at"], cfg["timezone"])
    else:
        sched = "on every run (send_at empty)"
    sched += ", on each cartographer sync" if cfg["run_on_sync"] else ", run by an external scheduler"
    opts = [
        "language " + cfg["language"],
        "upcoming %d days" % cfg["upcoming_days"],
        "exclude " + (", ".join(cfg["exclude_statuses"]) or "none"),
        "Atlas links " + ("on" if cfg["atlas_url"] else "off"),
    ]
    return {
        "notify_state": level,
        "last_check": state["day"],
        "last_result": result,
        "destinations": "; ".join([_dest(c, cfg, info) for c in channels]) or "none",
        "kbs": ", ".join(cfg["kbs"]),
        "schedule": sched,
        "options": ", ".join(opts),
    }

def _current(kb_name):
    r = kb_call("concept_list", {"kb": kb_name, "scope": PAGE, "fields": KEYS + ["content_hash"], "limit": 10})
    for row in (r.get("results") or []) if type(r) == "dict" else []:
        if row.get("id") == PAGE:
            return row
    return None

def publish(kb_name, cfg, state):
    """Writes the page when a value changed. Returns "created", "updated" or "unchanged"."""
    vals = page_fields(cfg, state, secrets_info(cfg["channels"]))
    row = _current(kb_name)
    fields = (row.get("fields") or {}) if row else {}
    if row and len([k for k in KEYS if str(fields.get(k, "")) != vals[k]]) == 0:
        return "unchanged"
    fm = {"type": "Service", "title": "Deadlines notifications", "kind": "notifications"}
    for k in KEYS:
        fm[k] = vals[k]
    args = {
        "kb": kb_name,
        "id": PAGE,
        "frontmatter": fm,
        "body": _BODY.get(cfg["language"], _BODY["en"]),
        "reason": "deadlines plugin: settings or last run changed",
    }
    h = (row.get("content_hash") or fields.get("content_hash")) if row else None
    if h:
        args["if_match"] = h
    # A first write is refused as an orphan unless a page already links services/deadlines: the README shows how
    # to create it once together with that link; from then on the plugin only updates it.
    kb_call("concept_write", args)
    return "updated" if row else "created"
