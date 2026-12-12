# Secrets (bot tokens, webhook URLs): from the environment first, else from a KEY=VALUE file the user keeps
# at mode 600. The file exists because the plugin also runs from `cartographer sync` (the sync timer, an agent's
# session hook), whose environment is not the one of a service unit. A secret is never printed whole: mask().

SECRETS_FILE = "{home}/.config/kb-deadlines/secrets.env"

def parse_env(raw):
    """KEY=VALUE lines (optional `export `, optional matching quotes, # comments) as a dict."""
    out = {}
    for line in raw.split("\n"):
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        if s.startswith("export "):
            s = s[len("export "):].strip()
        i = s.find("=")
        if i <= 0:
            continue
        k = s[:i].strip()
        v = s[i + 1:].strip()
        if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
            v = v[1:-1]
        out[k] = v
    return out

def _file():
    if not files.glob(SECRETS_FILE):
        return {}
    return parse_env(files.read(SECRETS_FILE))

def lookup(name):
    """(value, source): source is "env", "file" or "" when the secret is not set."""
    v = env.get(name)
    v = v.strip() if v else ""
    if v:
        return v, "env"
    v = _file().get(name, "").strip()
    if v:
        return v, "file"
    return "", ""

def secret(name):
    return lookup(name)[0]

def mask(v):
    """A secret as it may be shown: its last 4 characters only, never more."""
    if not v:
        return ""
    n = len(v)
    if n < 16:
        return "set (%d chars)" % n
    return "…" + v[n - 4:]
