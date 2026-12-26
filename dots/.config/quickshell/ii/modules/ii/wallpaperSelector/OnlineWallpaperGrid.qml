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

    // Missing API key state
    Item {
        anchors.fill: parent
        visible: root.missingKey

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 14

            MaterialSymbol {
                Layout.alignment: Qt.AlignHCenter
                text: "key_off"
                iconSize: 48
                color: Appearance.colors.colOnLayer1
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                horizontalAlignment: Text.AlignHCenter
                text: root.unsplashMissingKey
                    ? Translation.tr("Unsplash API key not set")
                    : Translation.tr("Pexels API key not set")
                font.pixelSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnLayer1
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                horizontalAlignment: Text.AlignHCenter
                text: root.unsplashMissingKey
                    ? Translation.tr("Add apiKeys.unsplash in KeyringStorage or get a free key at unsplash.com/developers")
                    : Translation.tr("Add apiKeys.pexels in KeyringStorage or get a free key at pexels.com/api")
                color: Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.small
            }
        }
    }

    // Loading bar
    StyledIndeterminateProgressBar {
        visible: OnlineWallpapers.loading
        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
            leftMargin: 4
            rightMargin: 4
        }
        z: 10
    }

    // Empty / Error state
    Item {
        anchors.fill: parent
        visible: wallpaperModel.count === 0 && !OnlineWallpapers.loading && !root.missingKey

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 12

            MaterialSymbol {
                Layout.alignment: Qt.AlignHCenter
                text: "cloud_off"
                iconSize: 48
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
                implicitHeight: 36
                implicitWidth: 110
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

        flow: root.compact ? GridView.FlowTopToBottom : GridView.FlowLeftToRight
        cellWidth: root.compact ? Math.round(height * root.previewCellAspectRatio) : width / root.columns
        cellHeight: root.compact ? height : cellWidth / root.previewCellAspectRatio
        interactive: true
        clip: true
        keyNavigationWraps: true
        boundsBehavior: Flickable.StopAtBounds
        bottomMargin: root.compact ? 0 : 56

        ScrollBar.vertical: StyledScrollBar { visible: !root.compact }
        TouchpadScrollHandler { flickable: grid }

        WheelHandler {
            enabled: root.compact
            orientation: Qt.Vertical
            onWheel: event => {
                const delta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x
                grid.contentX = Math.max(0, Math.min(Math.max(0, grid.contentWidth - grid.width), grid.contentX - delta * 1.4))
                event.accepted = true
            }
        }

        model: wallpaperModel
        currentIndex: -1

        onContentYChanged: {
            if (!root.compact && !OnlineWallpapers.loading
                && OnlineWallpapers.page < OnlineWallpapers.totalPages
                && contentY + height >= contentHeight - cellHeight * 1.5) {
                OnlineWallpapers.nextPage()
            }
        }

        onContentXChanged: {
            if (root.compact && !OnlineWallpapers.loading
                && OnlineWallpapers.page < OnlineWallpapers.totalPages
                && contentX + width >= contentWidth - cellWidth * 1.5) {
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
                anchors.margins: Appearance.sizes.wallpaperSelectorItemMargins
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
                }

                // Loading placeholder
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
                    anchors {
                        top: parent.top
                        left: parent.left
                        margins: 8
                    }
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
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                    }
                }

                // Resolution badge (top-right)
                Rectangle {
                    visible: (model.width ?? 0) > 0 && (model.height ?? 0) > 0
                    anchors {
                        top: parent.top
                        right: parent.right
                        margins: 8
                    }
                    implicitWidth: resText.implicitWidth + 10
                    implicitHeight: 20
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colScrim

                    StyledText {
                        id: resText
                        anchors.centerIn: parent
                        text: `${model.width}×${model.height}`
                        font.pixelSize: Appearance.font.pixelSize.smaller - 1
                        color: "#ffffff"
                    }
                }

                // Downloading overlay
                Rectangle {
                    anchors.fill: parent
                    visible: cellItem.isDownloading
                    color: Appearance.colors.colScrim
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

                // Action bar on hover/current: Download vs Apply
                Rectangle {
                    visible: cellItem.isHovered || cellItem.isCurrent
                    anchors {
                        left: parent.left
                        right: parent.right
                        bottom: parent.bottom
                        margins: 6
                    }
                    height: 34
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 4
                        spacing: 4

                        StyledText {
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                            text: model.title || model.id || ""
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer1
                        }

                        RippleButton {
                            id: downloadBtn
                            implicitWidth: 28
                            implicitHeight: 26
                            buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colLayer2
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: root.downloadItem(model, false)

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "download"
                                iconSize: 16
                                color: Appearance.colors.colOnLayer2
                            }
                            StyledToolTip { text: Translation.tr("Download to Wallpapers folder") }
                        }

                        RippleButton {
                            id: applyBtn
                            implicitWidth: 28
                            implicitHeight: 26
                            buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colPrimary
                            colBackgroundHover: Appearance.colors.colPrimaryHover
                            onClicked: root.downloadItem(model, true)

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "wallpaper"
                                iconSize: 16
                                color: Appearance.colors.colOnPrimary
                            }
                            StyledToolTip { text: Translation.tr("Install & Apply") }
                        }
                    }
                }
            }
        }
    }
}
