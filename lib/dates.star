# Dates without exceptions: Starlark has no try, so every string is checked before time.* sees it.
# review_after is read as Cartographer reads it (0.30.1): YYYY-MM-DD, or RFC 3339 counted as its UTC day.
# Anything else is not a date.

def _digits(s):
    return len(s) > 0 and s.isdigit()

def _ymd(y, m, d):
    """The YYYY-MM-DD of a real calendar day, or ""."""
    if not (_digits(y) and _digits(m) and _digits(d)) or len(y) != 4 or len(m) != 2 or len(d) != 2:
        return ""
    t = time.time(year = int(y, 10), month = int(m, 10), day = int(d, 10), location = "UTC")
    s = t.format("2006-01-02")
    # time.time normalises (Feb 31 becomes Mar 3): a round trip that changes is not a real day
    return s if s == y + "-" + m + "-" + d else ""

def utc_day(v):
    """The UTC day of a review_after value, or "" when it is not a date."""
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

def days_between(a, b):
    """b minus a in days, for two YYYY-MM-DD."""
    ta = time.time(year = int(a[0:4], 10), month = int(a[5:7], 10), day = int(a[8:10], 10), location = "UTC")
    tb = time.time(year = int(b[0:4], 10), month = int(b[5:7], 10), day = int(b[8:10], 10), location = "UTC")
    return (tb.unix - ta.unix) // 86400

def valid_tz(tz):
    return time.is_valid_timezone(tz)

def local_now(tz):
    return time.now().in_location(tz)

def parse_hhmm(s):
    """Minutes after midnight of HH:MM, or -1."""
    s = s.strip()
    if len(s) != 5 or s[2] != ":" or not _digits(s[0:2]) or not _digits(s[3:5]):
        return -1
    h, m = int(s[0:2], 10), int(s[3:5], 10)
    if h > 23 or m > 59:
        return -1
    return h * 60 + m
