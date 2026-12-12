# When to send: once per local day, after send_at, retrying on the next run only the channels that failed.
# The state is one small JSON file:
# {"day": "YYYY-MM-DD", "done": [channels sent that day], "result": "what the last send did", "level": "ok|warn|error"}.

STATE = "{home}/.local/state/kb-deadlines/state.json"

_EMPTY = {"day": "", "done": [], "result": "", "level": ""}

def read_state():
    if not files.glob(STATE):
        return dict(_EMPTY)
    d = json.decode(files.read(STATE), default = None)
    if type(d) != "dict":
        return dict(_EMPTY)
    done = d.get("done")
    return {
        "day": str(d.get("day", "")),
        "done": done if type(done) == "list" else [],
        "result": str(d.get("result", "")),
        "level": str(d.get("level", "")),
    }

def write_state(day, done, result = "", level = ""):
    files.write(STATE, json.encode({"day": day, "done": sorted(done), "result": result, "level": level}))

def pending_channels(channels, state, today):
    """The channels not yet served today."""
    if state["day"] != today:
        return list(channels)
    return [c for c in channels if c not in state["done"]]

def due(send_at_minutes, now_minutes):
    """True when the daily time has come (send_at -1 means always)."""
    return send_at_minutes < 0 or now_minutes >= send_at_minutes
