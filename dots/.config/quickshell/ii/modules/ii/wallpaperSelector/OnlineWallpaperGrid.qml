import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io

Item {
    id: root

    property string provider: "wallhaven"
    property string resolution: "1080p"
    property string colorGroup: ""
    property int columns: 4
    property bool compact: false
    property real previewCellAspectRatio: 4 / 3
    property var hoveredItem: null
    property string downloadingId: ""

    signal wallpaperSelected(string path)
    signal updateThumbnailsRequested()

    readonly property bool unsplashMissingKey:
        root.provider === "unsplash" && !OnlineWallpapers.hasUnsplashKey

    readonly property bool pexelsMissingKey:
        root.provider === "pexels" && !OnlineWallpapers.hasPexelsKey

    readonly property bool missingKey: root.unsplashMissingKey || root.pexelsMissingKey

    onProviderChanged: { root.hoveredItem = null; _syncAndFetch() }
    onResolutionChanged: _syncAndFetch()
    onColorGroupChanged: { if (root.provider === "naive" || root.provider === "blapples") _syncAndFetch() }

    function _syncAndFetch() {
        if (root.missingKey) return
        OnlineWallpapers.provider = root.provider
        OnlineWallpapers.resolution = root.resolution
        OnlineWallpapers.colorGroup = root.colorGroup
        OnlineWallpapers.fetch()
    }

    function moveSelection(delta) {
        if (wallpaperModel.count === 0) return
        grid.currentIndex = Math.max(0, Math.min(wallpaperModel.count - 1, grid.currentIndex + delta))
        grid.positionViewAtIndex(grid.currentIndex, GridView.Contain)
    }

    function downloadItem(item, apply) {
        if (!item || downloadProc.running) return
        const fullPath = OnlineWallpapers.localPathForItem(item)
        if (!fullPath) return
        root.downloadingId = String(item.id ?? "")
        downloadProc.filePath = fullPath
        downloadProc.applyAfter = apply
        downloadProc.command = ["bash", "-c",
            `mkdir -p '${OnlineWallpapers.downloadDir}' && curl -L --silent '${item.full}' -o '${fullPath}'`
        ]
        downloadProc.running = true
    }

    function activateCurrent() {
        if (grid.currentIndex < 0 || grid.currentIndex >= wallpaperModel.count) return
        const item = wallpaperModel.get(grid.currentIndex)
        root.downloadItem(item, true)
    }

    Component.onCompleted: _syncAndFetch()

    ListModel { id: wallpaperModel }

    Connections {
        target: OnlineWallpapers
        function onFetched() {
            if (!OnlineWallpapers.appending) {
                wallpaperModel.clear()
                root.hoveredItem = null
            }
            const startIndex = wallpaperModel.count
            for (const item of OnlineWallpapers.results.slice(startIndex)) {
                wallpaperModel.append(item)
            }
        }
        function onFetchError(message) {
            console.log("[OnlineWallpaperGrid] Error:", message)
        }
    }

    Process {
        id: downloadProc
        property string filePath: ""
        property bool applyAfter: false

        onExited: (exitCode) => {
            root.downloadingId = ""
            if (exitCode === 0) {
                if (applyAfter) root.wallpaperSelected(filePath)
                Wallpapers.setDirectory(Wallpapers.effectiveDirectory)
                Qt.callLater(() => root.updateThumbnailsRequested())
                Quickshell.execDetached(["notify-send",
                    applyAfter ? Translation.tr("Wallpaper applied") : Translation.tr("Download complete"),
                    filePath, "-a", "Shell"
                ])
            } else {
                Quickshell.execDetached(["notify-send",
                    Translation.tr("Download failed"), filePath, "-a", "Shell"
                ])
            }
        }
    }

    Item {
        anchors.fill: parent
        visible: root.missingKey

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 12

            MaterialSymbol {
                Layout.alignment: Qt.AlignHCenter
                text: "key_off"
                iconSize: 44
                color: Appearance.colors.colOnLayer1
            }
            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: root.unsplashMissingKey ? Translation.tr("Unsplash API key not set") : Translation.tr("Pexels API key not set")
                font.pixelSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnLayer1
            }
        }
    }

    StyledIndeterminateProgressBar {
        visible: OnlineWallpapers.loading
        anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: 4; rightMargin: 4 }
        z: 10
    }

    Item {
        anchors.fill: parent
        visible: wallpaperModel.count === 0 && !OnlineWallpapers.loading && !root.missingKey

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 12

            MaterialSymbol {
                Layout.alignment: Qt.AlignHCenter
                text: "cloud_off"
                iconSize: 44
                color: Appearance.colors.colSubtext
            }
            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: Translation.tr("No wallpapers loaded")
                font.pixelSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colSubtext
            }
            RippleButton {
                Layout.alignment: Qt.AlignHCenter
                implicitHeight: 34
                implicitWidth: 100
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colPrimary
                colBackgroundHover: Appearance.colors.colPrimaryHover
                onClicked: OnlineWallpapers.fetch()
                StyledText {
                    anchors.centerIn: parent
                    text: Translation.tr("Retry")
                    color: Appearance.colors.colOnPrimary
                    font.weight: Font.Medium
                }
            }
        }
    }

    GridView {
        id: grid
        anchors.fill: parent
        visible: !root.missingKey && wallpaperModel.count > 0

        flow: GridView.FlowLeftToRight
        cellWidth: width / root.columns
        cellHeight: cellWidth / root.previewCellAspectRatio
        interactive: true
        clip: true
        keyNavigationWraps: true
        boundsBehavior: Flickable.StopAtBounds
        bottomMargin: 16

        ScrollBar.vertical: StyledScrollBar {}
        TouchpadScrollHandler { flickable: grid }

        model: wallpaperModel
        currentIndex: -1

        onContentYChanged: {
            if (!OnlineWallpapers.loading
                && OnlineWallpapers.page < OnlineWallpapers.totalPages
                && contentY + height >= contentHeight - cellHeight * 1.5) {
                OnlineWallpapers.nextPage()
            }
        }

        delegate: Item {
            id: cellItem
            required property var model
            required property int index

            width: grid.cellWidth
            height: grid.cellHeight

            readonly property bool isCurrent: index === grid.currentIndex
            readonly property bool isHovered: cardMouse.containsMouse || downloadBtn.hovered || applyBtn.hovered
            readonly property bool isInstalled: OnlineWallpapers.isInstalled(model)
            readonly property bool isDownloading: root.downloadingId === String(model.id ?? "")

            Rectangle {
                id: card
                anchors.fill: parent
                anchors.margins: 6
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer2
                clip: true
                border.width: cellItem.isCurrent ? 2 : 0
                border.color: Appearance.colors.colPrimary

                Image {
                    id: thumbImg
                    anchors.fill: parent
                    source: model.thumb
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                    smooth: true
                    scale: cellItem.isHovered ? 1.04 : 1.0
                    Behavior on scale {
                        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    visible: thumbImg.status === Image.Loading
                    color: Appearance.colors.colLayer2
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "image"
                        iconSize: 28
                        color: Appearance.colors.colSubtext
                    }
                }

                // Installed badge (top-left)
                Rectangle {
                    visible: cellItem.isInstalled
                    anchors { top: parent.top; left: parent.left; margins: 8 }
                    implicitWidth: installedRow.implicitWidth + 12
                    implicitHeight: 22
                    radius: Appearance.rounding.full
                    color: Appearance.colors.colPrimaryContainer

                    RowLayout {
                        id: installedRow
                        anchors.centerIn: parent
                        spacing: 4
                        MaterialSymbol {
                            text: "check_circle"
                            iconSize: 13
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                        StyledText {
                            text: Translation.tr("Installed")
                            font.pixelSize: Appearance.font.pixelSize.smaller - 1
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                    }
                }

                // Resolution badge (top-right)
                Rectangle {
                    visible: (model.width ?? 0) > 0 && (model.height ?? 0) > 0
                    anchors { top: parent.top; right: parent.right; margins: 8 }
                    implicitWidth: resText.implicitWidth + 10
                    implicitHeight: 20
                    radius: Appearance.rounding.full
                    color: Qt.rgba(0, 0, 0, 0.58)

                    StyledText {
                        id: resText
                        anchors.centerIn: parent
                        text: `${model.width}×${model.height}`
                        font.pixelSize: Appearance.font.pixelSize.smaller - 2
                        color: "#ffffff"
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    visible: cellItem.isDownloading
                    color: Qt.rgba(0, 0, 0, 0.55)
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "downloading"
                        iconSize: 32
                        color: "#ffffff"
                    }
                }

                MouseArea {
                    id: cardMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.hoveredItem = model
                    onClicked: {
                        grid.currentIndex = cellItem.index
                        root.downloadItem(model, true)
                    }
                }

                // Smooth bottom gradient overlay with Download & Apply pill buttons
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 54
                    opacity: (cellItem.isHovered || cellItem.isCurrent) ? 1.0 : 0.0
                    visible: opacity > 0.01
                    Behavior on opacity {
                        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                    }
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 0.45; color: Qt.rgba(0, 0, 0, 0.55) }
                        GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.85) }
                    }

                    RowLayout {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 8 }
                        spacing: 6

                        Item { Layout.fillWidth: true }

                        RippleButton {
                            id: downloadBtn
                            implicitWidth: dlRow.implicitWidth + 14
                            implicitHeight: 26
                            buttonRadius: Appearance.rounding.full
                            colBackground: Qt.rgba(1, 1, 1, 0.16)
                            colBackgroundHover: Qt.rgba(1, 1, 1, 0.28)
                            onClicked: root.downloadItem(model, false)

                            RowLayout {
                                id: dlRow
                                anchors.centerIn: parent
                                spacing: 4
                                MaterialSymbol { text: "download"; iconSize: 14; color: "#ffffff" }
                                StyledText {
                                    text: Translation.tr("Save")
                                    font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                    font.weight: Font.Medium
                                    color: "#ffffff"
                                }
                            }
                            StyledToolTip { text: Translation.tr("Download to ~/Pictures/Wallpapers") }
                        }

                        RippleButton {
                            id: applyBtn
                            implicitWidth: apRow.implicitWidth + 14
                            implicitHeight: 26
                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colPrimary
                            colBackgroundHover: Appearance.colors.colPrimaryHover
                            onClicked: root.downloadItem(model, true)

                            RowLayout {
                                id: apRow
                                anchors.centerIn: parent
                                spacing: 4
                                MaterialSymbol { text: "wallpaper"; iconSize: 14; color: Appearance.colors.colOnPrimary }
                                StyledText {
                                    text: Translation.tr("Apply")
                                    font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnPrimary
                                }
                            }
                            StyledToolTip { text: Translation.tr("Install & Apply wallpaper") }
                        }
                    }
                }
            }
        }
    }
}
