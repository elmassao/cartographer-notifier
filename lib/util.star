# Small helpers without I/O, except kb_call, the plugin's only kb.call.

def text(v):
    """A frontmatter value as a string ("" when absent)."""
    if v == None:
        return ""
    if type(v) == "string":
        return v
    if type(v) == "list":
        return ", ".join([text(x) for x in v])
    return str(v)

def csv(s):
    """A comma separated setting as a list of trimmed, non-empty, de-duplicated items."""
    out = []
    for p in text(s).split(","):
        p = p.strip()
        if p and p not in out:
            out.append(p)
    return out

def _sync_only(x):
    # With a pending push the server appends {"last_error": "", "sync_state": "pending"} after the result.
    return type(x) == "dict" and "sync_state" in x and len([k for k in x if k not in ["sync_state", "last_error"]]) == 0

def norm_response(r):
    """The kb.call answer without the replication status element the server may append."""
    if type(r) != "list":
        return r
    for x in r:
        if not _sync_only(x):
            return x
    return r

def kb_call(tool, args):
    return norm_response(kb.call(tool, args))

def clip(s, n):
    """At most n characters (code points), with an ellipsis when cut."""
    cps = list(s.codepoints())
    if len(cps) <= n:
        return s
    return "".join(cps[:n - 1]) + "…"

def one_line(s):
    """KB text is untrusted data: one line, no control characters."""
    out = []
    for c in text(s).codepoints():
        out.append(" " if (c < " " or c == "\x7f") else c)
    return " ".join("".join(out).split())

def cplen(s):
    """Length in code points (len() counts bytes)."""
    return len(list(s.codepoints()))

_HEX = "0123456789ABCDEF"
_UNRESERVED = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~"

def pct(s, safe = ""):
    """Percent-encodes the UTF-8 bytes of s, leaving unreserved characters and those in `safe`."""
    out = []
    for b in s.elem_ords():
        c = chr(b)
        if b < 128 and (c in _UNRESERVED or c in safe):
            out.append(c)
        else:
            out.append("%" + _HEX[b // 16] + _HEX[b % 16])
    return "".join(out)

def form(pairs):
    """application/x-www-form-urlencoded body of a list of (key, value)."""
    return "&".join([pct(k) + "=" + pct(v) for k, v in pairs])

def clip_bytes(s, n):
    """At most n UTF-8 bytes, cut on a code point, with an ellipsis when cut."""
    if len(s) <= n:
        return s
    out = ""
    for c in s.codepoints():
        if len(out) + len(c) > n - 3:
            break
        out += c
    return out + "…"
