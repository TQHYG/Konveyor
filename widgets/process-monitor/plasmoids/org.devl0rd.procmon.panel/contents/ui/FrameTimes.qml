import QtQuick
import org.kde.plasma.workspace.dbus as DBus
import "lib/Ring.js" as Ring

Item {
    id: frameTimes

    required property bool active
    property bool includeFocus: true
    required property int focusPid
    required property int focusFramePid
    required property var overlayPids
    required property var overlayProcByPid
    property var frametimeRings: ({})
    property int frametimeGeneration: 0

    readonly property var watchPids: {
        if (!active)
            return []
        const seen = {}
        const result = []
        function add(pid) {
            pid = Number(pid) || 0
            if (pid > 0 && seen[pid] !== true) {
                seen[pid] = true
                result.push(pid)
            }
        }
        if (includeFocus) {
            add(focusPid)
            add(focusFramePid)
        }
        for (const pid of overlayPids) {
            add(pid)
            const proc = overlayProcByPid[pid]
            if (proc)
                add(proc.framePid)
        }
        return result.sort((a, b) => a - b)
    }
    readonly property string watchKey: watchPids.join(",")
    onWatchKeyChanged: sync()

    function sync() {
        const message = {
            service: "org.devl0rd.ProcessMonitor.FrameTelemetry",
            path: "/FrameTelemetry",
            iface: "org.devl0rd.ProcessMonitor.FrameTelemetry",
            member: "Watch",
            arguments: [JSON.stringify(watchPids)]
        }
        DBus.SessionBus.asyncCall(message)
        const keep = {}
        for (const pid of watchPids)
            if (frametimeRings[pid]) keep[pid] = frametimeRings[pid]
        frametimeRings = keep
    }

    function pushFrametime(pid, frametime) {
        if (pid <= 0 || frametime <= 0 || frametime > 2000)
            return false
        let ring = frametimeRings[pid]
        if (!ring) {
            ring = Ring.make(240)
            frametimeRings[pid] = ring
        }
        Ring.push(ring, frametime)
        return true
    }

    function recordFrametime(pid, frametime) {
        if (pushFrametime(pid, frametime))
            frametimeGeneration++
    }

    function frametimesFor(pid) {
        frametimeGeneration
        const ring = frametimeRings[pid]
        return ring ? Ring.values(ring) : []
    }

    DBus.SignalWatcher {
        enabled: frameTimes.active
        busType: DBus.BusType.Session
        service: "org.devl0rd.ProcessMonitor.FrameTelemetry"
        path: "/FrameTelemetry"
        iface: "org.devl0rd.ProcessMonitor.FrameTelemetry"

        function dbusFrameBatch(batch) {
            let changed = false
            for (const entry of JSON.parse(String(batch))) {
                const pid = Number(entry.pid)
                for (const frame of entry.frames) {
                    if (frameTimes.pushFrametime(pid, Number(frame[1])))
                        changed = true
                }
            }
            if (changed)
                frameTimes.frametimeGeneration++
        }
    }
}
