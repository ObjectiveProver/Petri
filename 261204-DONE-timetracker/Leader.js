// Leader.js — picks one Tracker to watch idle and post notifications.
//
// The bar draws a widget, and so a Tracker, on every monitor. As a library
// script this file is loaded once per shell, so every Tracker sees the same
// `owner`: the first to claim it leads until it is destroyed, then the next
// one to claim takes over.
.pragma library

var owner = null;

function claim(tracker) {
    if (owner === null)
        owner = tracker;
    return owner === tracker;
}

function release(tracker) {
    if (owner === tracker)
        owner = null;
}
