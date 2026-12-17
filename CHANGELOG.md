# Changelog

## 0.4.0

- Needs Cartographer 0.33 or later.
- The plugin's own Atlas page replaces the "Deadlines" table view: the deadlines of the open KB (overdue, today,
  coming up, with a window of 0 to 90 days and "hide done") and the notification settings and last send from the
  status page. It runs sandboxed and reads through two read-only server tools, `due` and `status`
  (`server.star`, `atlas=True`).
- Permission change: a server side (`kb: read`) and an Atlas page; the pin needs `kbs` and `atlas_page: true`.

## 0.3.0

- New channel `teams`: Microsoft Teams through a Workflows webhook (`DEADLINES_TEAMS_WEBHOOK`), the digest drawn as an
  Adaptive Card with clickable titles and an "Open the Atlas" button.
- Permission change: host `*.environment.api.powerplatform.com` and variable `DEADLINES_TEAMS_WEBHOOK`.

## 0.2.1

- Removed the Atlas view "Deadlines settings": the status page `services/deadlines` is still written and is read
  in the Atlas like any other page.

## 0.2.0

- Runs from the `sync.after` event: Cartographer's sync timer (`cartographer service sync-timer install`) drives the
  daily digest; new setting `run_on_sync` (default `true`). The systemd, launchd and Task Scheduler templates are
  gone; the Kubernetes CronJob stays for `run_on_sync=false`.
- Secrets can also live in `~/.config/kb-deadlines/secrets.env` (environment first).
- Status page `services/deadlines` in the KB named by the new setting `status_kb`, rewritten only when a value
  changes, and the Atlas view "Deadlines settings" that shows it, secrets masked to their last 4 characters.
- New command `status [--publish]`.
- Clearer digest: sections (overdue, due today, coming up), readable dates ("Dec 7 (5 days ago)"), translated
  statuses with an icon, the map of each page, and per channel the format it draws: HTML on Telegram and
  Pushover, Markdown on Discord, mrkdwn on Slack, with the page title as the link instead of a raw URL.
- Permission change: `kb: write` (for the status page only) and read of the secrets file.

## 0.1.0

- First release: `check`, `list`, `test`, `selftest` commands and the `deadlines_list` MCP tool.
- Channels: Telegram, ntfy.sh, Discord, Slack, Pushover.
- Daily digest after `send_at` in `timezone`, retrying only failed channels; messages in English or Italian.
- Atlas view "Deadlines": the open work of a KB ordered by `review_after` (server side, data only).
- Scheduling templates for systemd, launchd, Windows Task Scheduler and Kubernetes.
