import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DockModel.js" as DockModel

// Every app on one grid, opened from the dock's apps button. Type to narrow
// it, arrows to move, Enter to launch, Escape or a click outside to close.
// Right-click an app to open it, or keep it in the dock or take it out.
//
// It wears the dock's frosted glass rather than the theme's square menu, so
// the two read as one thing.
//
// Built on DesktopEntries rather than the shell's app library, which a
// third-party service plugin is not handed.
Item {
  id: root

  property var dock: null

  property bool opened: false
  property string filterText: ""
  property int selectedIndex: 0
  property var apps: []
  // The app whose menu is open, and where it opened.
  property var menuEntry: null
  property point menuPoint

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property int iconSize: Math.round(56 * Style.fontScale)
  readonly property int labelHeight: Math.ceil(labelMetrics.height) * 2
  readonly property int cellGutter: Style.space(6)
  readonly property int cellPadding: Style.space(14)
  readonly property int cellWidth: Math.round(iconSize * 2.3)
  readonly property int cellHeight: cellPadding * 2 + iconSize + Style.space(10) + labelHeight
  readonly property int maxColumns: 7
  readonly property int visibleRows: 4
  readonly property int cardRadius: Style.space(24)
  readonly property int tileRadius: Style.space(16)
  readonly property int inset: Style.space(24)
  readonly property int headerHeight: Math.max(Style.space(44), Style.font.heading + Style.space(24))
  readonly property int headerSpacing: Style.space(18)
  readonly property int footerHeight: Math.ceil(captionMetrics.height) + Style.space(4)
  readonly property int footerSpacing: Style.space(14)
  readonly property int screenMargin: Style.space(48)

  // The card fits whole columns, and the grid sits centred in it so any
  // leftover width splits evenly on both sides.
  readonly property int cardWidth: Math.min(panel.width - screenMargin * 2, maxColumns * cellWidth + inset * 2)
  readonly property int columns: Math.max(1, Math.floor((cardWidth - inset * 2) / cellWidth))
  readonly property int gridWidth: columns * cellWidth
  readonly property int cardHeight: Math.min(panel.height - screenMargin * 2,
    inset * 2 + headerHeight + headerSpacing + visibleRows * cellHeight + footerSpacing + footerHeight)

  // A theme colour at exactly this opacity, whatever alpha the theme gave it:
  // without blur behind it the grid needs a near-solid surface to stay legible.
  function solid(color, opacity) {
    return Qt.rgba(color.r, color.g, color.b, opacity)
  }

  function open() {
    root.filterText = ""
    root.selectedIndex = 0
    root.menuEntry = null
    root.rebuild()
    root.opened = true
    entrance.restart()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
    root.menuEntry = null
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function rebuild() {
    var values = DesktopEntries.applications.values
    var entries = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      entries.push({
        id: String(entry.id || ""),
        name: String(entry.name || ""),
        genericName: String(entry.genericName || ""),
        keywords: entry.keywords ? Array.prototype.slice.call(entry.keywords).map(String) : [],
        noDisplay: !!entry.noDisplay
      })
    }
    root.apps = DockModel.gridApps(entries, root.filterText)
    root.selectedIndex = Math.max(0, Math.min(root.selectedIndex, root.apps.length - 1))
    grid.positionViewAtBeginning()
  }

  // Apps installed or removed while the grid is open show at once.
  Connections {
    target: DesktopEntries.applications
    function onValuesChanged() { if (root.opened) root.rebuild() }
  }

  function setFilter(text) {
    root.filterText = text
    root.selectedIndex = 0
    root.rebuild()
  }

  function select(delta) {
    if (root.apps.length === 0) return
    root.selectedIndex = Math.max(0, Math.min(root.apps.length - 1, root.selectedIndex + delta))
    grid.positionViewAtIndex(root.selectedIndex, GridView.Contain)
  }

  function launch(index) {
    var entry = root.apps[index]
    if (!entry) return
    root.close()
    if (root.dock) root.dock.launch(entry.id)
  }

  function openMenu(entry, point) {
    root.menuEntry = entry
    root.menuPoint = point
  }

  FontMetrics {
    id: labelMetrics
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.body
  }

  FontMetrics {
    id: captionMetrics
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.caption
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "pphat-omac-dock-apps"

    Rectangle {
      id: scrim
      anchors.fill: parent
      color: root.solid(Commons.Color.background, 0.6)
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: {
        if (root.menuEntry) root.menuEntry = null
        else root.close()
      }
    }

    // The card grows in from just under full size as the scrim fades in.
    ParallelAnimation {
      id: entrance
      NumberAnimation { target: scrim; property: "opacity"; from: 0; to: 1; duration: Style.duration(180); easing.type: Easing.OutCubic }
      NumberAnimation { target: card; property: "opacity"; from: 0; to: 1; duration: Style.duration(180); easing.type: Easing.OutCubic }
      NumberAnimation { target: card; property: "scale"; from: 0.97; to: 1; duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    // ── Card ──
    Rectangle {
      id: card
      width: root.cardWidth
      height: root.cardHeight
      anchors.centerIn: parent
      radius: root.cardRadius
      color: root.solid(Commons.Color.background, 0.95)
      border.width: 1
      border.color: Util.alpha(Commons.Color.foreground, 0.14)

      // A sheen along the top, like the dock's frosted glass.
      Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: parent.radius - 1
        gradient: Gradient {
          GradientStop { position: 0.0; color: Util.alpha(Commons.Color.foreground, 0.07) }
          GradientStop { position: 0.3; color: Util.alpha(Commons.Color.foreground, 0.015) }
          GradientStop { position: 1.0; color: "transparent" }
        }
      }

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: root.menuEntry = null
      }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) {
            if (root.menuEntry) root.menuEntry = null
            else if (root.filterText) root.setFilter("")
            else root.close()
          } else if (Util.editsFilter(event, root.filterText)) {
            root.setFilter(Util.editedFilter(event, root.filterText))
          } else if (Util.readingKey(event) === Qt.Key_Left) {
            root.select(-1)
          } else if (Util.readingKey(event) === Qt.Key_Right) {
            root.select(1)
          } else if (event.key === Qt.Key_Up) {
            root.select(-root.columns)
          } else if (event.key === Qt.Key_Down) {
            root.select(root.columns)
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.launch(root.selectedIndex)
          } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127) {
            root.setFilter(root.filterText + event.text)
          } else {
            return
          }
          event.accepted = true
        }
      }

      Column {
        width: root.gridWidth
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.topMargin: root.inset
        anchors.bottomMargin: root.inset

        // ── Search ──
        Rectangle {
          id: search
          x: root.cellGutter
          width: parent.width - root.cellGutter * 2
          height: root.headerHeight
          radius: height / 2
          color: Util.alpha(Commons.Color.foreground, 0.07)
          border.width: 1
          border.color: root.filterText ? Util.alpha(Commons.Color.accent, 0.55) : Util.alpha(Commons.Color.foreground, 0.10)
          Behavior on border.color { ColorAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }

          Text {
            id: magnifier
            anchors.left: parent.left
            anchors.leftMargin: Style.space(18)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u{F0349}"
            color: root.filterText ? Commons.Color.accent : Commons.Color.menu.text
            opacity: root.filterText ? 1 : 0.5
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
          }

          Text {
            id: query
            anchors.left: magnifier.right
            anchors.leftMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, count.x - x - Style.space(16))
            textFormat: Text.PlainText
            text: root.filterText || strings.t("apps.search")
            color: Commons.Color.menu.text
            opacity: root.filterText ? 1 : 0.45
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.heading
            elide: Text.ElideLeft
          }

          // The caret sits after what is typed, or before the placeholder.
          Rectangle {
            id: caret
            x: root.filterText ? query.x + query.width + Style.space(2) : query.x - Style.space(4)
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(1, Style.space(2))
            height: Style.font.heading + Style.space(4)
            radius: width / 2
            color: Commons.Color.accent

            SequentialAnimation on opacity {
              running: root.opened && !Style.reduceMotion
              loops: Animation.Infinite
              PropertyAction { value: 1 }
              PauseAnimation { duration: 530 }
              PropertyAction { value: 0 }
              PauseAnimation { duration: 530 }
              onRunningChanged: if (!running) caret.opacity = 1
            }
          }

          Text {
            id: count
            anchors.right: parent.right
            anchors.rightMargin: Style.space(18)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: strings.tn("apps.count", root.apps.length).arg(Commons.I18n.formatNumber(root.apps.length))
            color: Commons.Color.menu.text
            opacity: 0.45
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.caption
          }
        }

        Item { width: 1; height: root.headerSpacing }

        // ── Apps ──
        Item {
          width: parent.width
          height: parent.height - root.headerHeight - root.headerSpacing - root.footerSpacing - root.footerHeight

          GridView {
            id: grid
            anchors.fill: parent
            model: root.apps
            clip: true
            cellWidth: root.cellWidth
            cellHeight: root.cellHeight
            boundsBehavior: Flickable.StopAtBounds

            delegate: Item {
              id: cell

              required property int index
              required property var modelData
              readonly property bool selected: index === root.selectedIndex
              readonly property bool hovered: cellMouse.containsMouse
              readonly property bool pinned: !!root.dock && root.dock.isPinned(modelData.id)

              width: root.cellWidth
              height: root.cellHeight

              // The tile behind the app: an accent wash for the selected one,
              // a faint one under the pointer.
              Rectangle {
                anchors.fill: parent
                anchors.margins: root.cellGutter / 2
                radius: root.tileRadius
                color: cell.selected ? Util.alpha(Commons.Color.accent, 0.14)
                  : cell.hovered ? Util.alpha(Commons.Color.foreground, 0.06)
                  : "transparent"
                border.width: 1
                border.color: cell.selected ? Util.alpha(Commons.Color.accent, 0.35) : "transparent"
                Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
              }

              Image {
                id: icon
                anchors.horizontalCenter: parent.horizontalCenter
                y: root.cellPadding
                width: root.iconSize
                height: root.iconSize
                sourceSize: Qt.size(root.iconSize * 2, root.iconSize * 2)
                source: root.dock ? root.dock.iconFor(cell.modelData.id) : ""
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
                mipmap: true
                scale: cellMouse.pressed ? 0.94 : cell.selected || cell.hovered ? 1.06 : 1
                Behavior on scale { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
              }

              // Apps kept in the dock carry its dot.
              Rectangle {
                visible: cell.pinned
                width: Style.space(6)
                height: width
                radius: width / 2
                x: icon.x + icon.width - width / 2
                y: icon.y - height / 2 + Style.space(2)
                color: Commons.Color.accent
              }

              Text {
                id: label
                anchors.top: icon.bottom
                anchors.topMargin: Style.space(10)
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width - (root.cellGutter + Style.space(8)) * 2
                textFormat: Text.PlainText
                text: cell.modelData.name || cell.modelData.id
                color: Commons.Color.menu.text
                opacity: cell.selected || cell.hovered ? 1 : 0.82
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.body
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignTop
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
              }

              MouseArea {
                id: cellMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onContainsMouseChanged: if (containsMouse && !root.menuEntry) root.selectedIndex = cell.index
                onClicked: function(event) {
                  root.selectedIndex = cell.index
                  if (event.button === Qt.RightButton) {
                    root.openMenu(cell.modelData, cell.mapToItem(panel.contentItem, event.x, event.y))
                    return
                  }
                  if (root.menuEntry) {
                    root.menuEntry = null
                    return
                  }
                  root.launch(cell.index)
                }
              }
            }
          }

          Column {
            anchors.centerIn: parent
            visible: root.apps.length === 0
            spacing: Style.space(8)

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              textFormat: Text.PlainText
              text: "\u{F0349}"
              color: Commons.Color.menu.text
              opacity: 0.3
              font.family: Style.font.family
              font.pixelSize: Style.font.heading * 3
            }

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              textFormat: Text.PlainText
              text: strings.t("apps.noMatch").arg(root.filterText)
              color: Commons.Color.menu.text
              opacity: 0.6
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.title
            }
          }
        }

        Item { width: 1; height: root.footerSpacing }

        // ── Hints ──
        Text {
          width: parent.width
          height: root.footerHeight
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: strings.t("apps.hint")
          color: Commons.Color.menu.text
          opacity: 0.4
          font.family: Style.font.menuFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }
    }

    // ── App menu ──
    // Right-click on an app: open it, or keep it in the dock or take it out.
    Rectangle {
      id: menu

      readonly property var entry: root.menuEntry
      readonly property bool pinned: !!entry && !!root.dock && root.dock.isPinned(String(entry.id || ""))

      visible: !!entry
      width: Math.max(Style.space(170), openRow.contentWidth, pinRow.contentWidth) + Style.spacing.sm * 2
      height: menuColumn.implicitHeight + Style.spacing.sm * 2
      // Opens along the reading direction from the pointer.
      x: LayoutMirroring.enabled
        ? Math.max(Style.gapsOut, root.menuPoint.x - width)
        : Math.min(root.menuPoint.x, panel.width - width - Style.gapsOut)
      y: Math.min(root.menuPoint.y, panel.height - height - Style.gapsOut)
      radius: Style.space(12)
      color: root.solid(Commons.Color.background, 0.98)
      border.width: 1
      border.color: Util.alpha(Commons.Color.foreground, 0.16)
      opacity: visible ? 1 : 0
      scale: visible ? 1 : 0.97
      transformOrigin: Item.TopLeft
      Behavior on opacity { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
      Behavior on scale { NumberAnimation { duration: Style.duration(140); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
      }

      Column {
        id: menuColumn
        x: Style.spacing.sm
        y: Style.spacing.sm
        width: menu.width - Style.spacing.sm * 2

        PopupMenuRow {
          id: openRow
          text: strings.t("apps.open")
          onTriggered: {
            var entry = menu.entry
            root.close()
            if (entry && root.dock) root.dock.launch(entry.id)
          }
        }

        PopupMenuRow {
          id: pinRow
          visible: !!root.dock
          text: menu.pinned ? strings.t("menu.removeFromDock") : strings.t("menu.keepInDock")
          onTriggered: {
            if (root.dock && menu.entry) root.dock.setPinned(String(menu.entry.id || ""), !menu.pinned)
            root.menuEntry = null
          }
        }
      }
    }
  }
}
