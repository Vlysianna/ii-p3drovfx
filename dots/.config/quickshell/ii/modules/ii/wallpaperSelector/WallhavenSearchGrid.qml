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
        anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: 4; rightMargin: 4 }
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
                iconSize: 44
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
                implicitHeight: 34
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
                anchors.margins: 6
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
                    visible: (modelData.resolution ?? "") !== ""
                    anchors { top: parent.top; right: parent.right; margins: 8 }
                    implicitWidth: resText.implicitWidth + 10
                    implicitHeight: 20
                    radius: Appearance.rounding.full
                    color: Qt.rgba(0, 0, 0, 0.58)

                    StyledText {
                        id: resText
                        anchors.centerIn: parent
                        text: modelData.resolution || ""
                        font.pixelSize: Appearance.font.pixelSize.smaller - 2
                        color: "#ffffff"
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    visible: cellItem.isBusy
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
                    onClicked: {
                        grid.currentIndex = cellItem.index
                        root.downloadAndApply(modelData)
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
                            id: dlBtn
                            implicitWidth: dlRow.implicitWidth + 14
                            implicitHeight: 26
                            buttonRadius: Appearance.rounding.full
                            colBackground: Qt.rgba(1, 1, 1, 0.16)
                            colBackgroundHover: Qt.rgba(1, 1, 1, 0.28)
                            onClicked: root.downloadOnly(modelData)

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
                            onClicked: root.downloadAndApply(modelData)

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
