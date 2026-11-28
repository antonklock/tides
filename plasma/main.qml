// Plasma wallpaper wrapper for a tides scene, so the Plasma Login Manager
// greeter (or a Plasma desktop) can show it. `tides plasma <scene>` copies this
// next to the scene's Scene.qml and compiled shader, and writes metadata.json.

import QtQuick
import org.kde.plasma.plasmoid

WallpaperItem {
    id: root

    Rectangle {
        anchors.fill: parent
        color: "black"
    }

    Scene {
        anchors.fill: parent
        Component.onCompleted: roll()

        NumberAnimation on time {
            from: 0; to: 100000; duration: 100000000; loops: Animation.Infinite
        }
        NumberAnimation on intro {
            from: 0; to: 1; duration: 2200; easing.type: Easing.OutCubic
        }
    }
}
