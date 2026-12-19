import QtQuick
import QtQuick.Effects
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// One vertical menu, rendered from the bridge snapshot schema (a list of
// items: separators, leaves, and submenus). Submenu rows open a hover-driven
// flyout to the right, macOS-style. Self-nesting via a Loader that loads this
// same file, so arbitrary menu depth works.
//
// Hover bookkeeping: every row reports into `hoveredRows`, and `hovered` also
// folds in any open submenu flyout, so a parent row stays open while the
// cursor is anywhere inside its flyout (including deep nesting).
Item {
  id: root

  property var items: []
  property var bar: null
  // Propagated from the bar widget and to nested submenu lists: only symbolic
  // icons are recolored, so colored app icons keep their own palette.
  property bool tintMonochromeIcons: false
  // Keyboard shortcut hints, when the bridge found one for an item. Shared,
  // right-aligned column so the hints line up across the rows of a menu.
  property bool showShortcuts: true
  property int shortcutWidth: 0
  property string fontFamily: Style.font.family
  property color foreground: Commons.Color.popups.text
  property color dimColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.55)
  property color selectedBackground: Commons.Color.menu.selectedBackground
  property color selectedText: Commons.Color.menu.selectedText
  property color separatorColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.22)
  property int rowHeight: Math.max(Style.space(26), Style.spacing.popupRowHeight)
  property int separatorHeight: Style.space(9)
  property int iconSize: Style.space(16)
  property int indicatorSize: Style.space(18)
  property int chevronWidth: Style.space(12)
  property int rowPaddingX: Style.spacing.rowPaddingX
  property int itemSpacing: Style.space(8)
  property int maxWidth: Style.space(440)
  property int minWidth: Style.space(200)
  // Rendered glyphs frequently advance a hair wider than TextMetrics reports
  // (hinting/rounding), which used to leave razor-thin or negative slack and
  // ellipsize labels like "Previous Workspace" at full length.
  property int measureSafety: Style.space(8)

  // Height budget from the host popup (0 = uncapped). When the content is
  // taller, the list scrolls inside that budget instead of overflowing.
  property real maxListHeight: 0
  readonly property bool scrollable: root.maxListHeight > 0 && column.implicitHeight > root.maxListHeight + 1

  signal activated(var item)

  property int hoveredRows: 0
  readonly property bool hovered: root.hoveredRows > 0
    || !!(flyoutLoader.active && flyoutLoader.item && flyoutLoader.item.hovered === true)

  readonly property var openFlyouts: {
    var result = []
    var fly = flyoutLoader.active ? flyoutLoader.item : null
    if (fly) {
      result.push(fly)
      var inner = fly.submenuList
      if (inner) result = result.concat(inner.openFlyouts)
    }
    return result
  }

  // One submenu is "active" at a time. Un-hovering a row closes its flyout
  // after a beat so the cursor can pass through the gap to the flyout.
  property var activeFlyoutRow: null
  property bool closePending: false
  property bool flyoutEverShown: false

  Timer {
    id: closeTimer
    interval: 180
    onTriggered: {
      root.closePending = false
      root.activeFlyoutRow = null
    }
  }

  function requestOpen(row) {
    root.flyoutEverShown = true
    closeTimer.stop()
    root.closePending = false
    if (root.activeFlyoutRow !== row) root.activeFlyoutRow = row
  }

  function requestClose(row) {
    if (row !== root.activeFlyoutRow) return
    if (!root.closePending) {
      root.closePending = true
      closeTimer.start()
    }
  }

  function cancelClose() {
    root.closePending = false
    closeTimer.stop()
  }

  function iconSource(icon) {
    var value = String(icon || "")
    if (value.length === 0) return ""
    if (value.indexOf("file://") === 0 || value.indexOf("image://") === 0) return value
    if (value.charAt(0) === "/") return Util.fileUrl(value)
    var themed = Quickshell.iconPath(value, true)
    if (themed.length > 0) return themed
    return ""
  }

  // Same rule as the bar widget and the bar's tray widget: freedesktop
  // symbolic icons carry a fixed fill meant to be recolored by the host.
  function iconIsMonochrome(icon) {
    var name = String(icon || "").split("?")[0]
    return name.slice(-9) === "-symbolic"
  }

  function measure(label) {
    metrics.text = String(label || "")
    return metrics.advanceWidth
  }

  TextMetrics {
    id: metrics
    font.family: root.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  function contentWidthFor(item) {
    if (!item) return 0
    if (item.type === "separator") return 0
    var w = 0
    var check = String(item.checkState || "none")
    if (check !== "none") w += root.indicatorSize + root.itemSpacing
    if (String(item.icon || "") !== "") w += root.iconSize + root.itemSpacing
    w += root.measure(item.label)
    if (item.type === "menu" && item.items && item.items.length > 0) w += root.chevronWidth + root.itemSpacing
    if (root.showShortcuts && String(item.shortcut || "") !== "") w += root.shortcutWidth + root.itemSpacing
    return w
  }

  property int listWidth: root.minWidth

  function recomputeWidth() {
    // Sync the measuring font imperatively: the TextMetrics binding can lag
    // the theme's final font size at startup, under-measuring labels.
    metrics.font.family = root.fontFamily
    metrics.font.pixelSize = Style.font.bodySmall
    var items = root.items || []
    // Measure all hints first: contentWidthFor() reserves the shared column,
    // so the widest hint sets the column width for every row in this menu.
    var maxShortcut = 0
    if (root.showShortcuts) {
      for (var s = 0; s < items.length; s++) {
        var hint = String(items[s].shortcut || "")
        if (hint !== "") maxShortcut = Math.max(maxShortcut, root.measure(hint))
      }
    }
    // Rendered glyphs run a hair wider than TextMetrics reports. Labels get
    // measureSafety below; hints need it here too, or a fraction of a pixel
    // of under-measurement elides the first character of the hint.
    root.shortcutWidth = maxShortcut > 0 ? maxShortcut + root.measureSafety : 0
    var widest = 0
    for (var i = 0; i < items.length; i++) widest = Math.max(widest, root.contentWidthFor(items[i]))
    root.listWidth = Math.max(root.minWidth, Math.min(root.maxWidth, widest + root.rowPaddingX * 2 + root.measureSafety))
  }

  onFontFamilyChanged: root.recomputeWidth()
  onShowShortcutsChanged: root.recomputeWidth()
  onItemsChanged: {
    root.hoveredRows = 0
    root.activeFlyoutRow = null
    root.recomputeWidth()
  }

  onActiveFlyoutRowChanged: {
    var fly = flyoutLoader.active ? flyoutLoader.item : null
    if (fly && fly.anchor) Qt.callLater(function() { fly.anchor.updateAnchor() })
  }

  Connections {
    target: flyoutLoader.item
    enabled: flyoutLoader.active
    function onHoveredChanged() {
      var fly = flyoutLoader.item
      if (fly && fly.hovered) root.cancelClose()
      else if (root.activeFlyoutRow && !root.activeFlyoutRow.hovered) root.requestClose(root.activeFlyoutRow)
    }
  }

  implicitWidth: root.listWidth
  implicitHeight: root.scrollable ? root.maxListHeight : column.implicitHeight

  Flickable {
    id: flick
    anchors.fill: parent
    clip: true
    interactive: root.scrollable
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: column.implicitHeight

    Column {
      id: column
      width: root.listWidth
      spacing: 1

      Repeater {
        model: root.items
        delegate: rowDelegate
      }
    }
  }

  // Minimal scrollbar thumb, shown only while the list overflows its budget.
  Rectangle {
    visible: root.scrollable
    parent: flick
    anchors.right: parent.right
    anchors.rightMargin: Style.space(1)
    width: Style.space(3)
    radius: width / 2
    color: root.dimColor
    opacity: 0.7

    readonly property real thumbHeight: Math.max(Style.space(24), flick.height * (flick.height / Math.max(1, column.implicitHeight)))
    height: thumbHeight
    y: flick.height > thumbHeight && column.implicitHeight > flick.height
      ? (flick.contentY / (column.implicitHeight - flick.height)) * (flick.height - thumbHeight)
      : 0
  }

  Component {
    id: rowDelegate

    Item {
      id: row
      required property var modelData
      required property int index

      readonly property var item: row.modelData
      readonly property bool isSeparator: item.type === "separator"
      readonly property bool isSubmenu: !!(item.type === "menu" && item.items && item.items.length > 0)
      readonly property bool hasAction: !!(item.action && item.action.kind)
      // A menu with nothing to show and no action to run is rendered dimmed
      // and inert, matching the top-level strip's treatment of empty entries.
      readonly property bool isEmptyMenu: item.type === "menu" && !row.isSubmenu && !row.hasAction
      readonly property bool isEnabled: item.enabled !== false
      readonly property string checkState: String(item.checkState || "none")
      readonly property bool hasIndicator: checkState !== "none"
      readonly property bool hasIcon: String(item.icon || "") !== ""
      readonly property bool hasShortcut: root.showShortcuts && String(item.shortcut || "") !== ""
      readonly property bool tintIcon: root.tintMonochromeIcons && row.hasIcon
        && root.iconIsMonochrome(row.item.icon)

      readonly property real leftConsumed: root.rowPaddingX
        + (row.hasIndicator ? root.indicatorSize + root.itemSpacing : 0)
        + (row.hasIcon ? root.iconSize + root.itemSpacing : 0)
      readonly property real rightReserved: root.rowPaddingX
        + (row.hasShortcut ? root.shortcutWidth + root.itemSpacing : 0)
        + (row.isSubmenu ? root.chevronWidth + root.itemSpacing : 0)

      property bool hovered: false

      width: root.listWidth
      height: row.isSeparator ? root.separatorHeight : root.rowHeight

      Rectangle {
        visible: !row.isSeparator
        anchors.fill: parent
        radius: Math.min(Style.cornerRadius, row.height / 2)
        color: row.hovered ? root.selectedBackground : "transparent"
      }

      Rectangle {
        visible: row.isSeparator
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: root.rowPaddingX
        anchors.rightMargin: root.rowPaddingX
        height: 1
        color: root.separatorColor
      }

      Text {
        visible: row.hasIndicator && !row.isSeparator
        width: root.indicatorSize
        anchors.left: parent.left
        anchors.leftMargin: root.rowPaddingX
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignHCenter
        text: row.checkState === "check" ? "\uf00c" : (row.checkState === "radio" ? "\u25cf" : "")
        color: row.hovered ? root.selectedText : root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Image {
        id: itemIcon
        visible: row.hasIcon && !row.isSeparator && !row.tintIcon
        anchors.left: parent.left
        anchors.leftMargin: root.rowPaddingX + (row.hasIndicator ? root.indicatorSize + root.itemSpacing : 0)
        anchors.verticalCenter: parent.verticalCenter
        width: root.iconSize
        height: root.iconSize
        source: root.iconSource(row.item.icon)
        sourceSize.width: root.iconSize * Screen.devicePixelRatio
        sourceSize.height: root.iconSize * Screen.devicePixelRatio
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        layer.enabled: row.tintIcon
      }

      MultiEffect {
        anchors.fill: itemIcon
        source: itemIcon
        visible: row.tintIcon
        colorization: 1.0
        colorizationColor: Commons.Color.accent
      }

      Text {
        id: labelText
        visible: !row.isSeparator
        anchors.left: parent.left
        anchors.leftMargin: row.leftConsumed
        anchors.right: parent.right
        anchors.rightMargin: row.rightReserved
        anchors.verticalCenter: parent.verticalCenter
        text: row.item.label || ""
        // Labels come from the focused app's accessibility tree / menu model.
        // Render them literally: AutoText would parse e.g. an <img src=...>
        // as rich text and fetch it from the network.
        textFormat: Text.PlainText
        color: (row.isEmptyMenu || !row.isEnabled)
          ? root.dimColor
          : (row.hovered ? root.selectedText : root.foreground)
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }

      Text {
        visible: row.hasShortcut && !row.isSeparator
        anchors.right: parent.right
        anchors.rightMargin: root.rowPaddingX
          + (row.isSubmenu ? root.chevronWidth + root.itemSpacing : 0)
        width: root.shortcutWidth
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignRight
        text: row.item.shortcut || ""
        textFormat: Text.PlainText
        color: row.hovered ? root.selectedText : root.dimColor
        opacity: row.hovered ? 0.85 : 1
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Text {
        visible: row.isSubmenu
        anchors.right: parent.right
        anchors.rightMargin: root.rowPaddingX
        anchors.verticalCenter: parent.verticalCenter
        text: "\u203a"
        color: row.hovered ? root.selectedText : root.dimColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      MouseArea {
        visible: !row.isSeparator && !row.isEmptyMenu
        enabled: !row.isEmptyMenu
        anchors.fill: parent
        hoverEnabled: !row.isEmptyMenu
        cursorShape: row.isEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onEntered: row.hovered = true
        onExited: row.hovered = false
        onClicked: {
          if (row.isSubmenu || !row.isEnabled) return
          root.activated(row.item)
        }
      }

      onHoveredChanged: {
        if (row.hovered) root.hoveredRows += 1
        else root.hoveredRows = Math.max(0, root.hoveredRows - 1)
        if (!row.isSubmenu) return
        if (row.hovered) root.requestOpen(row)
        else root.requestClose(row)
      }
    }
  }

  Loader {
    id: flyoutLoader
    active: true

    sourceComponent: Component {
      PopupWindow {
        id: flyout

        readonly property var anchorRow: root.activeFlyoutRow !== null ? root.activeFlyoutRow : root
        readonly property var submenuItems: root.activeFlyoutRow && root.activeFlyoutRow.item && root.activeFlyoutRow.item.items
          ? root.activeFlyoutRow.item.items : []
        readonly property bool hovered: flyout.hoveredViaCard || (flyoutList.item ? flyoutList.item.hovered === true : false)
        readonly property var submenuList: flyoutList.item
        property bool hoveredViaCard: false

        onSubmenuItemsChanged: if (flyoutList.item) flyoutList.item.items = flyout.submenuItems

        visible: root.activeFlyoutRow != null
        color: "transparent"

        // Screen-height budget for nested menus (mirrors PopupCard.qml).
        readonly property real maxListHeight: {
          var win = anchorRow && anchorRow.QsWindow ? anchorRow.QsWindow.window : null
          var scr = win && win.screen ? win.screen : null
          if (!scr || scr.height <= 0) return 0
          var margin = Style.space(8)
          return Math.max(Style.space(160), scr.height - margin * 2)
        }

        function applyChildCap(list) {
          if (!list) return
          list.maxListHeight = Math.max(0, maxListHeight - flyoutCard.contentTopInset - flyoutCard.contentBottomInset)
        }

        onMaxListHeightChanged: applyChildCap(flyoutList.item)

        implicitWidth: (flyoutList.item ? flyoutList.item.listWidth : root.minWidth)
          + flyoutCard.contentLeftInset + flyoutCard.contentRightInset
        implicitHeight: flyoutList.item
          ? flyoutList.item.implicitHeight + flyoutCard.contentTopInset + flyoutCard.contentBottomInset
          : flyoutCard.contentTopInset + flyoutCard.contentBottomInset

        anchor {
          id: flyoutAnchor
          window: flyout.anchorRow && flyout.anchorRow.QsWindow
            ? flyout.anchorRow.QsWindow.window : null
          edges: Edges.Right | Edges.Top
          gravity: Edges.Right | Edges.Bottom
          adjustment: PopupAdjustment.Flip | PopupAdjustment.Slide

          onAnchoring: {
            var target = flyout.anchorRow
            if (!target || !target.QsWindow) return
            var win = target.QsWindow.window
            if (!win) return
            var rect = win.contentItem.mapFromItem(target, 0, 0, target.width, target.height)
            flyoutAnchor.rect.x = Math.round(rect.x)
            flyoutAnchor.rect.y = Math.round(rect.y)
            flyoutAnchor.rect.width = Math.round(rect.width)
            flyoutAnchor.rect.height = Math.round(rect.height)
          }
        }

        BorderSurface {
          id: flyoutCard
          anchors.fill: parent
          color: Commons.Color.popups.background
          borderSpec: Border.localOrSurfaceSpec("popups", "border", Commons.Color.popups.border, Commons.Color.popups.border, Math.max(1, Style.space(1)))
          padding: Style.space(4)
          radius: Style.cornerRadius

          HoverHandler {
            id: flyoutCardHover
            onHoveredChanged: flyout.hoveredViaCard = flyoutCardHover.hovered
          }
        }

        Loader {
          id: flyoutList
          active: root.flyoutEverShown
          anchors.fill: flyoutCard
          anchors.topMargin: flyoutCard.contentTopInset
          anchors.rightMargin: flyoutCard.contentRightInset
          anchors.bottomMargin: flyoutCard.contentBottomInset
          anchors.leftMargin: flyoutCard.contentLeftInset
          source: "MenuList.qml"
          onLoaded: {
            var list = item
            flyout.applyChildCap(list)
            list.fontFamily = root.fontFamily
            list.foreground = root.foreground
            list.dimColor = root.dimColor
            list.selectedBackground = root.selectedBackground
            list.selectedText = root.selectedText
            list.separatorColor = root.separatorColor
            list.tintMonochromeIcons = root.tintMonochromeIcons
            list.showShortcuts = root.showShortcuts
            list.items = flyout.submenuItems
            list.activated.connect(function(item) { root.activated(item) })
          }
        }
      }
    }
  }
}
