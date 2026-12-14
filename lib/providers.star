# One function per channel: send(cfg, msg) -> "" on success, else an error that never contains a secret.
# msg is {"title": str, "lines": [str]} (render.star); a channel splits it into several messages when it
# is longer than the channel accepts, on line boundaries.
load("lib/util.star", "clip", "clip_bytes", "cplen", "form")
load("lib/secrets.star", "secret")
load("lib/render.star", "text_card")

CHANNELS = ["telegram", "ntfy", "discord", "slack", "pushover", "teams"]

def _field(r, k):
    if type(r) == "dict":
        return r.get(k)
    return getattr(r, k, None)

def _request(method, url, headers, body):
    r = http.request(method, url, headers = headers, body = body, timeout = 20)
    return _field(r, "status") or 0, _field(r, "body") or ""

def _detail(body):
    """A short, safe reason from an error answer (its JSON description or the first 200 characters)."""
    d = json.decode(body, default = None) if body.startswith("{") else None
    if type(d) == "dict":
        for k in ["description", "message", "error", "errors"]:
            if d.get(k):
                return clip(str(d[k]), 200)
    return clip(" ".join(body.split()), 200)

def _pick(msg, style):
    """(msg in style, True) when the digest has that style, else (plain msg, False): a test message."""
    s = msg.get("styles", {}).get(style)
    if s:
        return s, True
    return {"title": msg["title"], "lines": msg["lines"]}, False

def _headline(msg):
    return msg.get("headline") or msg["title"]

def fit_lines(lines, limit):
    """Whole lines while they fit in limit code points (a line is never cut, so no markup is broken)."""
    out = ""
    for line in lines:
        nxt = (out + "\n" + line) if out else line
        if cplen(nxt) > limit:
            break
        out = nxt
    return out

def chunks(msg, limit):
    """The text of msg in pieces of at most `limit` code points, cut between lines."""
    out = []
    cur = msg["title"]
    for line in msg["lines"]:
        line = clip(line, limit - 1)
        if cplen(cur) + 1 + cplen(line) > limit:
            out.append(cur)
            cur = line
        else:
            cur = cur + "\n" + line
    out.append(cur)
    return out

def _secret(name):
    return secret(name)

# ---- Telegram: Bot API sendMessage, HTML (KB text escaped by render.star), 4096 characters per message.

def send_telegram(cfg, msg):
    token = _secret("DEADLINES_TELEGRAM_TOKEN")
    if not token:
        return "DEADLINES_TELEGRAM_TOKEN is not set (environment or ~/.config/kb-deadlines/secrets.env)"
    if "/" in token or " " in token or ":" not in token:
        return "DEADLINES_TELEGRAM_TOKEN does not look like a bot token (<id>:<secret>)"
    chat = cfg["telegram_chat_id"]
    if not chat:
        return "setting telegram_chat_id is empty"
    m, html = _pick(msg, "html")
    for part in chunks(m, 4000):
        payload = {"chat_id": chat, "text": part, "disable_web_page_preview": True}
        if html:
            payload["parse_mode"] = "HTML"
        if cfg["telegram_topic_id"]:
            if not cfg["telegram_topic_id"].isdigit():
                return "setting telegram_topic_id is not a number"
            payload["message_thread_id"] = int(cfg["telegram_topic_id"], 10)
        st, body = _request("POST", "https://api.telegram.org/bot" + token + "/sendMessage",
                            {"Content-Type": "application/json"}, json.encode(payload))
        if st != 200:
            return "HTTP %d: %s" % (st, _detail(body))
    return ""

# ---- ntfy.sh: JSON publish (UTF-8 safe), message cut at 4096 bytes, optional access token.

def _topic_ok(t):
    if not t or len(t) > 64:
        return False
    for c in t.elems():
        if not (c.isalnum() or c in "-_"):
            return False
    return True

def send_ntfy(cfg, msg):
    topic = cfg["ntfy_topic"]
    if not _topic_ok(topic):
        return "setting ntfy_topic must be 1-64 letters, digits, - or _"
    headers = {"Content-Type": "application/json"}
    token = _secret("DEADLINES_NTFY_TOKEN")
    if token:
        headers["Authorization"] = "Bearer " + token
    payload = {"topic": topic, "title": clip(_headline(msg), 200), "message": clip_bytes("\n".join(msg["lines"]).strip(), 4000), "tags": ["date"]}
    if cfg["atlas_url"].startswith("https://"):
        payload["click"] = cfg["atlas_url"]
    st, body = _request("POST", "https://ntfy.sh/", headers, json.encode(payload))
    if st != 200:
        return "HTTP %d: %s" % (st, _detail(body))
    return ""

# ---- Discord: incoming webhook, 2000 characters, mentions and embeds off.

def send_discord(cfg, msg):
    url = _secret("DEADLINES_DISCORD_WEBHOOK")
    if not url:
        return "DEADLINES_DISCORD_WEBHOOK is not set (environment or ~/.config/kb-deadlines/secrets.env)"
    if not url.startswith("https://discord.com/api/webhooks/"):
        return "DEADLINES_DISCORD_WEBHOOK must start with https://discord.com/api/webhooks/"
    m, _ = _pick(msg, "md")
    for part in chunks(m, 1900):
        payload = {"content": part, "allowed_mentions": {"parse": []}, "flags": 4}
        st, body = _request("POST", url, {"Content-Type": "application/json"}, json.encode(payload))
        if st not in [200, 204]:
            return "HTTP %d: %s" % (st, _detail(body))
    return ""

# ---- Slack: incoming webhook, text with &, < and > escaped (so no <!channel> or link markup gets through).

def _slack_escape(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")

def send_slack(cfg, msg):
    url = _secret("DEADLINES_SLACK_WEBHOOK")
    if not url:
        return "DEADLINES_SLACK_WEBHOOK is not set (environment or ~/.config/kb-deadlines/secrets.env)"
    if not url.startswith("https://hooks.slack.com/"):
        return "DEADLINES_SLACK_WEBHOOK must start with https://hooks.slack.com/"
    m, styled = _pick(msg, "slack")
    for part in chunks(m, 3500):
        payload = {"text": part if styled else _slack_escape(part), "unfurl_links": False, "unfurl_media": False}
        st, body = _request("POST", url, {"Content-Type": "application/json"}, json.encode(payload))
        if st != 200:
            return "HTTP %d: %s" % (st, clip(" ".join(body.split()), 200))
    return ""

# ---- Pushover: one message of at most 1024 characters, the rest summarised.

def send_pushover(cfg, msg):
    token = _secret("DEADLINES_PUSHOVER_TOKEN")
    user = _secret("DEADLINES_PUSHOVER_USER")
    if not token or not user:
        return "DEADLINES_PUSHOVER_TOKEN and DEADLINES_PUSHOVER_USER must both be set"
    m, html = _pick(msg, "html")
    text = fit_lines(m["lines"], 1024) or clip("\n".join(m["lines"]), 1024)
    pairs = [("token", token), ("user", user), ("title", clip(_headline(msg), 250)), ("message", text)]
    if html:
        pairs.append(("html", "1"))
    if cfg["atlas_url"].startswith("https://"):
        pairs.append(("url", cfg["atlas_url"]))
    st, body = _request("POST", "https://api.pushover.net/1/messages.json",
                        {"Content-Type": "application/x-www-form-urlencoded"}, form(pairs))
    if st != 200:
        return "HTTP %d: %s" % (st, _detail(body))
    return ""

# ---- Microsoft Teams: a Workflows webhook ("Send webhook alerts to a channel"), the digest as an Adaptive Card.
# Connector-based incoming webhooks (outlook.office.com / *.webhook.office.com) were retired by Microsoft in 2026;
# Workflows URLs live under *.environment.api.powerplatform.com and carry their own signature (sig=...).

TEAMS_HOST_SUFFIX = ".environment.api.powerplatform.com"

def teams_url(url):
    """The webhook URL without the explicit :443, or "" when it is not a Workflows URL."""
    if not url.startswith("https://"):
        return ""
    rest = url[len("https://"):]
    slash = rest.find("/")
    if slash <= 0:
        return ""
    host = rest[:slash]
    if host.endswith(":443"):
        host = host[:-4]
    if not host.endswith(TEAMS_HOST_SUFFIX) or ":" in host or "@" in host:
        return ""
    return "https://" + host + rest[slash:]

def send_teams(cfg, msg):
    raw = _secret("DEADLINES_TEAMS_WEBHOOK")
    if not raw:
        return "DEADLINES_TEAMS_WEBHOOK is not set (environment or ~/.config/kb-deadlines/secrets.env)"
    url = teams_url(raw)
    if not url:
        return "DEADLINES_TEAMS_WEBHOOK must be a Teams Workflows URL (https://...environment.api.powerplatform.com/...)"
    content = msg.get("card") or text_card(msg["title"], msg["lines"])
    payload = {"type": "message", "attachments": [{"contentType": "application/vnd.microsoft.card.adaptive", "contentUrl": None, "content": content}]}
    st, body = _request("POST", url, {"Content-Type": "application/json"}, json.encode(payload))
    if st not in [200, 202]:
        return "HTTP %d: %s" % (st, _detail(body))
    return ""

_SEND = {
    "telegram": send_telegram,
    "ntfy": send_ntfy,
    "discord": send_discord,
    "slack": send_slack,
    "pushover": send_pushover,
    "teams": send_teams,
}

def send(channel, cfg, msg):
    return _SEND[channel](cfg, msg)
