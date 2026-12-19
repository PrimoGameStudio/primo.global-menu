import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// macOS-style app menu bar: shows the focused window's menu strip (from the
// omarchy-global-menu-bridge snapshot) in the bar, with click-to-open popups
// and hover-to-switch submenus. The bar slot renders the strip; a separate
// PopupWindow hosts the open menu so clicking outside dismisses it.
BarWidget {
  id: root
  moduleName: "primo.global-menu"

  // Off by default: colored app icons keep their own palette unless the user
  // asks for monochrome icons to follow the Omarchy theme accent.
  readonly property bool tintMonochromeIcons: setting("tintMonochromeIcons", false) === true

  // Keyboard shortcut hints in menu rows. On by default; apps only provide
  // them when their menu model/accessibility tree carries accelerator text.
  readonly property bool showShortcuts: setting("showShortcuts", true) === true

  readonly property var dataLoaderItem: dataLoader.item
  readonly property var record: dataLoaderItem ? dataLoaderItem.record : null
  readonly property var menubar: dataLoaderItem ? dataLoaderItem.menubar : []
  readonly property string appIcon: dataLoaderItem ? dataLoaderItem.icon : ""
  readonly property string appName: dataLoaderItem ? dataLoaderItem.appName : ""

  property int openIndex: -1
  property var openEntry: null
  property string lastAppId: ""

  // The bridge ships with this plugin, so resolve it relative to the
  // plugin directory instead of relying on ~/.local/bin being on PATH.
  readonly property string bridgePath: String(Qt.resolvedUrl("bin/omarchy-global-menu-bridge")).replace(/^file:\/\//, "")

  // Registered with the bar as our popout identity instead of the widget
  // itself: the bar lights its open-panel indicator when activePopout matches
  // the slot's item, which would underline the whole menubar strip. The proxy
  // never matches, so the host indicator stays hidden while every switching
  // contract (closeForPopoutSwitch / popoutSwitchClosing) still works.
  readonly property var popoutOwner: ({
    popoutSwitchClosing: false,
    // The bar can call this after the widget is torn down (plugin reload,
    // monitor unplug), when `root` is already null.
    closeForPopoutSwitch: function() { if (root) root.setOpenIndex(-1) }
  })

  function iconSource(icon) {
    var value = String(icon || "")
    if (value.length === 0) return ""
    if (value.indexOf("file://") === 0 || value.indexOf("image://") === 0) return value
    if (value.charAt(0) === "/") return Util.fileUrl(value)
    var themed = Quickshell.iconPath(value, true)
    if (themed.length > 0) return themed
    return ""
  }

  readonly property string appIconUrl: root.iconSource(root.appIcon)

  function setOpenIndex(index) {
    var opening = root.openIndex < 0 && index >= 0
    var closing = root.openIndex >= 0 && index < 0
    root.openEntry = (index >= 0 && entryRepeater && entryRepeater.itemAt) ? entryRepeater.itemAt(index) : null
    root.openIndex = index
    if (root.bar) {
      if (opening) root.bar.requestPopout(root.popoutOwner)
      else if (closing && root.bar.activePopout === root.popoutOwner) root.bar.releasePopout(root.popoutOwner)
    }
    var pop = popupLoader.active ? popupLoader.item : null
    if (pop && pop.visible && pop.anchor) Qt.callLater(function() { pop.anchor.updateAnchor() })
  }

  function activate(item) {
    var action = item && item.action
    if (!action || !action.kind) return
    root.setOpenIndex(-1)
    var kind = action.kind
    if (kind === "exec") {
      Quickshell.execDetached(["sh", "-c", String(action.command || "")])
    } else if (kind === "hypr") {
      Quickshell.execDetached(["hyprctl", "dispatch", String(action.lua || "")])
    } else {
      Quickshell.execDetached([root.bridgePath, "activate", "--action-json", JSON.stringify(action)])
    }
  }

  function syncOpenEntry() {
    if (root.openIndex >= 0) {
      var openItem = root.menubar[root.openIndex]
      var stillOpenable = openItem && openItem.items && openItem.items.length > 0
      if (root.openIndex >= root.menubar.length || !stillOpenable) {
        root.setOpenIndex(-1)
      } else {
        root.openEntry = entryRepeater.itemAt(root.openIndex)
        var pop = popupLoader.active ? popupLoader.item : null
        if (pop && pop.visible && pop.anchor) Qt.callLater(function() { pop.anchor.updateAnchor() })
      }
    }
  }

  onMenubarChanged: root.syncOpenEntry()

  Loader {
    id: dataLoader
    active: true
    source: Qt.resolvedUrl("GlobalMenuData.qml")
  }

  Connections {
    target: dataLoader.item
    function onRecordChanged() {
      var next = dataLoader.item ? dataLoader.item.appId : ""
      if (root.lastAppId !== "" && next !== root.lastAppId) root.setOpenIndex(-1)
      root.lastAppId = next
    }
  }

  function firstSubmenuIndex() {
    for (var i = 0; i < root.menubar.length; i++) {
      var m = root.menubar[i]
      if (m && m.items && m.items.length > 0) return i
    }
    return -1
  }

  function open(): void {
    var i = root.openIndex >= 0 ? root.openIndex : firstSubmenuIndex()
    if (i < 0) return
    root.setOpenIndex(i)
  }
  function close(): void { root.setOpenIndex(-1) }
  function toggle(): void {
    if (root.openIndex >= 0) root.setOpenIndex(-1)
    else root.open()
  }

  IpcHandler {
    target: "primo.global-menu"

    function open(): void { root.broadcast("open") }
    function close(): void { root.broadcast("close") }
    function toggle(): void { root.broadcast("toggle") }
  }

  implicitWidth: root.vertical ? root.barSize : stripRow.implicitWidth
  implicitHeight: root.barSize

  Item {
    id: strip
    anchors.fill: parent

    Row {
      id: stripRow
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(1)

      Item {
        id: iconWrap
        // Non-empty icons that don't resolve to an image (file path or theme
        // icon) are treated as Nerd Font glyphs and rendered as text.
        readonly property bool hasGlyph: String(root.appIcon || "") !== "" && root.appIconUrl === ""
        // The shader decides from the pixels which parts are monochrome, so a
        // name-suffix check cannot miss path-based SVG/PNG app icons. The Image
        // stays visible underneath as a fallback if the shader cannot load.
        readonly property bool tintAppIcon: root.tintMonochromeIcons
          && root.appIconUrl !== ""
        visible: (root.appIconUrl !== "" || iconWrap.hasGlyph) && !root.vertical
        width: Style.space(24)
        height: root.barSize
        implicitWidth: Style.space(24)

        Image {
          id: appIconImage
          anchors.centerIn: parent
          width: Style.space(16)
          height: Style.space(16)
          source: root.appIconUrl
          sourceSize.width: Style.space(16) * Screen.devicePixelRatio
          sourceSize.height: Style.space(16) * Screen.devicePixelRatio
          fillMode: Image.PreserveAspectFit
          asynchronous: true
          visible: root.appIconUrl !== ""
        }

        ShaderEffect {
          anchors.fill: appIconImage
          visible: iconWrap.tintAppIcon
          property variant sourceItem: appIconImage
          property color tintColor: Commons.Color.accent
          // Qt 6 requires a preprocessed .qsb shader (built from
          // shaders/monochrome-tint.frag with the Qt Shader Baker).
          fragmentShader: Qt.resolvedUrl("shaders/monochrome-tint.frag.qsb")
        }

        Text {
          anchors.centerIn: parent
          visible: iconWrap.hasGlyph
          text: root.appIcon
          textFormat: Text.PlainText
          color: root.tintMonochromeIcons && iconWrap.hasGlyph
            ? Commons.Color.accent
            : (root.bar ? root.bar.barForeground : Commons.Color.foreground)
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.body
          renderType: Text.NativeRendering
        }
      }

      Repeater {
        id: entryRepeater
        model: root.menubar
        delegate: entryComponent
      }
    }
  }

  Component {
    id: entryComponent

    Item {
      id: entry
      required property int index
      required property var modelData

      property bool hovered: false
      readonly property var entryItem: entry.modelData
      readonly property string label: String(entry.entryItem && entry.entryItem.label || "")
      readonly property bool hasSubmenu: !!(entry.entryItem && entry.entryItem.items && entry.entryItem.items.length > 0)
      readonly property bool hasAction: !!(entry.entryItem && entry.entryItem.action && entry.entryItem.action.kind)
      // Empty menus (and the injected '|') are shown but inert: no hover pill,
      // no popup, dimmed text, like a disabled item in a native menubar.
      readonly property bool isEmpty: !entry.hasSubmenu && !entry.hasAction
      readonly property color foregroundColor: root.bar ? root.bar.barForeground : Commons.Color.foreground
      readonly property color dimColor: Qt.rgba(entry.foregroundColor.r, entry.foregroundColor.g, entry.foregroundColor.b, 0.55)
      readonly property bool isOpen: root.openIndex === entry.index
      readonly property bool highlighted: !entry.isEmpty && (entry.hovered || entry.isOpen)

      visible: !root.vertical
      implicitWidth: Math.max(Style.space(8), labelText.implicitWidth + Style.space(16))
      implicitHeight: root.barSize

      Rectangle {
        visible: entry.highlighted
        anchors.fill: parent
        radius: Math.min(Style.cornerRadius, entry.height / 2)
        color: entry.hovered ? Style.normalFill : Style.selectedFill
      }

      Text {
        id: labelText
        anchors.centerIn: parent
        text: entry.label
        // Top-level labels are the focused app's own strings (incl. harvested
        // title-bar buttons). PlainText only: AutoText rich-text parsing
        // would fetch <img src=...> URLs from the network.
        textFormat: Text.PlainText
        color: entry.isEmpty
          ? entry.dimColor
          : (entry.highlighted ? Commons.Color.menu.selectedText : entry.foregroundColor)
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.body
        renderType: Text.NativeRendering
      }

      MouseArea {
        anchors.fill: parent
        enabled: !entry.isEmpty
        hoverEnabled: !entry.isEmpty
        onEntered: {
          entry.hovered = true
          if (root.openIndex >= 0 && root.openIndex !== entry.index && entry.hasSubmenu) root.setOpenIndex(entry.index)
        }
        onExited: entry.hovered = false
        onClicked: {
          if (!entry.hasSubmenu) {
            if (entry.hasAction) root.activate(entry.entryItem)
            return
          }
          if (root.openIndex === entry.index) root.setOpenIndex(-1)
          else root.setOpenIndex(entry.index)
        }
      }
    }
  }

  Loader {
    id: popupLoader
    active: root.openIndex >= 0
    sourceComponent: popupComponent
  }

  Component {
    id: popupComponent

    PopupWindow {
      id: menuPopup

      readonly property var menu: root.menubar[root.openIndex]
      readonly property var anchorItem: root.openEntry !== null ? root.openEntry : strip

      // Height budget for the menu list, derived from screen geometry so tall
      // menus scroll instead of running off-screen (mirrors PopupCard.qml).
      readonly property real maxListHeight: {
        var win = anchorItem && anchorItem.QsWindow ? anchorItem.QsWindow.window : null
        var scr = win && win.screen ? win.screen : null
        if (!scr || scr.height <= 0) return 0
        var margin = Style.space(8)
        // Reserve the bar strip, not the bar window: the bar surface spans the
        // whole screen (omarchy-bar reports 1920x1080), so subtracting
        // win.height left the 160px floor and every menu taller than five
        // rows scrolled inside a stub of a card. barSize is the strip.
        var reserved = 0
        if (root.bar && (root.bar.position === "top" || root.bar.position === "bottom"))
          reserved += root.bar.barSize
        return Math.max(Style.space(160), scr.height - reserved - margin * 2)
      }

      function applyListCap(list) {
        if (!list) return
        list.maxListHeight = Math.max(0, maxListHeight - popupCard.contentTopInset - popupCard.contentBottomInset)
      }

      onMaxListHeightChanged: applyListCap(menuListLoader.item)

      visible: true
      color: "transparent"
      implicitWidth: (menuListLoader.item ? menuListLoader.item.listWidth : Style.space(160))
        + popupCard.contentLeftInset + popupCard.contentRightInset
      implicitHeight: menuListLoader.item
        ? menuListLoader.item.implicitHeight + popupCard.contentTopInset + popupCard.contentBottomInset
        : popupCard.contentTopInset + popupCard.contentBottomInset

      HyprlandFocusGrab {
        active: menuPopup.visible
        windows: (function() {
          var list = [menuPopup]
          if (menuPopup.anchorItem && menuPopup.anchorItem.QsWindow) list.push(menuPopup.anchorItem.QsWindow.window)
          var menu = menuListLoader.item
          if (menu && menu.openFlyouts) list = list.concat(menu.openFlyouts)
          return list
        })()
        onCleared: root.setOpenIndex(-1)
      }

      anchor {
        id: menuAnchor
        window: menuPopup.anchorItem && menuPopup.anchorItem.QsWindow
          ? menuPopup.anchorItem.QsWindow.window : null
        edges: Edges.Bottom | Edges.Left
        gravity: Edges.Bottom | Edges.Right
        adjustment: PopupAdjustment.Slide

        onAnchoring: {
          var target = menuPopup.anchorItem
          if (!target || !target.QsWindow) return
          var win = target.QsWindow.window
          if (!win) return
          var rect = win.contentItem.mapFromItem(target, 0, 0, target.width, target.height)
          menuAnchor.rect.x = Math.round(rect.x)
          menuAnchor.rect.y = Math.round(rect.y)
          menuAnchor.rect.width = Math.round(rect.width)
          menuAnchor.rect.height = Math.round(rect.height)
        }
      }

      BorderSurface {
        id: popupCard
        anchors.fill: parent
        color: Commons.Color.popups.background
        borderSpec: Border.localOrSurfaceSpec("popups", "border", Commons.Color.popups.border, Commons.Color.popups.border, Math.max(1, Style.space(1)))
        padding: Style.space(4)
        radius: Style.cornerRadius
      }

      Loader {
        id: menuListLoader
        anchors.fill: popupCard
        anchors.topMargin: popupCard.contentTopInset
        anchors.rightMargin: popupCard.contentRightInset
        anchors.bottomMargin: popupCard.contentBottomInset
        anchors.leftMargin: popupCard.contentLeftInset
        source: "MenuList.qml"
        onLoaded: {
          menuPopup.applyListCap(item)
          menuPopup.wireMenuList(item)
        }
      }

      function wireMenuList(list) {
        if (!list) return
        list.fontFamily = root.bar ? root.bar.fontFamily : Style.font.family
        list.foreground = Commons.Color.popups.text
        list.selectedBackground = Commons.Color.menu.selectedBackground
        list.selectedText = Commons.Color.menu.selectedText
        list.separatorColor = Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.22)
        list.tintMonochromeIcons = root.tintMonochromeIcons
        list.showShortcuts = root.showShortcuts
        list.items = (menuPopup.menu && menuPopup.menu.items) ? menuPopup.menu.items : []
        list.activated.connect(function(item) { root.activate(item) })
      }

      onMenuChanged: if (menuListLoader.item) menuListLoader.item.items = (menuPopup.menu && menuPopup.menu.items) ? menuPopup.menu.items : []
    }
  }
}
 