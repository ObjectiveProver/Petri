# TimeTracker: spec

Implementation notes for the plugin. User-facing docs are in `README.md`.

## Bar

- Shows a timer icon.
- While running, shows `h:mm:ss` for the current run only (not the session total).
- A `?` means an away period is waiting for an answer.
- A click (left or right) opens and closes the sessions popup. The timer is not started or stopped from the bar, only from the popup.
- Tooltip: session name, start time and today's total.

## Sessions popup

- Top row: today's total (`h:mm:ss`, the running run included) and a name field with a play button (stop while running).
- Starting:
  - Play, or Enter, starts a run named after the field, or an unnamed run if it's empty.
  - A name that matches an existing session continues it.
- While running, Enter in the field renames the current run (empty = unnamed).
- Session list:
  - Lists named sessions, most recent first. Unnamed runs are not listed.
  - Each row has a play button to resume it (stop on the running one).
  - Up/Down selects a row; Enter resumes it.
  - Each row shows the total of every run under that name.
- Resuming closes the current run and starts a new one under that name. The bar shows only the new run's time.
- Hovering or selecting a row shows rename and delete buttons (F2 / Del on the selected row).
- Rename:
  - Edits the name in place: Enter saves, Esc cancels.
  - Renaming onto an existing name asks for confirmation, then merges the two sessions into one (totals added).
  - Cancelling the confirmation returns to the editor with the typed text kept.
- Delete:
  - Asks for confirmation first.
  - Removes the session and its total from the list.
  - Past `log.jsonl` entries are kept.
  - If that session is running, the timer keeps going unnamed.

## Projects

- A session named `project: task` belongs to `project`, the text before the first colon.
- Spaces around the colon are ignored: `Acme:header` and `Acme: footer` are both in `Acme`.
- Projects aren't stored separately; they are derived from session names, so renaming or deleting a session updates them.
- List (below the sessions):
  - Running project first, then most recent.
  - Each row shows its number of sessions and the total of all of them (live while one runs).
- New task:
  - The + on a project row (or Enter on a selected one) fills the name field with `project: `.
  - The field switches to *New task*.
  - Enter or play then starts that task as a new run, stopping the running timer (it doesn't rename it).
- Hovering or selecting a project row shows rename and archive buttons (F2 / Del).
- Rename:
  - Renames all its sessions: `Old: task` becomes `New: task`.
  - Colons typed in the new name are dropped.
  - Renaming onto an existing project asks for confirmation, then merges them; tasks with the same name add their totals.
- Archive:
  - Projects are never deleted, only archived.
  - An archived project and its sessions are hidden from the lists, but everything stays in `state.json`.
  - *Show archived* at the bottom of the list shows them dimmed, so they can be renamed or unarchived (Enter or Del on a selected one).
  - Starting a task in an archived project, or renaming a session into one, unarchives it.

## Forgot to start

- After `forgetMinutes` of activity with no timer, sends a notification with *Start from HH:MM* or *Start now*.
- *Start from HH:MM* backdates the start to when the user became active.
- Repeats every `remindMinutes`.

## Away

- Triggered after `idleMinutes` without input, or by a suspend.
- Nothing happens until the user comes back. Then it asks *Keep* or *Discard N min*.
- Discard closes the entry at the moment the user left and keeps tracking from now.
- Dismissing the notification counts as Keep.
- Only one prompt is on screen at a time. Its notification id is saved in `state.json`, so a prompt posted again (the bar is rebuilt when the monitor is turned off and on, or the shell restarts) replaces the earlier one.
- With several monitors, only one of the bar widgets posts notifications (`Leader.js`).

## Settings

- Read from the widget's entry in the shell config.
- `idleMinutes` (5), `forgetMinutes` (10), `remindMinutes` (30).

## Data

- Stored in `$XDG_DATA_HOME/omarchy-timetracker/` (default `~/.local/share/omarchy-timetracker/`).
- `state.json` holds:
  - the running timer and its name
  - a pending away period
  - today's total
  - the per-name totals of named sessions (`sessions`)
  - the names of archived projects (`archived`)
- `log.jsonl`:
  - One line per finished entry: `{"start": ISO, "end": ISO, "minutes": n, "seconds": n, "name": "..."}`.
  - `name` is only present for named runs.
  - Every run is kept, however short.
- A named session is saved to `sessions` as soon as a run under it starts, so it is listed (at 0:00:00) right away and survives restarts.
- A running timer survives a shell restart because it is kept in `state.json`.

## Debug

```sh
omarchy plugin validate ~/.config/omarchy/plugins/objectiveprover.timetracker
qmllint -I "$OMARCHY_PATH/shell" BarWidget.qml Tracker.qml
qs log -p "$OMARCHY_PATH/shell" --tail 100
```

- After editing the QML, run `omarchy restart shell`.
- The shell reloads the plugin on save, but it reuses the compiled component it already has, so code changes don't show up until a restart.
