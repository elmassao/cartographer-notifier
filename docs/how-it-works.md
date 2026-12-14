# How it works

## What counts as a deadline

Every page of the configured KBs whose frontmatter has a `review_after`:

- `YYYY-MM-DD`, or an RFC 3339 time counted as its **UTC day**, as Cartographer itself reads it;
- whatever its status, unless the status is in `exclude_statuses`;
- due when that day is **today or past** in `timezone`, plus the next `upcoming_days` days when set.

A page stays in the digest every day until its date moves or its status is excluded: an overdue item is repeated,
on purpose. A value that is not a date is reported on stderr (`check`, `list`), never sent.

Cartographer's own convention puts `review_after` (and `waiting_on`) on open work that waits for something; the plugin
does not require that, so any page can carry a reminder.

## When it runs

```
cartographer sync ──► sync.after ──► is send_at past?  ── no ──► (status page refresh) done
   (sync timer,                         │ yes
    session hook,                       ▼
    by hand)                     already sent today? ── yes ─► done
                                        │ no
                                        ▼
                                read the KBs ─► digest ─► send to each pending channel
                                                              │
                                                state.json ◄──┴──► status page (if status_kb)
```

- The plugin registers a handler of the client event `sync.after`, which Cartographer fires at the end of every
  `cartographer sync`. The **sync timer** (`cartographer service sync-timer install --interval 30m`) runs sync
  periodically on Linux (systemd user timer), macOS (launchd) and Windows (Task Scheduler). A sync started by an
  agent's session hook fires it too.
- The digest leaves **once per local day**, at the first run after `send_at`. A channel that failed is retried on
  the next runs; one that succeeded is not sent twice.
- With nothing due, nothing is sent and the day is marked as done.
- The state is one file, `~/.local/state/kb-deadlines/state.json`:
  `{"day": "2026-12-12", "done": ["telegram"], "result": "...", "level": "ok"}`.
  Delete it to send again today, or run `cartographer deadlines check --force`.
- An event has a **10-second budget** in Cartographer. Reading a KB of a few thousand pages takes well under a
  second, and each channel call has its own 20-second timeout; on very large KBs or slow links, set
  `run_on_sync=false` and run `check` from your own scheduler instead.
- A failure in the handler is a warning on stderr of `cartographer sync` and never changes its exit code. Look at
  `journalctl --user -u cartographer-sync` (Linux) or run `cartographer deadlines check` by hand to see it.

### Other schedulers

`cartographer deadlines check` does exactly what the event does, and prints the digest. Run it from cron, a systemd
timer, launchd or a Kubernetes CronJob ([`scheduling/kubernetes`](../scheduling/kubernetes)) and set
`run_on_sync=false`. With `send_at` empty, every `check` run sends (useful where no state survives, as in a pod).

## Reading the KBs

`concept_list` with `fields: [review_after, waiting_on]` on each KB; Cartographer returns at most 1,000 pages per call,
so a larger KB is read map by map, and a map over 1,000 pages is an error rather than a silent cut. `kb.call` goes to
the server with the client's own token: the plugin sees exactly what the user's client can see, and only the KBs the
client is connected to.

## The digest

```
📅 KB deadlines · Saturday December 12 · team-kb
🔴 2 overdue · 🟠 1 due today

🔴 Overdue
▸ Post-quantum encryption plan            ← linked to the page in the Atlas
    Dec 7 (5 days ago) · ⛔ blocked · 📁 ops
    ⏳ Waiting on: a few days of operation before removing the old identity
...
🗺 Open the Atlas
```

Sections (overdue, due today, coming up) in date order; per page the date and how far it is, the status (translated,
with an icon for `blocked`, `in-progress`, `open`), the map, and what it waits on. With pages from several KBs the KB
name is shown before the map. Each channel gets its own format: see [configuration.md](configuration.md#channels).

## Security model

- **What it may do is fixed at approval.** The manifest lists the hosts (`api.telegram.org`, `ntfy.sh`,
  `discord.com`, `hooks.slack.com`, `api.pushover.net`, `*.environment.api.powerplatform.com`), the environment variables, the files
  (`~/.local/state/kb-deadlines/**` read/write, `~/.config/kb-deadlines/secrets.env` read) and the KB access.
  Cartographer refuses anything else at the call, and a new version runs only after a new approval.
- **KB write** is needed only for the status page. Cartographer's KB permission is read or write as a whole, so
  the limit to `services/deadlines` is the script's own (`lib/status.star`); with `status_kb` empty the plugin never
  writes. If you do not want that grant, fork the plugin, set `kb: read` and drop the status page.
- **Secrets** never reach the output: errors name the channel and the HTTP status or reason; Cartographer reports a
  network failure with the host only, never the URL (which carries the Telegram token); the status page shows the
  last 4 characters at most.
- **KB text is untrusted.** Titles and `waiting_on` are flattened to one line, clipped, and escaped for each format;
  Discord gets `allowed_mentions: []` and no embeds, Slack no link unfurling, Teams gets KB text only as
  plain `TextRun`s of an Adaptive Card. The Teams host is a wildcard because every Power Platform environment has
  its own; the script also checks that the webhook URL is `https://` on that suffix before sending.
- The plugin runs no process: Cartographer's script runtime has no process execution at all.
