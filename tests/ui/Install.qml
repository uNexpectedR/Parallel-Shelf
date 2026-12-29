import QtQuick 2.15
import "../../src/qml"

// One person's Basecamp with Parallel Shelf open in it.
Item {
    id: install

    property var network
    property alias basecamp: logos
    property alias shelf: shelf
    property alias nodeMadeByAnother: logos.nodeMadeByAnother   // (the app asks for its node as soon as it is there)
    property alias nodeEnr: logos.nodeEnr

    property var privacy: false     // the privacy switch; undefined: as the app comes, or as it was left

    width: 960
    height: 680

    Component.onCompleted: if (privacy !== undefined) shelf.library.setPrivacy(privacy)

    // Basecamp puts its bridge in scope under the name `logos`.
    FakeBasecamp {
        id: logos
        network: install.network
        app: shelf
    }

    Main {
        id: shelf
        logosHost: logos
        startInRoom: false
    }
}
