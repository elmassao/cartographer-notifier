# The Atlas page

Since Cartographer 0.33 the plugin has **its own page** in the Atlas, in the rail group "Extensions": the deadlines of
the KB you have open and, below them, the notification settings and the last send. It replaces the "Deadlines" table
view of 0.3 and earlier.

| Part | What it does |
|---|---|
| `page/` (`index.html`, `app.js`, `style.css`) | The page. The Atlas frames it **sandboxed**: an opaque origin, no network, no storage, no cookie, no access to the Atlas or its token. |
| `server.star` | Two read-only tools the page calls, run by the server on the KB the page has open: `due` (the pages with a `review_after`, nearest first) and `status` (the status page `services/deadlines`). |

The page never makes a request itself: it hands each call to the Atlas over a `MessagePort`, and the Atlas sends it
as the signed-in user, authorized and audited like an MCP call. Only tools registered `atlas=True` and
`writes=False` can be called; the page cannot write anything. KB text reaches the page's DOM only as plain text.

What the page shows:

- the counts (overdue, due today, coming up) and one table per kind: due date and how far it is, title and page ID,
  what it waits on, status, map;
- a window to pick (today and overdue, or the next 7, 14, 30 or 90 days) and "hide done" (`done`, `archived`,
  `superseded`); "today" is the browser's time zone;
- how many pages are due later, and the `review_after` values that are not dates;
- **Notifications**: the status page of the KB, if the plugin keeps it there (setting `status_kb`): state, last send
  day, result, destinations with secrets masked, KBs scanned, schedule, options.

It follows the Atlas theme (light or dark) and the browser language (English or Italian).

## Server setup

The page and its tools are loaded by the **server** (Meridian), from a store of vendored plugin trees. On the
server machine:

```sh
cartographer plugin vendor https://github.com/elmassao/cartographer-notifier.git@v0.4.0 \
  --to /srv/cartographer/plugins
```

It prints `server.star` in full and the digest to pin. Then, in the server config:

```yaml
plugins_dir: /srv/cartographer/plugins   # absolute
plugins:
  deadlines:
    digest: <64 hex printed by plugin vendor>
    kbs: [team-kb, personal-kb]          # the KBs the page and its tools are served on
    atlas_page: true                     # serve page/ in the Atlas (code that runs in the browser, sandboxed)
```

Restart the server. The pin is the server's only consent: it loads exactly that tree, and a changed tree needs a
new `vendor`, a new digest and a restart. Without `atlas_page: true` the tools are served but the page is not.

### Behind a reverse proxy

The page's files are served below `/ui/plugin-pages/` and its calls go to `/api/ui/v1/plugins/deadlines/call`, so a
proxy that already forwards `/ui/` and `/api/ui/` needs nothing more (the `/api/v1/` location the 0.3 view needed
can go). The call checks that the browser's `Origin` matches the `Host` the server sees: keep the original host
(`proxy_set_header Host $host;` in nginx), or every call fails.

## The status page

The plugin keeps the page `services/deadlines`, a `type: Service` concept, in the KB named by the setting
`status_kb`. The plugin page shows it under **Notifications** when that KB is open; it is also an ordinary page
(search for "Deadlines notifications").

```yaml
type: Service
title: Deadlines notifications
kind: notifications
notify_state: ok                 # ok | info | warn | error
last_check: 2026-12-12           # the day of the last send
last_result: 2 overdue, 1 due today, 0 upcoming; sent to telegram
destinations: "telegram: chat -1001234567890, topic 42, token …MNOP (file)"
kbs: team-kb, personal-kb
schedule: daily after 09:00 Europe/Rome, on each cartographer sync
options: language en, upcoming 0 days, exclude none, Atlas links on
```

- A secret shows only its **last 4 characters** and where it was found (`env` or `file`); a short one only its
  length; a missing one `MISSING`, which turns the state to `error`.
- The page is rewritten **only when a value changes**: in practice once a day, after the send. A sync every few
  minutes does not fill the KB's history.
- Do not edit it by hand: the next run overwrites it. Settings are changed with `cartographer plugin config`.

### Creating it the first time

A KB's write gate refuses a page that nothing links to, and the plugin cannot guess where a link to it belongs in
your KB. So the first `cartographer deadlines status --publish` fails with an `orphan` finding until some page links
`[[services/deadlines]]`. Create the page once together with that link, in one `concept_batch`: for example ask your
agent

> Create `services/deadlines` (`type: Service`, title "Deadlines notifications") in `<kb>` together with a link to it
> from `<an existing page of yours>`, in one concept_batch.

then run `cartographer deadlines status --publish`. From then on the plugin only updates the page.

## Without the page

The client side works without any of this: no server change is needed to receive the digest. The Atlas's
Settings → Client tab also lists the plugin's settings (not the secrets) for each connected client.
