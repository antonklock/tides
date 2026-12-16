// Drives a scene's time, in seconds.
//
// Real time, not a NumberAnimation's: that can step by one screen refresh
// per frame however long the frame took, so a scene ran faster or slower as
// it got lighter or heavier to draw. A frame's length jitters a little, so
// steps are evened out, staying on real time on average; a real change (a
// frame missed, a new frame rate) is followed at once. A long stop (the
// screen was off) is skipped.

import QtQuick

FrameAnimation {
    property var target: null  // the scene
    property real step: 0      // a frame's length, evened out
    property real owed: 0      // real time not shown yet

    onTriggered: {
        if (!target) return;
        const dt = Math.min(frameTime, 0.1);
        owed += dt;
        step = Math.abs(dt - step) > 0.35 * step ? dt : step + 0.1 * (dt - step);
        const go = Math.max(0, step + 0.1 * (owed - step));
        owed -= go;
        target.time += go;
    }
}
