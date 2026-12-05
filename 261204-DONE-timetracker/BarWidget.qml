// BarWidget.qml — shows the timer in the bar. A click opens the sessions
// popup, where play/stop buttons start and stop the timer, the running
// session can be named, and named sessions can be resumed.

import QtQuick
import QtQuick.Controls as QQC
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
    id: root
    moduleName: "objectiveprover.timetracker"
    ipcTarget: "objectiveprover.timetracker"

    implicitWidth: button.implicitWidth
    implicitHeight: button.implicitHeight

    readonly property string icon: String.fromCodePoint(0xF051B)  // nf-md-timer_outline
    readonly property string playIcon: String.fromCodePoint(0xF040A)  // nf-md-play
    readonly property string stopIcon: String.fromCodePoint(0xF04DB)  // nf-md-stop
    readonly property string plusIcon: String.fromCodePoint(0xF0415)  // nf-md-plus
    readonly property string archiveIcon: String.fromCodePoint(0xF003C)  // nf-md-archive
    readonly property string unarchiveIcon: String.fromCodePoint(0xF125B)  // nf-md-archive_arrow_up
    readonly property string pencilIcon: String.fromCodePoint(0xF03EB)  // nf-md-pencil
    readonly property string trashIcon: String.fromCodePoint(0xF01B4)  // nf-md-delete
    readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
    readonly property color dim: Qt.darker(foreground, 1.55)
    readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

    // Keyboard cursor in the session list; -1 = in the name field.
    property int cursor: -1
    property string renaming: ""         // session whose name is being edited inline
    property string renamingProject: ""  // project whose name is being edited inline
    property string renameDraft: ""      // text the inline editor opens with
    property bool showArchived: false    // list archived projects too
    // Set by a project's "+": the field holds a new task, so Enter / play
    // start it as a new run instead of renaming the running one.
    property bool newTask: false
    // The field edits the running session (rename) rather than a new one.
    readonly property bool editingRunning: tracker.running && !newTask
    // Action waiting in the confirm dialog: {kind: "delete", name},
    // {kind: "merge", name, target} or {kind: "mergeProject", name, target};
    // null = no dialog.
    property var pending: null

    // Project rows in list order: active ones, then archived if shown.
    readonly property var visibleProjects: showArchived ? tracker.projects.concat(tracker.archivedProjects) : tracker.projects

    function numSetting(key, fallback) {
        const v = root.settings ? root.settings[key] : undefined;
        const n = Number(v);
        return v === undefined || v === null || v === "" || isNaN(n) ? fallback : n;
    }

    function hm(ms) {
        const m = Math.floor(ms / 60000);
        return Math.floor(m / 60) + ":" + String(m % 60).padStart(2, "0");
    }

    function hms(ms) {
        const s = Math.floor(ms / 1000);
        return Math.floor(s / 3600) + ":" + String(Math.floor(s / 60) % 60).padStart(2, "0") + ":" + String(s % 60).padStart(2, "0");
    }

    function lastUsed(ms) {
        if (ms <= 0)
            return "";
        const d = new Date(ms);
        const loc = Qt.locale(Commons.I18n.formatLocale);
        return tracker.dayKey(ms) === tracker.dayKey(Date.now()) ? d.toLocaleTimeString(loc, "HH:mm") : d.toLocaleDateString(loc, "d MMM");
    }

    function nameField() {
        return panel.loadedContent ? panel.loadedContent.field : null;
    }

    function submit() {
        if (cursorSession()) {
            tracker.resume(cursorSession().name);
            close();
            return;
        }
        if (cursorProject()) {
            if (cursorProject().archived)
                toggleArchive(cursorProject());
            else
                newTaskIn(cursorProject().name);
            return;
        }
        if (editingRunning) {
            const f = nameField();
            tracker.setName(f ? f.text : "");  // rename; empty = unnamed
            close();
        } else {
            startNew();
        }
    }

    // Start a run named after the field, or unnamed if it's empty. A name
    // that matches a session continues it.
    function startNew() {
        const f = nameField();
        const text = f ? tracker.cleanName(f.text) : "";
        if (text !== "") {
            tracker.resume(text);  // closes the running timer, if any
        } else {
            tracker.stop();
            tracker.start(0);
        }
        close();
    }

    function resumeSession(sessionName) {
        tracker.resume(sessionName);
        close();
    }

    // The cursor runs over the session rows, then the project rows.
    function cursorSession() {
        return cursor >= 0 && cursor < tracker.sessions.length ? tracker.sessions[cursor] : null;
    }

    function cursorProject() {
        const i = cursor - tracker.sessions.length;
        return i >= 0 && i < visibleProjects.length ? visibleProjects[i] : null;
    }

    function projectNamed(n) {
        return tracker.allProjects.find(p => p.name === n) || null;
    }

    function projectTotal(n) {
        const p = projectNamed(n);
        return p ? p.totalMs + (p.active ? tracker.elapsed : 0) : 0;
    }

    function startProjectRename(project, draft) {
        pending = null;
        renaming = "";
        renameDraft = draft !== undefined ? draft : project;
        renamingProject = project;
    }

    // Renaming onto an existing project merges the two, so that asks first.
    function finishProjectRename(newName) {
        const old = renamingProject;
        const n = tracker.cleanProject(newName);
        renamingProject = "";
        if (old === "" || n === "" || n === old) {
            refocusField();
            return;
        }
        if (projectNamed(n)) {
            askConfirm({ kind: "mergeProject", name: old, target: n });
            return;
        }
        applyProjectRename(old, n);
    }

    function applyProjectRename(old, n) {
        tracker.renameProject(old, n);
        const i = visibleProjects.findIndex(p => p.name === n);
        cursor = i >= 0 ? tracker.sessions.length + i : -1;
        refocusField();
    }

    function cancelProjectRename() {
        renamingProject = "";
        refocusField();
    }

    // Archive is the only way to put a project away: nothing is deleted, and
    // starting a task in it again brings it back.
    function toggleArchive(project) {
        if (project.archived)
            tracker.unarchiveProject(project.name);
        else
            tracker.archiveProject(project.name);
        const n = tracker.sessions.length + visibleProjects.length;
        cursor = Math.min(cursor, n - 1);
        refocusField();
    }

    // Prefill the name field with "project: " so the task name comes next.
    function newTaskIn(project) {
        cursor = -1;
        newTask = true;
        const f = nameField();
        if (!f)
            return;
        f.text = project + ": ";
        f.deselect();
        f.cursorPosition = f.text.length;
        f.forceActiveFocus();
    }

    function sessionNamed(n) {
        return tracker.allSessions.find(s => s.name === n) || null;
    }

    function startRename(sessionName, draft) {
        pending = null;
        renamingProject = "";
        renameDraft = draft !== undefined ? draft : sessionName;
        renaming = sessionName;
    }

    // Renaming onto another session's name merges the two, so that asks first.
    function finishRename(newName) {
        const old = renaming;
        const n = tracker.cleanName(newName);
        renaming = "";
        if (old === "" || n === "" || n === old) {
            refocusField();
            return;
        }
        if (sessionNamed(n)) {
            askConfirm({ kind: "merge", name: old, target: n });
            return;
        }
        applyRename(old, n);
    }

    function applyRename(old, n) {
        tracker.renameSession(old, n);
        cursor = tracker.sessions.findIndex(s => s.name === n);
        refocusField();
    }

    function cancelRename() {
        renaming = "";
        refocusField();
    }

    function askDelete(sessionName) {
        renaming = "";
        askConfirm({ kind: "delete", name: sessionName });
    }

    function askConfirm(action) {
        pending = action;
        Qt.callLater(function () {
            if (panel.loadedContent)
                panel.loadedContent.confirm.forceActiveFocus();
        });
    }

    function finishConfirm(confirmed) {
        const a = pending;
        pending = null;
        if (!a)
            return;
        if (a.kind === "delete") {
            if (confirmed) {
                tracker.deleteSession(a.name);
                cursor = Math.min(cursor, tracker.sessions.length - 1);
            }
            refocusField();
        } else if (a.kind === "merge") {
            if (confirmed)
                applyRename(a.name, a.target);
            else
                startRename(a.name, a.target);  // back to editing, typed name kept
        } else if (a.kind === "mergeProject") {
            if (confirmed)
                applyProjectRename(a.name, a.target);
            else
                startProjectRename(a.name, a.target);
        }
    }

    function sessionTotal(n) {
        const s = sessionNamed(n);
        return s ? s.totalMs + (s.active ? tracker.elapsed : 0) : 0;
    }

    function confirmMessage(a) {
        if (!a)
            return "";
        if (a.kind === "delete") {
            const s = sessionNamed(a.name);
            return "Delete \u201c" + a.name + "\u201d?" + (s ? " Its total of " + hms(sessionTotal(a.name)) + " will be forgotten." : "") + (s && s.active ? " The timer keeps running, unnamed." : "");
        }
        if (a.kind === "mergeProject") {
            const from = projectNamed(a.name), to = projectNamed(a.target);
            const count = p => p ? p.count + (p.count === 1 ? " session" : " sessions") : "0 sessions";
            return "Merge project \u201c" + a.name + "\u201d (" + count(from) + ", " + hms(projectTotal(a.name)) + ") into \u201c" + a.target + "\u201d (" + count(to) + ", " + hms(projectTotal(a.target)) + ")? Tasks with the same name add up.";
        }
        return "Merge \u201c" + a.name + "\u201d (" + hms(sessionTotal(a.name)) + ") into \u201c" + a.target + "\u201d (" + hms(sessionTotal(a.target)) + ")? They become one session of " + hms(sessionTotal(a.name) + sessionTotal(a.target)) + ".";
    }

    function refocusField() {
        Qt.callLater(function () {
            const f = root.nameField();
            if (f && root.opened)
                f.forceActiveFocus();
        });
    }

    function moveCursor(dy) {
        const n = tracker.sessions.length + visibleProjects.length;
        cursor = Math.max(-1, Math.min(n - 1, cursor + dy));
    }

    onOpenedChanged: if (opened) {
        cursor = -1;
        newTask = false;
        renaming = "";
        renamingProject = "";
        pending = null;
        Qt.callLater(function () {
            const f = root.nameField();
            if (!f)
                return;
            f.text = tracker.name;
            f.selectAll();
            f.forceActiveFocus();
        });
    }

    Tracker {
        id: tracker
        idleMinutes: root.numSetting("idleMinutes", 5)
        forgetMinutes: root.numSetting("forgetMinutes", 10)
        remindMinutes: root.numSetting("remindMinutes", 30)
    }

    WidgetButton {
        id: button
        anchors.fill: parent
        bar: root.bar
        text: tracker.running ? root.icon + " " + root.hms(tracker.elapsed) + (tracker.awaitingAnswer ? " ?" : "") : root.icon
        tooltipText: (tracker.name !== "" ? tracker.name + " · " : "") + (tracker.running ? "Since " + Qt.formatTime(new Date(tracker.now - tracker.elapsed), "HH:mm") + " · " : "") + "Today " + root.hm(tracker.todayMs)
        // Clicks only open and close the popup; starting and stopping
        // happen there, so the timer never changes by a stray click.
        onPressed: function (buttonCode) {
            if (buttonCode === Qt.LeftButton || buttonCode === Qt.RightButton)
                root.toggle();
        }
    }

    KeyboardPanel {
        id: panel
        anchorItem: button
        owner: root
        bar: root.bar
        open: root.opened
        focusTarget: panel.loadedContent ? panel.loadedContent.field : null
        contentWidth: panel.fittedContentWidth(Style.space(320))
        contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(520))

        content: FocusScope {
            id: body
            property alias field: field
            property alias confirm: confirm
            property alias listFlick: listFlick
            property alias rows: rows
            anchors.fill: parent
            implicitHeight: column.implicitHeight

            ColumnLayout {
                id: column
                anchors.fill: parent
                spacing: Style.space(10)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(8)

                    PanelSectionHeader {
                        Layout.fillWidth: true
                        text: root.newTask ? "New task" : tracker.running ? "Current session" : "New session"
                        foreground: root.foreground
                        fontFamily: root.fontFamily
                    }

                    // Today's total, the running run included; ticks live.
                    PlainLabel {
                        text: "Today " + root.hms(tracker.todayMs)
                        color: root.dim
                        font.pixelSize: Style.font.caption
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(6)

                    TextField {
                        id: field
                        Layout.fillWidth: true
                        focus: true
                        maximumLength: 80
                        placeholderText: root.editingRunning ? "Name this session" : "project: task, or any name"
                        foreground: root.foreground
                        font.family: root.fontFamily
                        onTextEdited: root.cursor = -1

                        Keys.onPressed: function (event) {
                            if (event.key === Qt.Key_Escape) {
                                root.close();
                            } else if (event.key === Qt.Key_Down) {
                                root.moveCursor(1);
                            } else if (event.key === Qt.Key_Up) {
                                root.moveCursor(-1);
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                root.submit();
                            } else if (event.key === Qt.Key_F2 && root.cursorSession()) {
                                root.startRename(root.cursorSession().name);
                            } else if (event.key === Qt.Key_Delete && root.cursorSession()) {
                                root.askDelete(root.cursorSession().name);
                            } else if (event.key === Qt.Key_F2 && root.cursorProject()) {
                                root.startProjectRename(root.cursorProject().name);
                            } else if (event.key === Qt.Key_Delete && root.cursorProject()) {
                                root.toggleArchive(root.cursorProject());
                            } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                                root.switchPanel(event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) ? -1 : 1);
                            } else {
                                return;
                            }
                            event.accepted = true;
                        }
                    }

                    RowAction {
                        iconText: root.editingRunning ? root.stopIcon : root.playIcon
                        tooltipText: root.editingRunning ? "Stop" : tracker.running ? "Start (stops the current timer)" : "Start"
                        bordered: true
                        horizontalPadding: Style.space(8)
                        verticalPadding: Style.space(6)
                        onClicked: root.editingRunning ? tracker.stop() : root.startNew()
                    }
                }

                PlainLabel {
                    Layout.fillWidth: true
                    // One short line, so moving over the rows never reflows the popup.
                    text: root.cursorProject() ? (root.cursorProject().archived ? "Enter unarchives" : "Enter starts a task") : root.cursor >= 0 ? "Enter resumes" : root.editingRunning ? "Enter renames the running session" : root.newTask && tracker.running ? "Enter starts it · stops the current timer" : "Enter starts · leave empty for unnamed"
                    color: root.dim
                    font.pixelSize: Style.font.bodySmall
                }

                PanelSeparator {
                    Layout.fillWidth: true
                    foreground: root.foreground
                }

                PanelSectionHeader {
                    text: "Sessions"
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                }

                PlainLabel {
                    visible: tracker.sessions.length === 0
                    Layout.fillWidth: true
                    text: "No named sessions yet"
                    color: root.dim
                    horizontalAlignment: Text.AlignHCenter
                }

                Flickable {
                    id: listFlick
                    visible: tracker.sessions.length > 0 || tracker.allProjects.length > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: rows.implicitHeight
                    contentWidth: width
                    contentHeight: rows.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentHeight > height
                    QQC.ScrollBar.vertical: QQC.ScrollBar {
                        policy: QQC.ScrollBar.AsNeeded
                    }

                    Column {
                        id: rows
                        width: listFlick.width
                        spacing: Style.space(2)

                        Repeater {
                            model: tracker.sessions

                            SessionRow {
                                required property var modelData
                                required property int index
                                width: rows.width
                                session: modelData
                                rowIndex: index
                            }
                        }

                        Item {
                            visible: tracker.allProjects.length > 0
                            width: rows.width
                            height: Style.space(10)
                        }

                        PanelSeparator {
                            visible: tracker.allProjects.length > 0
                            foreground: root.foreground
                        }

                        Item {
                            visible: tracker.allProjects.length > 0
                            width: rows.width
                            height: Style.space(8)
                        }

                        PanelSectionHeader {
                            visible: tracker.allProjects.length > 0
                            width: rows.width
                            text: "Projects"
                            foreground: root.foreground
                            fontFamily: root.fontFamily
                        }

                        Item {
                            visible: tracker.allProjects.length > 0
                            width: rows.width
                            height: Style.space(6)
                        }

                        Repeater {
                            model: root.visibleProjects

                            ProjectRow {
                                required property var modelData
                                required property int index
                                width: rows.width
                                project: modelData
                                rowIndex: tracker.sessions.length + index
                            }
                        }

                        PlainLabel {
                            visible: tracker.projects.length === 0 && tracker.archivedProjects.length > 0 && !root.showArchived
                            width: rows.width
                            topPadding: Style.space(4)
                            text: "All projects are archived"
                            color: root.dim
                            horizontalAlignment: Text.AlignHCenter
                        }

                        // Archived projects stay out of the way until asked for.
                        PlainLabel {
                            visible: tracker.archivedProjects.length > 0
                            width: rows.width
                            topPadding: Style.space(6)
                            leftPadding: Style.space(8)
                            text: (root.showArchived ? "Hide archived" : "Show archived") + " (" + tracker.archivedProjects.length + ")"
                            color: archivedToggle.containsMouse ? root.foreground : root.dim
                            font.pixelSize: Style.font.bodySmall

                            MouseArea {
                                id: archivedToggle
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.showArchived = !root.showArchived;
                                    root.cursor = Math.min(root.cursor, tracker.sessions.length + root.visibleProjects.length - 1);
                                }
                            }
                        }
                    }
                }
            }

            ConfirmDialog {
                id: confirm
                anchors.fill: parent
                z: 10
                opened: root.pending !== null
                selectedIndex: 0  // Cancel is the default
                onOpenedChanged: if (opened) selectedIndex = 0
                message: root.confirmMessage(root.pending)
                confirmText: root.pending && root.pending.kind !== "delete" ? "Merge" : "Delete"
                foreground: root.foreground
                fontFamily: root.fontFamily
                onCanceled: root.finishConfirm(false)
                onConfirmed: root.finishConfirm(true)
                Keys.onPressed: function (event) {
                    event.accepted = confirm.handleKey(event);
                }
            }
        }
    }

    // Keep the keyboard cursor's row in view.
    onCursorChanged: Qt.callLater(function () {
        const c = panel.loadedContent;
        if (!c || root.cursor < 0)
            return;
        const flick = c.listFlick;
        const kids = c.rows.children;
        let row = null;
        for (let i = 0; i < kids.length && !row; i++)
            if (kids[i].rowIndex === root.cursor)
                row = kids[i];
        if (!row)
            return;
        if (row.y < flick.contentY)
            flick.contentY = row.y;
        else if (row.y + row.height > flick.contentY + flick.height)
            flick.contentY = row.y + row.height - flick.height;
    })

    component PlainLabel: Text {
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
    }

    component RowAction: Button {
        foreground: root.foreground
        fontFamily: root.fontFamily
        iconSize: Style.font.body
        horizontalPadding: Style.space(4)
        verticalPadding: Style.space(2)
    }

    component ProjectRow: CursorSurface {
        id: prow
        property var project: ({})
        property int rowIndex: 0
        readonly property real total: project.totalMs + (project.active ? tracker.elapsed : 0)
        readonly property bool editing: root.renamingProject !== "" && root.renamingProject === project.name
        readonly property bool showActions: (root.cursor === rowIndex || phover.containsMouse) && !editing

        hasCursor: root.cursor === rowIndex && !editing
        current: project.active
        foreground: root.foreground
        implicitHeight: prowLayout.implicitHeight + Style.space(12)

        onEditingChanged: if (editing) {
            projectField.text = root.renameDraft;
            projectField.selectAll();
            projectField.forceActiveFocus();
        }

        MouseArea {
            id: phover
            anchors.fill: parent
            hoverEnabled: true
            enabled: !prow.editing
            onEntered: root.cursor = prow.rowIndex
        }

        RowLayout {
            id: prowLayout
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(8)
            spacing: Style.space(8)

            RowAction {
                iconText: prow.project.archived ? root.archiveIcon : root.plusIcon
                tooltipText: prow.project.archived ? "Archived" : "New task in this project"
                enabled: !prow.project.archived
                opacity: prow.project.archived ? 0.5 : 1
                onClicked: root.newTaskIn(prow.project.name)
            }

            PlainLabel {
                visible: !prow.editing
                Layout.fillWidth: true
                text: prow.project.name
                color: prow.project.archived ? root.dim : root.foreground
            }

            TextField {
                id: projectField
                visible: prow.editing
                Layout.fillWidth: true
                maximumLength: 80
                verticalPadding: Style.space(3)
                foreground: root.foreground
                font.family: root.fontFamily
                onActiveFocusChanged: if (!activeFocus && prow.editing) root.cancelProjectRename()
                Keys.onPressed: function (event) {
                    if (event.key === Qt.Key_Escape) {
                        root.cancelProjectRename();
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (tracker.cleanProject(text) === "")
                            return;
                        root.finishProjectRename(text);
                    } else {
                        return;
                    }
                    event.accepted = true;
                }
            }

            PlainLabel {
                visible: !prow.showActions && !prow.editing
                text: prow.project.active ? "running" : prow.project.count + (prow.project.count === 1 ? " session" : " sessions")
                color: root.dim
                font.pixelSize: Style.font.bodySmall
            }

            RowAction {
                visible: prow.showActions
                iconText: root.pencilIcon
                tooltipText: "Rename project (F2)"
                onClicked: root.startProjectRename(prow.project.name)
            }

            RowAction {
                visible: prow.showActions
                iconText: prow.project.archived ? root.unarchiveIcon : root.archiveIcon
                tooltipText: prow.project.archived ? "Unarchive (Del)" : "Archive (Del)"
                onClicked: root.toggleArchive(prow.project)
            }

            PlainLabel {
                text: root.hms(prow.total)
                color: prow.project.archived ? root.dim : root.foreground
            }
        }
    }

    component SessionRow: CursorSurface {
        id: row
        property var session: ({})
        property int rowIndex: 0
        readonly property real total: session.totalMs + (session.active ? tracker.elapsed : 0)

        readonly property bool editing: root.renaming !== "" && root.renaming === session.name
        readonly property bool showActions: (root.cursor === rowIndex || hover.containsMouse) && !editing

        hasCursor: root.cursor === rowIndex && !editing
        current: session.active
        foreground: root.foreground
        implicitHeight: rowLayout.implicitHeight + Style.space(12)

        onEditingChanged: if (editing) {
            renameField.text = root.renameDraft;
            renameField.selectAll();
            renameField.forceActiveFocus();
        }

        MouseArea {
            id: hover
            anchors.fill: parent
            hoverEnabled: true
            enabled: !row.editing
            onEntered: root.cursor = row.rowIndex
        }

        RowLayout {
            id: rowLayout
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(8)
            spacing: Style.space(8)

            RowAction {
                iconText: row.session.active ? root.stopIcon : root.playIcon
                tooltipText: row.session.active ? "Stop" : "Resume"
                onClicked: row.session.active ? tracker.stop() : root.resumeSession(row.session.name)
            }

            PlainLabel {
                visible: !row.editing
                Layout.fillWidth: true
                text: row.session.name
            }

            TextField {
                id: renameField
                visible: row.editing
                Layout.fillWidth: true
                maximumLength: 80
                verticalPadding: Style.space(3)
                foreground: root.foreground
                font.family: root.fontFamily
                onActiveFocusChanged: if (!activeFocus && row.editing) root.cancelRename()
                Keys.onPressed: function (event) {
                    if (event.key === Qt.Key_Escape) {
                        root.cancelRename();
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (tracker.cleanName(text) === "")
                            return;
                        root.finishRename(text);
                    } else {
                        return;
                    }
                    event.accepted = true;
                }
            }

            PlainLabel {
                visible: !row.showActions && !row.editing
                text: row.session.active ? "running" : root.lastUsed(row.session.lastMs)
                color: root.dim
                font.pixelSize: Style.font.bodySmall
            }

            RowAction {
                visible: row.showActions
                iconText: String.fromCodePoint(0xF03EB)  // nf-md-pencil
                tooltipText: "Rename (F2)"
                onClicked: root.startRename(row.session.name)
            }

            RowAction {
                visible: row.showActions
                iconText: String.fromCodePoint(0xF01B4)  // nf-md-delete
                tooltipText: "Delete (Del)"
                onClicked: root.askDelete(row.session.name)
            }

            PlainLabel {
                text: root.hms(row.total)
            }
        }
    }
}
