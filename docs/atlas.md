# Atlas views

The plugin adds two pages to the Atlas, in the rail group "Extensions". They are **data only**: the Atlas draws them
with its own renderers from the server's public read API, and no plugin code runs in the browser or on the server.

| View | What it shows | Reads |
|---|---|---|
| **Deadlines** | The open work of the picked KB ordered by `review_after`, overdue first: due date, how far it is, title, page, status, what it waits on, map. Pages without a date come last. | `GET /api/v1/kbs/{kb}/work` |
| **Deadlines settings** | The plugin's configuration and last run: state, last send day, last result, destinations (secrets masked), KBs scanned, schedule, options. | `GET /api/v1/kbs/{kb}/concept?id=services/deadlines` |

"Deadlines" lists **open work** (what `work_list` returns), so it can differ from the digest, which counts every page
with a `review_after` whatever its status.

## Server setup

Views are loaded by the **server** (Meridian), not by the client, from a store of vendored plugin trees. On the
server machine:

```sh
cartographer plugin vendor https://github.com/elmassao/cartographer-notifier.git@v0.2.0 \
  --to /srv/cartographer/plugins --side atlas
```

It prints the digest to pin. Then, in the server config:

```yaml
api:
  enabled: true                       # the views read the public read API
plugins_dir: /srv/cartographer/plugins   # absolute
plugins:
  deadlines:
    digest: <64 hex printed by plugin vendor>
```

Restart the server. The pin is the only consent the server asks: it loads exactly that tree, and a changed tree
needs a new `vendor`, a new digest and a restart.

### Behind a reverse proxy

The Atlas fetches the views' data from `/api/v1/...` on its own origin. If a proxy publishes the Atlas, it must
forward `/api/v1/` to the server just like `/ui/` and `/api/ui/`; otherwise the views stay empty (the proxy answers
404). For nginx:

```nginx
location /api/v1/ {
    proxy_pass http://127.0.0.1:39273;
    proxy_http_version 1.1;
    proxy_set_header Connection "";
    proxy_buffering off;          # /api/v1/kbs/{kb}/events is a stream
    proxy_read_timeout 300s;
}
```

## The status page

"Deadlines settings" reads the page `services/deadlines`, a `type: Service` concept the plugin keeps in the KB named
by the setting `status_kb`. Pick that KB in the Atlas to see it; in another KB the view reports the page as not
found.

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

## Without the views

The client side works without any of this: no server change is needed to receive the digest. The Atlas's
Settings → Client tab also lists the plugin's settings (not the secrets) for each connected client.
