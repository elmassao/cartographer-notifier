# Development

## Layout

```
cartographer-plugin.yaml   manifest: client side (scripts), server side (server.star) and atlas side (page), permissions, settings
plugin.star                registrations: commands, the deadlines_list tool, the sync.after handler
lib/collect.star           reads the KBs (concept_list, map by map past 1,000 pages) and selects what is due
lib/dates.star             review_after as Cartographer reads it, days between dates, HH:MM, time zones
lib/render.star            the digest: i18n tables, sections, and the plain/HTML/Markdown/mrkdwn formats
lib/providers.star         one sender per channel, message splitting
lib/schedule.star          the daily state file and when a send is due
lib/secrets.star           secrets from the environment or secrets.env, and their masking
lib/status.star            the status page services/deadlines
lib/selftest.star          offline checks (no KB, no network, no file)
lib/util.star              small helpers
server.star                the read-only tools of the Atlas page (due, status), run by the server; no load()
page/                      the Atlas page: index.html, app.js, style.css (sandboxed, classic scripts)
scheduling/kubernetes/     a CronJob for clusters, when sync is not the driver
docs/                      this documentation
```

Scripts are [Starlark](https://github.com/bazelbuild/starlark/blob/master/spec.md) as Cartographer runs it: no
`while`, no exceptions, no width in `%` formats; `load()` reaches only `lib/`. Capabilities (`kb.call`,
`http.request`, `env.get`, `files.*`) exist only as the manifest grants them; `settings`, `log`, `json`, `time` are
always there. The reference is `docs/plugins.md` in the Cartographer repository.

## Work loop

```sh
cartographer plugin validate .          # every problem, and what the scripts register; run after each edit
cartographer plugin install .           # stores the tree; a changed tree waits for approval
cartographer plugin show deadlines --files
cartographer plugin approve deadlines   # read the preview first
cartographer deadlines selftest         # offline checks
cartographer deadlines check --dry-run  # the real digest, sent nowhere
cartographer deadlines test telegram    # one test message
```

Each code change is a new tree, so it needs a new approval before it runs: the previously approved version keeps
running meanwhile.

`selftest` covers dates, selection, rendering in both languages, escaping for every format (with a hostile title),
splitting, scheduling, secrets parsing and masking, and the status page values. Add a check there with every fix.

## Adding a channel

1. A sender `send_<name>(cfg, msg)` in `lib/providers.star`, returning `""` or an error that never contains a
   secret; pick the message with `_pick(msg, style)` and split it with `chunks`.
2. Add it to `CHANNELS` and `_SEND`; its host to `permissions.net` and its secret variables to `permissions.env`
   in the manifest; its secrets to `_NEEDS` in `lib/status.star`.
3. If it draws a new format, add a style to `lib/render.star` with its own escaping, and a selftest with the hostile
   title.
4. Document it in `docs/configuration.md`.

A new host or variable is a permission change: every user sees it in the update diff and approves it again.

## Adding a language

Add a table to `_T` in `lib/render.star` with the same keys as `en`, add the code to `LANGS`, and a body to `_BODY`
in `lib/status.star`.

## Releasing

1. Bump `version` in the manifest and add a `CHANGELOG.md` entry.
2. `cartographer plugin validate .` and `cartographer deadlines selftest` clean.
3. Commit, tag `vX.Y.Z`, push the tag.
4. Users update with `cartographer plugin update deadlines`, read the diff and approve; servers re-vendor the tree
   (`cartographer plugin vendor <url>@vX.Y.Z --to <plugins_dir>`) and pin the new digest when `server.star` or
   `page/` changed.
