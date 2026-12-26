import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io

Item {
    id: root

    property int columns: 4
    property bool compact: false
    property real previewCellAspectRatio: 4 / 3
    property bool useDarkMode: Appearance.m3colors.darkmode
    property bool loading: WallhavenSearch.fetching
    property bool downloading: false
    property string downloadingId: ""

    signal wallpaperApplied()
    signal updateThumbnailsRequested()

    onVisibleChanged: {
        if (visible && !WallhavenSearch.fetching && WallhavenSearch.currentResults.length === 0) {
            WallhavenSearch.browse(WallhavenSearch.sorting === "relevance" ? "toplist" : WallhavenSearch.sorting)
        }
    }

    function moveSelection(delta) {
        if (WallhavenSearch.currentResults.length === 0) return
        grid.currentIndex = Math.max(0, Math.min(WallhavenSearch.currentResults.length - 1, grid.currentIndex + delta))
        grid.positionViewAtIndex(grid.currentIndex, GridView.Contain)
    }

    function activateCurrent() {
        if (grid.currentIndex < 0 || grid.currentIndex >= WallhavenSearch.currentResults.length) return
        downloadAndApply(WallhavenSearch.currentResults[grid.currentIndex])
    }

    function downloadAndApply(wallpaper) {
        if (!wallpaper || downloading) return
        downloading = true
        downloadingId = wallpaper.id || ""
        WallhavenSearch.downloadWallpaper(wallpaper, function(success, localPath) {
            downloading = false
            downloadingId = ""
            if (success && localPath) {
                Wallpapers.apply(localPath, root.useDarkMode)
                Wallpapers.setDirectory(Wallpapers.effectiveDirectory)
                Qt.callLater(() => root.updateThumbnailsRequested())
                root.wallpaperApplied()
                Quickshell.execDetached(["notify-send", Translation.tr("Wallpaper applied"), localPath, "-a", "Shell"])
            }
        })
    }

    function downloadOnly(wallpaper) {
        if (!wallpaper || downloading) return
        downloading = true
        downloadingId = wallpaper.id || ""
        WallhavenSearch.downloadWallpaper(wallpaper, function(success, localPath) {
            downloading = false
            downloadingId = ""
            if (success && localPath) {
                Wallpapers.setDirectory(Wallpapers.effectiveDirectory)
                Qt.callLater(() => root.updateThumbnailsRequested())
                Quickshell.execDetached(["notify-send", Translation.tr("Download complete"), localPath, "-a", "Shell"])
            }
        })
    }

    StyledIndeterminateProgressBar {
        visible: WallhavenSearch.fetching
        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
            leftMargin: 4
            rightMargin: 4
        }
        z: 10
    }

    Item {
        anchors.fill: parent
        visible: !WallhavenSearch.fetching && WallhavenSearch.currentResults.length === 0

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 12

            MaterialSymbol {
                Layout.alignment: Qt.AlignHCenter
                text: WallhavenSearch.lastError ? "error_outline" : "image_search"
                iconSize: 48
                color: Appearance.colors.colSubtext
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: WallhavenSearch.lastError || Translation.tr("No wallpapers found")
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
                onClicked: WallhavenSearch.browse("toplist")

                StyledText {
                    anchors.centerIn: parent
                    text: Translation.tr("Browse Top")
                    color: Appearance.colors.colOnPrimary
                    font.weight: Font.Medium
                }
            }
        }
    }

    GridView {
        id: grid
        anchors.fill: parent
        visible: WallhavenSearch.currentResults.length > 0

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

        model: WallhavenSearch.currentResults
        currentIndex: -1

        delegate: Item {
            id: cellItem
            required property var modelData
            required property int index

            width: grid.cellWidth
            height: grid.cellHeight

            readonly property bool isCurrent: index === grid.currentIndex
            readonly property bool isHovered: cardMouse.containsMouse || dlBtn.hovered || applyBtn.hovered
            readonly property bool isInstalled: WallhavenSearch.isInstalled(modelData)
            readonly property bool isBusy: root.downloading && root.downloadingId === (modelData.id || "")

            Rectangle {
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
                    source: WallhavenSearch.getThumbnailUrl(modelData, "large")
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                    smooth: true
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
                    visible: (modelData.resolution ?? "") !== ""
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
                        text: modelData.resolution || ""
                        font.pixelSize: Appearance.font.pixelSize.smaller - 1
                        color: "#ffffff"
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    visible: cellItem.isBusy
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
                    onClicked: {
                        grid.currentIndex = cellItem.index
                        root.downloadAndApply(modelData)
                    }
                }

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
                            text: modelData.id || ""
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer1
                        }

                        RippleButton {
                            id: dlBtn
                            implicitWidth: 28
                            implicitHeight: 26
                            buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colLayer2
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: root.downloadOnly(modelData)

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
                            onClicked: root.downloadAndApply(modelData)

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
