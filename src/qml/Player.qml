import QtQuick 2.15

// In-app audio playback is unavailable on Basecamp 0.4.1 (outside the QML
// module allowlist in AllowedQtModules.h). This stub is never loaded;
// audiobook cards offer Download instead.
Item {
    id: box
    readonly property bool playing: false
    readonly property int position: 0
    readonly property int duration: 0

    signal failed(string why)

    function load(url) {
        failed("Audio playback is not available in this Basecamp.")
    }

    function toggle() {}
    function seek(ms) {}
    function stop() {}
}
