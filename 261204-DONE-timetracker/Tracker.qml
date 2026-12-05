// Tracker.qml — timer state, idle detection and reminders. No UI.
//
// State lives in $XDG_DATA_HOME/omarchy-timetracker/state.json, so a running
// timer survives shell restarts and reboots. Finished entries are appended to
// log.jsonl in the same directory, one JSON object per line.
//
// A run can carry a name. Named runs add up per name in state.json's
// `sessions`, so resuming a name starts a fresh run (the bar counts from 0)
// while the session list shows the sum of every run under that name.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "Leader.js" as Leader

Scope {
    id: tracker

    // Only the leader watches idle and posts notifications, so a bar drawn on
    // several monitors doesn't prompt once per monitor. See Leader.js.
    property bool leader: false
    Component.onCompleted: leader = Leader.claim(tracker)
    Component.onDestruction: {
        closing = true;
        Leader.release(tracker);
    }
    // Set while this Tracker is torn down (its bar went away with a monitor
    // turned off): its prompt process is killed then, which is no answer.
    property bool closing: false
    property real idleMinutes: 5     // no input for this long = away
    property real forgetMinutes: 10  // active this long with no timer = reminder
    property real remindMinutes: 30  // gap between repeated reminders

    readonly property string dir: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/omarchy-timetracker"
    readonly property string logFile: dir + "/log.jsonl"

    property bool ready: false
    property real now: Date.now()
    property real activeSince: Date.now()
    property real lastReminder: 0

    readonly property bool running: store.start > 0
    readonly property bool awaitingAnswer: running && store.idleSince > 0
    readonly property real elapsed: running ? Math.max(0, now - store.start) : 0
    readonly property real todayMs: (store.todayDate === dayKey(now) ? store.todayMs : 0) + elapsed
    readonly property string name: running ? store.name : ""

    // Every named session, most recent first, the running one on top. Totals
    // are what earlier runs recorded; add `elapsed` for the active entry.
    // Kept free of `now` so the list doesn't rebuild every second.
    readonly property var allSessions: {
        const list = [];
        const saved = savedSessions();
        for (let i = 0; i < saved.length; i++) {
            const s = saved[i];
            if (!s || typeof s.name !== "string" || s.name === "")
                continue;
            list.push({
                name: s.name,
                totalMs: Number(s.totalMs) || 0,
                lastMs: Number(s.lastMs) || 0,
                active: running && s.name === store.name
            });
        }
        if (running && store.name !== "" && !list.some(s => s.active))
            list.push({ name: store.name, totalMs: 0, lastMs: store.start, active: true });
        list.sort((a, b) => (b.active - a.active) || (b.lastMs - a.lastMs));
        return list;
    }

    // The sessions the popup lists: those of archived projects are hidden,
    // unless one of them is running.
    readonly property var sessions: allSessions.filter(s => s.active || !isArchived(projectOf(s.name)))

    // Projects: a session named "project:task" belongs to "project" (the text
    // before the first colon). Derived from the session names, so renaming or
    // deleting sessions updates them. Totals add up the project's sessions;
    // add `elapsed` for the active one. Archived projects are only hidden:
    // their sessions and totals stay in state.json.
    readonly property var allProjects: {
        const byName = {};
        const list = [];
        for (let i = 0; i < allSessions.length; i++) {
            const s = allSessions[i];
            const p = projectOf(s.name);
            if (p === "")
                continue;
            let e = byName[p];
            if (!e) {
                e = byName[p] = { name: p, totalMs: 0, lastMs: 0, count: 0, active: false, archived: isArchived(p) };
                list.push(e);
            }
            e.totalMs += s.totalMs;
            e.lastMs = Math.max(e.lastMs, s.lastMs);
            e.count += 1;
            e.active = e.active || s.active;
        }
        list.sort((a, b) => (b.active - a.active) || (b.lastMs - a.lastMs));
        return list;
    }

    readonly property var projects: allProjects.filter(p => !p.archived)
    readonly property var archivedProjects: allProjects.filter(p => p.archived)

    function projectOf(sessionName) {
        const n = String(sessionName || "");
        const i = n.indexOf(":");
        return i > 0 ? n.slice(0, i).trim() : "";
    }

    function taskOf(sessionName) {
        const n = String(sessionName || "");
        const i = n.indexOf(":");
        return i > 0 ? n.slice(i + 1).trim() : n;
    }

    function savedArchived() {
        try {
            const l = JSON.parse(JSON.stringify(store.archived || []));
            return Array.isArray(l) ? l.filter(x => typeof x === "string" && x !== "") : [];
        } catch (e) {
            return [];
        }
    }

    function isArchived(project) {
        return project !== "" && savedArchived().indexOf(project) >= 0;
    }

    // ---- projects -----------------------------------------------------------

    function archiveProject(project) {
        const list = savedArchived();
        if (project === "" || list.indexOf(project) >= 0)
            return;
        list.push(project);
        store.archived = list;
    }

    function unarchiveProject(project) {
        const list = savedArchived();
        if (list.indexOf(project) < 0)
            return;
        store.archived = list.filter(x => x !== project);
    }

    function cleanProject(n) {
        return cleanName(n).replace(/:/g, "").trim();
    }

    // Rename a project: every "old: task" session becomes "new: task". If
    // "new" is already a project, the two merge, and same-named tasks add
    // their totals. The merged project stays archived only if both were.
    function renameProject(oldName, newName) {
        const n = cleanProject(newName);
        if (n === "" || n === oldName)
            return false;
        const target = n;
        const merged = [];
        const byName = {};
        const saved = savedSessions();
        const targetExisted = saved.some(s => s && projectOf(s.name) === target);
        for (let i = 0; i < saved.length; i++) {
            const s = saved[i];
            if (!s || typeof s.name !== "string")
                continue;
            let name = s.name;
            if (projectOf(name) === oldName) {
                const task = taskOf(name);
                name = task !== "" ? target + ": " + task : target + ":";
            }
            const prev = byName[name];
            if (prev) {
                prev.totalMs += Number(s.totalMs) || 0;
                prev.lastMs = Math.max(prev.lastMs, Number(s.lastMs) || 0);
            } else {
                const e = { name: name, totalMs: Number(s.totalMs) || 0, lastMs: Number(s.lastMs) || 0 };
                byName[name] = e;
                merged.push(e);
            }
        }
        store.sessions = merged;

        const arch = savedArchived();
        const oldArchived = arch.indexOf(oldName) >= 0;
        const newArchived = arch.indexOf(target) >= 0;
        let next = arch.filter(x => x !== oldName && x !== target);
        if (targetExisted ? (oldArchived && newArchived) : oldArchived)
            next.push(target);
        store.archived = next;

        if (isRunning() && projectOf(store.name) === oldName) {
            const task = taskOf(store.name);
            store.name = task !== "" ? target + ": " + task : target + ":";
        }
        return true;
    }

    // ---- actions ------------------------------------------------------------
    // These read store directly: bindings on JsonAdapter properties (like
    // `running`) update a beat late, so stop() then start() in one call would
    // see a stale `running`.

    function isRunning() {
        return store.start > 0;
    }

    function toggle() {
        isRunning() ? stop() : start(0);
    }

    function start(fromMs, sessionName) {
        if (isRunning())
            return;
        forgotPrompt.running = false;
        store.idleSince = 0;
        store.name = cleanName(sessionName);
        store.start = fromMs > 0 ? fromMs : Date.now();
        if (store.name !== "") {
            touchSession(store.name, store.start);  // saved from the start
            unarchiveProject(projectOf(store.name));  // working on it again
        }
        now = Date.now();
    }

    // Continue a named session: closes whatever runs now and starts a new
    // run under that name. The bar shows only the new run.
    function resume(sessionName) {
        const n = cleanName(sessionName);
        if (n === "" || (isRunning() && store.name === n))
            return;
        stop();
        start(0, n);
    }

    // Name (or rename) the running timer, or start a named one. Renaming
    // moves only the current run; the old name keeps its earlier runs, and
    // is dropped only if this run was all it had.
    function setName(sessionName) {
        if (!isRunning()) {
            start(0, sessionName);
            return;
        }
        const old = store.name;
        const n = cleanName(sessionName);
        if (n === old)
            return;
        if (old !== "") {
            const list = savedSessions();
            const i = list.findIndex(s => s && s.name === old);
            if (i >= 0 && !(Number(list[i].totalMs) > 0)) {
                list.splice(i, 1);
                store.sessions = list;
            }
        }
        store.name = n;
        if (n !== "") {
            touchSession(n, store.start);
            unarchiveProject(projectOf(n));
        }
    }

    // Rename a named session. Renaming onto an existing name merges the two
    // totals. The running timer follows the rename if it was that session.
    function renameSession(oldName, newName) {
        const n = cleanName(newName);
        if (n === "" || n === oldName)
            return false;
        const list = savedSessions();
        const i = list.findIndex(s => s && s.name === oldName);
        const j = list.findIndex(s => s && s.name === n);
        if (i >= 0) {
            if (j >= 0) {
                list[j] = {
                    name: n,
                    totalMs: (Number(list[j].totalMs) || 0) + (Number(list[i].totalMs) || 0),
                    lastMs: Math.max(Number(list[i].lastMs) || 0, Number(list[j].lastMs) || 0)
                };
                list.splice(i, 1);
            } else {
                list[i] = { name: n, totalMs: Number(list[i].totalMs) || 0, lastMs: Number(list[i].lastMs) || 0 };
            }
            store.sessions = list;
        }
        if (isRunning() && store.name === oldName)
            store.name = n;
        unarchiveProject(projectOf(n));  // otherwise it would vanish from the list
        return true;
    }

    // Forget a named session's total. If it is running, the timer keeps
    // going as an unnamed run. log.jsonl keeps its past entries.
    function deleteSession(sessionName) {
        store.sessions = savedSessions().filter(s => !s || s.name !== sessionName);
        if (isRunning() && store.name === sessionName)
            store.name = "";
    }

    function cleanName(n) {
        return String(n || "").replace(/\s+/g, " ").trim().slice(0, 80);
    }

    function stop() {
        if (!isRunning())
            return;
        idlePrompt.running = false;
        record(store.start, Date.now());
        store.start = 0;
        store.idleSince = 0;
        store.name = "";
        activeSince = Date.now();
        lastReminder = 0;
        now = Date.now();
    }

    // ---- bookkeeping --------------------------------------------------------

    function dayKey(ms) {
        return Qt.formatDate(new Date(ms), "yyyy-MM-dd");
    }

    // Every run is kept, however short.
    function record(startMs, endMs) {
        endMs = Math.max(startMs, endMs);
        const entry = {
            start: new Date(startMs).toISOString(),
            end: new Date(endMs).toISOString(),
            minutes: Math.round((endMs - startMs) / 60000),
            seconds: Math.round((endMs - startMs) / 1000)
        };
        if (store.name !== "") {
            entry.name = store.name;
            addToSession(store.name, endMs - startMs, endMs);
        }
        const line = JSON.stringify(entry);
        Quickshell.execDetached(["sh", "-c", 'printf "%s\\n" "$1" >> "$2"', "sh", line, logFile]);

        const key = dayKey(endMs);
        if (store.todayDate !== key) {
            store.todayDate = key;
            store.todayMs = 0;
        }
        store.todayMs += endMs - startMs;
    }

    // A list read back from state.json is a QVariantList, not a JS array
    // (Array.isArray is false), so copy it into a plain array first.
    function savedSessions() {
        try {
            const l = JSON.parse(JSON.stringify(store.sessions || []));
            return Array.isArray(l) ? l : [];
        } catch (e) {
            return [];
        }
    }

    // Make sure a named session is in the saved list, so it shows (and
    // survives) from the moment a run under it starts.
    function touchSession(sessionName, atMs) {
        const list = savedSessions();
        const i = list.findIndex(s => s && s.name === sessionName);
        if (i >= 0) {
            list[i] = { name: sessionName, totalMs: Number(list[i].totalMs) || 0, lastMs: Math.max(Number(list[i].lastMs) || 0, atMs) };
        } else {
            list.push({ name: sessionName, totalMs: 0, lastMs: atMs });
        }
        store.sessions = list;
    }

    function addToSession(sessionName, ms, endMs) {
        const list = savedSessions();
        const i = list.findIndex(s => s && s.name === sessionName);
        const prev = i >= 0 ? list[i] : { name: sessionName, totalMs: 0 };
        const next = { name: sessionName, totalMs: (Number(prev.totalMs) || 0) + ms, lastMs: endMs };
        if (i >= 0)
            list[i] = next;
        else
            list.push(next);
        store.sessions = list;  // reassign so the adapter sees the change
    }

    function minutesSince(ms) {
        return Math.max(1, Math.round((Date.now() - ms) / 60000));
    }

    // ---- "you were away" prompt --------------------------------------------
    // Asked when you come back, not while you're gone.

    function promptIdle() {
        if (!leader || !awaitingAnswer || idle.isIdle || idlePrompt.running)
            return;
        const away = minutesSince(store.idleSince);
        idlePrompt.awayFrom = store.idleSince;
        // One prompt on screen at a time. A monitor turned off and on again
        // rebuilds the bar, and a shell restart reloads it, each with a new
        // Tracker that asks again; the notification id saved in state.json
        // lets it replace the earlier prompt instead of adding another.
        // notify-send prints the id first (sent to stderr here, so stdout
        // holds only the answer), then the chosen action.
        const replace = store.promptId > 0 ? ["--replace-id=" + store.promptId] : [];
        idlePrompt.command = ["sh", "-c", 'stdbuf -oL notify-send --print-id "$@" | { IFS= read -r id; printf "%s\\n" "$id" >&2; cat; }', "sh"].concat(replace, ["--app-name=TimeTracker", "--urgency=critical", "--action=discard=Discard " + away + " min", "--action=keep=Keep", "Away for " + away + " min", "The timer kept running. Keep or discard the time you were away?"]);
        idlePrompt.running = true;
    }

    function resolveIdle(action, awayFrom) {
        // Ignore stale answers: timer stopped or a newer away period since.
        if (closing || !isRunning() || store.idleSince !== awayFrom)
            return;
        if (action === "discard") {
            record(store.start, awayFrom);  // close the entry when you left...
            store.start = Date.now();       // ...and keep tracking from now
        }
        store.idleSince = 0;              // "keep" or dismissed: nothing to cut
        now = Date.now();
    }

    Process {
        id: idlePrompt
        property real awayFrom: 0
        stdout: StdioCollector {
            onStreamFinished: tracker.resolveIdle(text.trim(), idlePrompt.awayFrom)
        }
        stderr: SplitParser {
            onRead: function (line) {
                const id = parseInt(line, 10);
                if (id > 0)
                    store.promptId = id;
            }
        }
    }

    // ---- "you forgot to start" reminder ------------------------------------

    function promptForgot() {
        const since = activeSince;
        forgotPrompt.since = since;
        forgotPrompt.command = ["notify-send", "--app-name=TimeTracker", "--action=back=Start from " + Qt.formatTime(new Date(since), "HH:mm"), "--action=now=Start now", "Not tracking time", "You've been active for " + minutesSince(since) + " min with no timer running."];
        forgotPrompt.running = true;
        lastReminder = Date.now();
    }

    Process {
        id: forgotPrompt
        property real since: 0
        stdout: StdioCollector {
            onStreamFinished: {
                const action = text.trim();
                if (action === "back")
                    tracker.start(forgotPrompt.since);
                else if (action === "now")
                    tracker.start(0);
            }
        }
    }

    // ---- idle detection -----------------------------------------------------

    IdleMonitor {
        id: idle
        enabled: tracker.ready && tracker.leader
        timeout: tracker.idleMinutes * 60       // seconds
        respectInhibitors: true                 // a playing video counts as active
        onIsIdleChanged: {
            const t = Date.now();
            if (isIdle) {
                if (tracker.running && store.idleSince <= 0)
                    store.idleSince = Math.max(store.start, t - timeout * 1000);
            } else {
                tracker.activeSince = t;
                tracker.promptIdle();
            }
        }
    }

    // Display tick: advances `now` once per second of elapsed time while the
    // timer runs. A plain 1 s repeat drifts against the second boundaries
    // (QML timers fire a few ms early or late), so the label would repeat one
    // second and skip the next. Each tick is armed for just after the next
    // whole second since start instead, which corrects any drift.
    Timer {
        id: secondTick
        function arm() {
            if (!tracker.ready || !tracker.running) {
                stop();
                return;
            }
            const into = Math.max(0, Date.now() - store.start) % 1000;
            interval = 1000 - into + 20;
            restart();
        }
        onTriggered: {
            tracker.now = Date.now();
            arm();
        }
    }
    onReadyChanged: secondTick.arm()
    onRunningChanged: secondTick.arm()
    Connections {
        target: store
        function onStartChanged() {
            secondTick.arm();  // "discard" restarts from now: new phase
        }
    }

    // Housekeeping tick: suspend detection and the "forgot to start" reminder.
    // It keeps its own lastTick, because the display tick updates `now` too
    // often to measure a gap from.
    Timer {
        property real lastTick: Date.now()
        interval: 10000
        repeat: true
        running: tracker.ready
        onRunningChanged: if (running) lastTick = Date.now()
        onTriggered: {
            const t = Date.now();
            const gap = t - lastTick;
            lastTick = t;
            tracker.now = t;
            tracker.leader = Leader.claim(tracker);  // take over if the leader's bar went away
            if (!tracker.leader)
                return;

            // Suspend doesn't register as idle (the compositor's idle clock stops),
            // so a long jump between ticks is treated as time away.
            if (gap > tracker.idleMinutes * 60000) {
                tracker.activeSince = t;
                if (tracker.running && store.idleSince <= 0) {
                    store.idleSince = Math.max(store.start, t - gap);
                    tracker.promptIdle();
                }
                return;
            }

            if (tracker.running || idle.isIdle || forgotPrompt.running)
                return;
            if (t - tracker.activeSince >= tracker.forgetMinutes * 60000 && t - tracker.lastReminder >= tracker.remindMinutes * 60000)
                tracker.promptForgot();
        }
    }

    // ---- persistence --------------------------------------------------------

    Process {
        command: ["mkdir", "-p", tracker.dir]
        running: true
        onExited: storeFile.path = tracker.dir + "/state.json"
    }

    FileView {
        id: storeFile
        watchChanges: true
        onFileChanged: reload()
        // One write per event-loop turn: resume() changes several fields in a
        // row, and a write of the in-between state, read back by the watcher,
        // could overwrite the final one.
        onAdapterUpdated: Qt.callLater(writeAdapter)
        onLoaded: {
            if (tracker.ready)
                return;
            tracker.now = Date.now();
            tracker.ready = true;
            tracker.promptIdle();  // answer an away period left open by a restart
        }
        onLoadFailed: function (error) {
            if (error === FileViewError.FileNotFound)
                writeAdapter();
            tracker.now = Date.now();
            tracker.ready = true;
        }

        JsonAdapter {
            id: store
            property real start: 0       // epoch ms; 0 = stopped
            property real idleSince: 0   // epoch ms; >0 = away period awaiting an answer
            property real promptId: 0    // notification id of the last away prompt, to replace it
            property string todayDate: ""
            property real todayMs: 0
            property string name: ""     // name of the running session; "" = unnamed
            property var sessions: []    // [{name, totalMs, lastMs}] summed over finished runs
            property var archived: []    // project names hidden from the popup (never deleted)
        }
    }
}
