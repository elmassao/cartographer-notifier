# Configuration

Everything that is not a secret is a plugin setting, set on the machine that runs the plugin:

```sh
cartographer plugin config deadlines key=value [key=value ...]
cartographer plugin config deadlines --unset key
cartographer plugin config deadlines            # print every setting, set or default
```

Settings never need a new approval and never widen a permission. They live in the client config
(`.cartographer.yaml`), so **no secret goes in a setting**: secrets are read as described in [Secrets](#secrets).

## Settings

| Setting | Type | Default | Meaning |
|---|---|---|---|
| `kbs` | string | — (required) | KBs to scan, comma separated, e.g. `team-kb,personal-kb`. Each must be a KB the client is connected to. |
| `channels` | string | — | Where to send, comma separated: `telegram`, `ntfy`, `discord`, `slack`, `pushover`, `teams`. Empty sends nothing; `check` still prints the digest. |
| `send_at` | string | `09:00` | Local `HH:MM` after which the daily digest goes out, once per day. Empty sends on every `check` run and never from sync. |
| `timezone` | string | `UTC` | IANA zone for `send_at` and for what counts as "today", e.g. `Europe/Rome`. |
| `language` | string | `en` | Language of the messages: `en` or `it`. |
| `atlas_url` | string | — | Atlas address, e.g. `https://kb.example.com/ui/`. When set, each page title links to it and the digest ends with an "Open the Atlas" link. |
| `upcoming_days` | int | `0` | Also list the pages due within this many days (0–365). `0` lists only today and past dates. |
| `exclude_statuses` | string | — | Statuses to skip, comma separated, e.g. `done,archived,superseded`. Empty includes every page with a `review_after`. |
| `telegram_chat_id` | string | — | Telegram chat id: a user, group or channel, e.g. `-1001234567890`. |
| `telegram_topic_id` | string | — | Forum topic id (`message_thread_id`) inside the chat, if the group has topics. |
| `ntfy_topic` | string | — | ntfy.sh topic name (1–64 letters, digits, `-` or `_`). |
| `status_kb` | string | — | KB where the plugin keeps its status page `services/deadlines`. Empty writes nothing. See [atlas.md](atlas.md). |
| `run_on_sync` | bool | `true` | Run the check at the end of every `cartographer sync`. `false` leaves it to an external scheduler. |

A wrong value is reported with the key to fix the next time the plugin runs (for example
`setting timezone: "Rome" is not an IANA time zone`).

## Secrets

Each secret is read from the environment first, then from `~/.config/kb-deadlines/secrets.env`:

```sh
mkdir -p ~/.config/kb-deadlines
install -m 600 /dev/null ~/.config/kb-deadlines/secrets.env
$EDITOR ~/.config/kb-deadlines/secrets.env
```

The file holds `KEY=VALUE` lines; `export KEY=VALUE`, quoted values and `#` comments are accepted. It exists because
the plugin usually runs from `cartographer sync` started by the sync timer, whose environment is not your shell's.

| Variable | Channel | Value |
|---|---|---|
| `DEADLINES_TELEGRAM_TOKEN` | telegram | Bot token from @BotFather (`<id>:<secret>`) |
| `DEADLINES_NTFY_TOKEN` | ntfy | Access token, only for a protected topic (optional) |
| `DEADLINES_DISCORD_WEBHOOK` | discord | Webhook URL (`https://discord.com/api/webhooks/...`) |
| `DEADLINES_SLACK_WEBHOOK` | slack | Incoming webhook URL (`https://hooks.slack.com/...`) |
| `DEADLINES_PUSHOVER_TOKEN` | pushover | Application token |
| `DEADLINES_PUSHOVER_USER` | pushover | User or group key |
| `DEADLINES_TEAMS_WEBHOOK` | teams | Workflows webhook URL (`https://...environment.api.powerplatform.com/...`) |

The plugin can read no other variable and no other file: both lists are fixed by the approved manifest.

## Channels

Each channel gets the digest in the format it draws best. KB text (titles, `waiting_on`) is escaped for that format,
so it can never become markup, a link, a mention or a command.

### Telegram

1. Create a bot with [@BotFather](https://t.me/BotFather) and put its token in `DEADLINES_TELEGRAM_TOKEN`.
2. Add the bot to the group or channel (in a channel it must be an administrator that can post).
3. Find the chat id: send a message in the chat, then open
   `https://api.telegram.org/bot<token>/getUpdates` and read `chat.id`. Groups and channels have negative ids.
4. For a group with topics, the topic id is the number at the end of a message link
   (`https://t.me/c/<chat>/<topic>/<message>`), or `message_thread_id` in `getUpdates`.

```sh
cartographer plugin config deadlines channels=telegram telegram_chat_id=-1001234567890 telegram_topic_id=42
cartographer deadlines test telegram
```

Format: HTML, with the page title linked to the Atlas; web previews off. A long digest is split into several
messages between lines.

### ntfy.sh

Pick a long, hard-to-guess topic name: on the public server, anyone who knows it can read the messages. Or reserve
the topic on an ntfy.sh account and set `DEADLINES_NTFY_TOKEN`.

```sh
cartographer plugin config deadlines channels=ntfy ntfy_topic=kb-deadlines-7f3a9c2e
```

Format: plain text, with the headline as the notification title; a tap opens `atlas_url`. Only `ntfy.sh` is
reachable: a self-hosted ntfy would need its host in the manifest (fork the plugin).

### Discord

Server settings → Integrations → Webhooks → New webhook → copy the URL into `DEADLINES_DISCORD_WEBHOOK`.

Format: Markdown, page titles as links; mentions and embeds are off.

### Slack

Create an app with an [incoming webhook](https://api.slack.com/messaging/webhooks) for the channel and put the URL in
`DEADLINES_SLACK_WEBHOOK`.

Format: mrkdwn, page titles as links; `&`, `<` and `>` from the KB are escaped, so `<!channel>` cannot get through.

### Pushover

Create an application at pushover.net; its token goes in `DEADLINES_PUSHOVER_TOKEN`, your user (or group) key in
`DEADLINES_PUSHOVER_USER`.

Format: HTML, one message of at most 1024 characters: the lines that fit are sent whole, the rest is left out.

### Microsoft Teams

Teams takes the digest from a **Workflows** webhook. The old "Incoming Webhook" connector (URLs on
`*.webhook.office.com`) was retired by Microsoft in 2026 and is refused.

1. In Teams, open the channel → **⋯** → **Workflows**, and pick the template **Send webhook alerts to a channel**
   (in the Workflows app: *Post to a channel when a webhook request is received*).
2. Name it, keep the team and channel, **Next**, **Add workflow**.
3. Copy the URL it shows (`https://<id>.environment.api.powerplatform.com:443/powerautomate/automations/direct/...?...&sig=...`).
   The `sig` parameter is the secret: whoever has the URL can post to the channel.
4. Put it in `DEADLINES_TEAMS_WEBHOOK`, add `teams` to `channels`, then `cartographer deadlines test teams`.

The message is posted by the account that created the workflow (shown as "*name* via Workflows"); a shared or
service account keeps it working if that person leaves. Your tenant may require an admin to allow the Workflows app
or Power Automate.

Format: an Adaptive Card 1.4, full width: the counts, one section per kind (overdue in red, today in orange, coming
up in blue), each page title clickable to the Atlas, and an "Open the Atlas" button. KB text goes only into
`TextRun` elements, which Teams draws as plain text, so a title cannot become Markdown or a link. Up to 40 pages are
shown; the rest is counted.

## Several channels

`channels=telegram,discord` sends the same digest to both. When one fails, the next run retries only that one;
the others are not sent twice on the same day.

## Changing the time

`send_at` and `timezone` together decide when the digest leaves: at the first run after that local time. With the
sync timer every 30 minutes, `send_at=09:00` means a message between 09:00 and 09:30. To get it at a precise time,
run `cartographer deadlines check` from your own scheduler at that time and set `run_on_sync=false`.
