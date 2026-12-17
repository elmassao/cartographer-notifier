# cartographer-notifier

A [Cartographer](https://github.com/BeppeTemp/cartographer) plugin that **tells you when a KB deadline comes**.

Cartographer pages carry their due date in `review_after`, often beside a `waiting_on`. Cartographer shows those
dates (the `stale_claim` lint, the Work board of the Atlas), but nothing pushes them to you: if nobody looks, they
pass unnoticed. This plugin sends a **daily digest** of the pages whose `review_after` is **today or past** (and, if
you want, the next few days) to **Telegram, ntfy.sh, Discord, Slack, Pushover or Microsoft Teams**, and adds a page to the Atlas.

The plugin's name inside Cartographer is `deadlines`: its commands are `cartographer deadlines ...`.

> 📅 **KB deadlines** · Saturday December 12 · team-kb
> 🔴 2 overdue · 🟠 1 due today
>
> 🔴 **Overdue**
> ▸ [Post-quantum encryption plan]()
> &nbsp;&nbsp;&nbsp;&nbsp;Dec 7 (5 days ago) · ⛔ blocked · 📁 ops
> &nbsp;&nbsp;&nbsp;&nbsp;⏳ Waiting on: a few days of operation before removing the old identity
> ▸ [Certificate renewal]()
> &nbsp;&nbsp;&nbsp;&nbsp;Dec 10 (2 days ago) · 🔧 in progress · 📁 infra
>
> 🟠 **Due today**
> ▸ [Relay drops off the mesh]()
> &nbsp;&nbsp;&nbsp;&nbsp;🔧 in progress · 📁 troubleshooting
>
> 🗺 [Open the Atlas]()

## Features

- **Daily digest**, once per day after a local time you choose, repeated every day while a page stays overdue.
- **Six channels**: Telegram (HTML, forum topics), ntfy.sh, Discord, Slack, Pushover, Microsoft Teams (Adaptive
  Card through a Workflows webhook); several at once, each
  retried alone when it fails.
- **No scheduler to set up**: it runs at the end of every `cartographer sync`, which Cartographer's sync timer runs
  for you on Linux, macOS and Windows.
- **Atlas page** (Cartographer 0.33+): the deadlines of the open KB with a window to pick, and the notification
  settings and last send, secrets masked to their last 4 characters; sandboxed, read-only.
- **English or Italian** messages; links from each page to the Atlas.
- **Narrow permissions**: six fixed hosts (one a wildcard for Teams environments), seven named environment variables, one state folder, one secrets file.
  KB text is escaped for every format.

## Quick start

Needs Cartographer 0.30.0 or later, with a client connected to your KBs.

```sh
# 1. install, read what it may do, approve
cartographer plugin install https://github.com/elmassao/cartographer-notifier.git@v0.2.0
cartographer plugin show deadlines --files
cartographer plugin approve deadlines

# 2. the secret (here a Telegram bot token), outside any repository
mkdir -p ~/.config/kb-deadlines
install -m 600 /dev/null ~/.config/kb-deadlines/secrets.env
echo 'DEADLINES_TELEGRAM_TOKEN=123456:abc...' >> ~/.config/kb-deadlines/secrets.env

# 3. what to scan and where to send
cartographer plugin config deadlines kbs=team-kb channels=telegram telegram_chat_id=-1001234567890 \
  send_at=09:00 timezone=Europe/Rome atlas_url=https://kb.example.com/ui/

# 4. try it
cartographer deadlines test telegram
cartographer deadlines check --dry-run

# 5. let sync drive it
cartographer service sync-timer install --interval 30m
```

From then on the digest goes out at the first sync after 09:00, every day there is something due.

## Commands

| Command | What it does |
|---|---|
| `cartographer deadlines check [--dry-run] [--force]` | Sends the digest if it is due; `--dry-run` prints it without sending; `--force` ignores `send_at` and today's state |
| `cartographer deadlines status [--publish]` | Prints the configuration and the last run (secrets masked); `--publish` writes the status page now |
| `cartographer deadlines list [--json]` | Prints what is due, sends nothing |
| `cartographer deadlines test [channel ...]` | Sends a test message |
| `cartographer deadlines selftest` | Offline checks of the plugin itself |

MCP tool `deadlines_list` (read-only): an agent can ask what is due.

## Documentation

- [Configuration](docs/configuration.md): every setting, secrets, and how to set up each channel.
- [How it works](docs/how-it-works.md): what counts as a deadline, when it runs, the digest, the security model.
- [Atlas page](docs/atlas.md): what it shows, server setup, reverse proxy, the status page.
- [Development](docs/development.md): layout, work loop, adding a channel or a language, releasing.

## What you approve

| Permission | Why |
|---|---|
| KB **write** | Reads the KBs in `kbs` with `concept_list`; writes only its status page `services/deadlines`, and only when `status_kb` is set. Cartographer has no narrower grant than read/write: see [the security model](docs/how-it-works.md#security-model). |
| Network: `api.telegram.org`, `ntfy.sh`, `discord.com`, `hooks.slack.com`, `api.pushover.net`, `*.environment.api.powerplatform.com` (Teams Workflows) | The channels. A self-hosted ntfy, Gotify or another webhook is not reachable: hosts are fixed at approval. |
| Environment: `DEADLINES_TELEGRAM_TOKEN`, `DEADLINES_NTFY_TOKEN`, `DEADLINES_DISCORD_WEBHOOK`, `DEADLINES_SLACK_WEBHOOK`, `DEADLINES_PUSHOVER_TOKEN`, `DEADLINES_PUSHOVER_USER`, `DEADLINES_TEAMS_WEBHOOK` | The secrets. |
| Files: `~/.local/state/kb-deadlines/**` (read, write), `~/.config/kb-deadlines/secrets.env` (read) | The daily state; the secrets when they are not in the environment. |
| Event `sync.after` | Runs the check at the end of each sync (`run_on_sync=false` turns it off). |
| Server side: `kb: read`, tools `due` and `status` (`atlas=True`) | Pinned on the server only: the read-only tools the Atlas page calls, on the KBs of the pin. |
| Atlas page `page/` | Pinned with `atlas_page: true`: HTML and JavaScript the Atlas runs sandboxed, with no network of its own. |

## License

[MIT](LICENSE)
