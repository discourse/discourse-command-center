# Manual testing guide

The command center turns the existing admin search (the `Cmd/Ctrl + /` palette)
into a place where you type plain-language commands and confirm them in
**plan mode** before anything runs.

## Script

The plugin ships one runner script under `script/`. Run it from the Discourse
repo root.

**Seed the test users** — enables the plugin and creates an admin (`cc_admin`)
plus the targets the scenarios act on (`cc_bob`, `cc_alice`, `cc_john`,
`cc_carol`) and an ambiguous pair (`alex_one`, `alex_two`). All users share the
password `Testpass1234!`. The script is idempotent — re-run it any time to reset
the targets back to a clean BEFORE state (un-suspended, un-silenced, admin
revoked) without touching the rest of the dev DB:

```bash
bin/rails runner plugins/discourse-command-center/script/seed_test_scenarios.rb
```

Then sign in as `cc_admin` / `Testpass1234!`, go to `/admin`, and open the
palette with **`Cmd + /`** (macOS) or **`Ctrl + /`** (Windows/Linux). You can
also click the search box at the top of the admin sidebar.

## Seeing what commands exist

Two places list the available commands:

- **In the palette** — open it and, before typing anything, the **COMMANDS**
  group lists every command (click one to start it).
- **Admin reference page** — **Admin → Plugins → Command center → Commands**
  (`/admin/plugins/discourse-command-center/commands`) shows each command with
  its triggers and parameters.

## How to read each scenario

For each one: **TYPE** the command into the palette, confirm the **PLAN** that
appears, then **CONFIRM** and check the **EXPECTED** result. In the plan card:

- detected parameters show as **pills** (User, Suspend until, …) with a
  "Detected from …" caption — **click a pill to edit it** (a user chooser, a
  calendar for dates, or a text box appears);
- any parameter that wasn't detected shows its editor directly (e.g. an empty
  required **Reason**).

Nothing happens until you press Confirm — that is the whole point of plan mode.
Because every parameter is editable, a mis-detected value (e.g. a username read
as the reason) can simply be fixed before confirming.

---

### 1) Suspend a user (service-backed, missing field collected)

- **TYPE**: `suspend cc_bob 3 weeks`
- **PLAN**: the **Commands** group shows "Suspend a user". Select it (click or
  Enter). You get a **User** pill (cc_bob) and a **Suspend until** pill
  (~3 weeks out), each captioned "Detected from …", plus an empty required
  **Reason** field. Click the **Suspend until** pill to open a **calendar** and
  adjust the date, or the **User** pill to swap the account.
- **ACTION**: type a reason (e.g. `spam`), press Confirm.
- **EXPECTED**: success message. In `/admin/users/list/suspended` (or the user's
  admin page) `cc_bob` is now suspended until that date.
- **Variants worth trying**:
  - `ban cc_bob 2d` — `ban` is an alias of `suspend`; `2d` = 2 days.
  - `suspend cc_bob because trolling tomorrow` — labelled reason + a
    relative date keyword.

### 2) Silence a user

- **TYPE**: `silence cc_bob 1 week`
- **PLAN**: "Silence a user" with the user + duration detected, **Reason**
  required.
- **EXPECTED**: after Confirm, the user is silenced until the date. (`mute` is an
  alias.)

### 3) Create a category (quoted name)

- **TYPE**: `create category 'radios'`
- **PLAN**: "Create a category", with the name **radios** pre-filled (quotes are
  treated as one value).
- **EXPECTED**: after Confirm, a new **radios** category exists at
  `/admin/config/category`.

### 4) Grant admin (confirmation flow — routes you out)

- **TYPE**: `grant admin to cc_alice`
- **PLAN**: "Grant admin". Note the preview explains this needs confirmation.
- **EXPECTED**: Confirm **does not** flip the bit directly. It routes you to
  `cc_alice`'s admin page, where the normal 2FA/email-confirmation "Grant admin"
  flow lives. `cc_alice` is **not** admin yet — that is intentional (granting
  admin can't be a one-click action). The word `to` is ignored when matching.

### 5) Impersonate a user (session change)

- **TYPE**: `impersonate cc_john`
- **PLAN**: "Impersonate a user".
- **EXPECTED**: after Confirm you are signed in as `cc_john` and land on the
  homepage. Use the user menu → "Stop impersonating" to return.

### 6) Create a group

- **TYPE**: `create group 'site_baddies'`
- **PLAN**: "Create a group" with the name pre-filled.
- **EXPECTED**: after Confirm, the **site_baddies** group exists at
  `/admin/groups`.

### 7) Permission denied (plan mode protects you)

- **TYPE**: `suspend cc_admin trolling tomorrow` (an admin can't be suspended;
  the command is fully specified — user, reason, and date)
- **PLAN**: once everything the permission check needs is filled in, the card
  shows a warning and the **Confirm button is disabled** — the server reports
  the action isn't allowed.
- **Note**: if you leave a required field empty (e.g. just `suspend cc_admin`),
  the card shows the form instead of a warning — the verdict is "pending" until
  the command is complete. Either way the execute endpoint re-checks and returns
  403, so a denied action can never run.

### 8) Ambiguous user (you pick the right one)

- **TYPE**: `suspend alex 1 week`
- **PLAN**: because both `alex_one` and `alex_two` match "alex", the user field is
  presented as a chooser (rather than auto-filled) so you select the intended
  account before Confirm becomes available.

### 9) User quick action (not everything is a command)

- **TYPE**: just a username, e.g. `cc_carol`
- **EXPECTED**: a **User quick actions** entry appears linking straight to
  `cc_carol`'s admin page — typing a name takes you to the person, no LLM
  involved.

### 10) Plain admin search still works

- **TYPE**: `min topic title`
- **EXPECTED**: the existing **Search results** group still lists the matching
  site setting. The command center adds groups above; it doesn't replace the
  normal search.

---

## Inspecting state from the console

```ruby
# bin/rails c
u = User.find_by(username: "cc_bob")
[u.suspended?, u.suspended_till, u.silenced?]
UserHistory.where(target_user_id: u.id).pluck(:action, :details)

# The same parse the server does for the palette:
g = User.find_by(username: "cc_admin").guardian
DiscourseCommandCenter::Parser.parse("ban cc_bob 3 weeks", guardian: g).values
```

## Endpoints (for poking directly)

All under `/admin/plugins/command-center` (admin only):

- `GET  /catalog.json` — the command list the client matches against.
- `POST /plan.json` — `{ command_id, text }` → resolved params, missing fields,
  preview, `guardian_allowed`.
- `POST /execute.json` — `{ command_id, params }` → runs (server re-resolves and
  re-checks permission first), returns a result or a `directive`.
