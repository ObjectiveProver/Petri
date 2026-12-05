# TimeTracker

A time tracker for the Omarchy 4 (Quattro) bar. It shows the running timer in the bar, groups your work into named sessions and projects, reminds you when you're working without a timer, and asks whether to keep or discard time spent away.

### Install

```sh
cp <THESE FILES> ~/.config/omarchy/plugins/objectiveprover.timetracker
omarchy-shell shell rescanPlugins
omarchy plugin enable objectiveprover.timetracker
```

The folder must be named `objectiveprover.timetracker`, matching the `id` in `manifest.json`.

## Features

- A timer in the bar showing the current run (`h:mm:ss`), with the session name, start time and today's total in the tooltip.
- Click the bar icon to open the sessions popup, where you start, stop and name runs.
- Today's total at the top of the popup, live while a timer runs.
- Named sessions: give a run a name and its time adds up across runs; resume any past session with one click.
- Rename, merge and delete sessions from the popup.
- Projects: name a session `project: task` and it's grouped under `project`, with a total for the whole project.
- Start a new task in a project with the + button, so you only type the task name.
- Rename, merge and archive projects; archived ones are hidden but can be shown and restored.
- Full keyboard control: Up/Down to pick, Enter to start, F2 to rename, Del to delete or archive, Esc to cancel.
- A reminder when you've been active for a while without a timer, with the option to start it from when you actually began.
- Away detection: when you come back from being idle or suspended, choose to keep or discard the time you were gone.
- A running timer survives shell restarts.

## Settings

Settings go as keys on the widget's entry in `~/.config/omarchy/shell.json`:

```json
"bar": {
  "layout": {
    "right": [
      { "id": "objectiveprover.timetracker", "idleMinutes": 5, "forgetMinutes": 10, "remindMinutes": 30 }
    ]
  }
}
```

- `idleMinutes` (default 5): minutes without input before you count as away.
- `forgetMinutes` (default 10): minutes of activity without a timer before the reminder.
- `remindMinutes` (default 30): how often the reminder repeats.

## Data

Everything is stored in `$XDG_DATA_HOME/omarchy-timetracker/` (by default `~/.local/share/omarchy-timetracker/`):

- `state.json`: the running timer, today's total, session totals and archived projects.
- `log.jsonl`: one line per finished run, `{"start": ISO, "end": ISO, "minutes": n, "seconds": n, "name": "..."}`, for use in your own reports.
