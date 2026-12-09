import QtQuick 2.15

// Core already rasterized the page. This is only Image of page-<cid>-N.png
// in this QML document's dir (relative filename, never file://, never data:).
// Do not import Qt PDF. pathFor is this document's resolved PNG path so
// core can QFile-write next to Image, not a QML XHR PUT.
Item {
    id: view
    anchors.fill: parent
    implicitWidth: parent && parent.width > 0 ? parent.width : 640
    implicitHeight: parent && parent.height > 0 ? parent.height : 520

    property string source: ""
    property string failText: ""
    property int page: 0
    property int pageCount: 0
    property string pngUrl: source
    property alias status: pageImage.status
    property int documentStatus: pageImage.status === Image.Ready ? 2
                                 : (pageImage.status === Image.Error ? 4 : 1)
    property int currentPage: page
    property real pageWidth: width
    property real pageHeight: height
    property alias paintedWidth: pageImage.paintedWidth
    property alias paintedHeight: pageImage.paintedHeight

    signal pageReady()

    function pathFor(name) {
        name = String(name || "")
        if (!name || name.indexOf("/") >= 0 || name.indexOf(":") >= 0
                || name.indexOf("..") >= 0 || name.indexOf("file") === 0
                || name.indexOf("data") === 0)
            return ""
        var u = String(Qt.resolvedUrl(name) || "")
        if (u.indexOf("file:") === 0) {
            u = u.replace(/^file:\/\//i, "")
            if (u.indexOf("localhost/") === 0)
                u = u.substring("localhost".length)
            try { u = decodeURIComponent(u) } catch (e) {}
        }
        if (u.charAt(0) === "/" && u.indexOf(".png") > 0 && u.indexOf(":") < 0)
            return u
        return ""
    }

    Rectangle {
        anchors.fill: parent
        color: "#f4f1ea"
        visible: pageCount > 0 && pageImage.status !== Image.Ready
        Text {
            objectName: "pdfFallbackText"
            anchors.centerIn: parent
            color: "#5c5346"
            font.pixelSize: 14
            text: view.failText.indexOf("Could not draw") === 0
                  ? view.failText
                  : (view.loadExhausted
                     ? "Could not draw this page."
                     : ("Rendering page " + (view.page + 1) + "…"))
        }
    }

    property int loadTries: 0
    // 200 ms a try: 150 tries = 30 s, longer than one core render (12 s IPC
    // timeout + copy). 25 (5 s) gave up while page 2 was still being drawn.
    property int maxLoadTries: 150
    property bool loadExhausted: false
    property string imageSource: ""
    onFailTextChanged: {
        if (view.failText.indexOf("Could not draw") === 0)
            loadRetry.stop()
    }
    onSourceChanged: {
        loadRetry.stop()
        view.loadTries = 0
        view.loadExhausted = false
        view.imageSource = view.source
        if (pageImage.status === Image.Ready) {
            if (view.failText.indexOf("Could not draw") === 0)
                view.failText = ""
            view.pageReady()
            return
        }
        if (view.source && view.source.indexOf("page-") === 0
                && pageImage.status !== Image.Ready
                && view.failText.indexOf("Could not draw") !== 0)
            loadRetry.restart()
    }

    Timer {
        id: loadRetry
        objectName: "loadRetryTimer"
        interval: 200
        repeat: true
        running: false
        onTriggered: {
            if (pageImage.status === Image.Ready) {
                stop()
                return
            }
            if (!view.source || view.source.indexOf("page-") !== 0) {
                stop()
                return
            }
            if (view.failText.indexOf("Could not draw") === 0) {
                stop()
                return
            }
            if (view.loadTries >= view.maxLoadTries) {
                stop()
                view.loadExhausted = true
                if (!view.failText)
                    view.failText = "Could not draw this page."
                return
            }
            view.loadTries++
            var name = view.source
            var dest = view.pathFor(name)
            console.log("parallel-shelf: dest skip core " + dest + " rel=" + name)
            view.imageSource = ""
            Qt.callLater(function () {
                if (view.source === name && !view.loadExhausted
                        && pageImage.status !== Image.Ready)
                    view.imageSource = name
            })
        }
    }

    Image {
        id: pageImage
        objectName: "pdfImage"
        anchors.fill: parent
        fillMode: Image.PreserveAspectFit
        asynchronous: false
        cache: false
        source: view.imageSource
        visible: status === Image.Ready
        onStatusChanged: {
            console.log("parallel-shelf: Image.source=" + view.imageSource
                        + " status=" + status + " dest=" + view.pathFor(view.imageSource))
            if (status === Image.Ready) {
                loadRetry.stop()
                view.loadExhausted = false
                if (view.failText.indexOf("Could not draw") === 0)
                    view.failText = ""
                view.pageReady()
                return
            }
            if (status === Image.Error
                    && view.source
                    && view.source.indexOf("image://sandbox-media/") === 0) {
                loadRetry.stop()
                view.loadExhausted = true
                if (!view.failText)
                    view.failText = "Could not draw this page."
                return
            }
            if (!view.source || view.source.indexOf("page-") !== 0) return
            if (view.failText.indexOf("Could not draw") === 0) {
                loadRetry.stop()
                return
            }
            if (view.loadTries >= view.maxLoadTries || view.loadExhausted) {
                loadRetry.stop()
                view.loadExhausted = true
                if (!view.failText)
                    view.failText = "Could not draw this page."
                return
            }
            if (!loadRetry.running)
                loadRetry.restart()
        }
    }
}
