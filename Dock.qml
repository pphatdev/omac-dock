import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DockModel.js" as DockModel

// A macOS-style dock: a frosted shelf along a screen edge whose icons swell
// under the pointer and push their neighbours apart, with a dot under every
// running app, its name beside the one hovered, and a bounce while an app
// starts. Pinned apps come from `dock.pinned` in shell.json, like the stock
// dock, so `omarchy dock pin/unpin` keeps working.
//
// The apps button at the end opens a grid of every app. Right-clicking it
// opens the dock's settings (position, workspace layout, visibility), and
// dragging it moves the dock to another edge. Those settings are saved in this
// plugin's own entry in shell.json's plugins list, never in `dock`, whose
// `visibility: "off"` keeps the stock dock away.
Item {
  id: root

  property var shell: null
  property var manifest: null

  // ── Tuning ──────────────────────────────────────────────────────────────
  readonly property int iconSize: Math.round(48 * Style.fontScale)
  readonly property real magnifyMax: 0.75     // 0.75 = icon under pointer grows 75%
  readonly property real magnifyReach: 2.6    // how many icons either side swell
  readonly property int gap: Math.round(iconSize * 0.18)
  readonly property int pad: Math.round(iconSize * 0.2)
  readonly property int edgeGap: 6

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ── Config ──────────────────────────────────────────────────────────────
  // A third-party plugin is not handed the shell's parsed config (shellConfig
  // and defaultsConfig are null for it), so the dock reads shell.json and its
  // defaults itself. They are bound to the files' text, so a load that
  // finishes before anything listens is never missed.
  FileView {
    id: userFile
    path: Quickshell.env("HOME") + "/.config/omarchy/shell.json"
    blockLoading: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
  }

  FileView {
    id: defaultsFile
    path: (Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy") + "/config/omarchy/shell.json"
    blockLoading: true
    printErrors: false
  }

  function parseJson(text) {
    try { return JSON.parse(text) || ({}) } catch (e) { return ({}) }
  }

  readonly property var userConfig: root.parseJson(userFile.text())
  readonly property var defaultConfig: root.parseJson(defaultsFile.text())

  // Null for a third-party plugin; launching and icons fall back without it.
  readonly property var appLibrary: shell ? shell.appLibrary : null
  readonly property var dockConfig: shell && shell.shellConfig && shell.shellConfig.dock ? shell.shellConfig.dock
    : (root.userConfig.dock || ({}))
  readonly property var defaultDockConfig: shell && shell.defaultsConfig && shell.defaultsConfig.dock ? shell.defaultsConfig.dock
    : (root.defaultConfig.dock || ({}))

  // ── Config: the dock's own settings ─────────────────────────────────────
  readonly property string pluginId: manifest && manifest.id ? String(manifest.id) : "pphat.omac-dock"

  // A setting changed from the menu shows at once; the file catches up after.
  property var pendingSettings: null
  onUserConfigChanged: pendingSettings = null

  readonly property var settings: pendingSettings || DockModel.pluginEntry(userConfig, pluginId)

  // The bar's edge, which the dock keeps off. A hidden bar holds none.
  readonly property string barEdge: shell && shell.bar && !shell.bar.barHidden ? String(shell.bar.position || "top") : ""
  readonly property string position: DockModel.usablePosition(settings.position, barEdge)
  readonly property bool vertical: DockModel.isVertical(position)
  // Hidden until the pointer reaches the edge unless set otherwise, as this
  // dock always was.
  readonly property string visibility: DockModel.normalizeVisibility(settings.visibility, true)
  // Windows keep the theme's corners unless rounded corners to match the
  // shelf are asked for: rounding writes a Hyprland toggle, which the dock
  // does only with the user's say-so.
  readonly property bool roundCorners: settings.windowCorners === "rounded"

  function saveSetting(key, value) {
    var entry = { id: root.pluginId }
    var current = root.settings
    for (var name in current) if (name !== "id") entry[name] = current[name]
    entry[key] = value
    root.pendingSettings = entry
    if (root.shell && typeof root.shell.updateEntryInline === "function") root.shell.updateEntryInline(root.pluginId, entry)
    else console.warn("omac-dock: the shell cannot save settings; " + key + " lasts until the shell restarts")
  }

  // ── Config: pinned apps ─────────────────────────────────────────────────
  // Pins saved from the menu show at once; the config catches up after.
  property var pendingPins: null
  onDockConfigChanged: pendingPins = null

  readonly property var pinnedKeys: pendingPins || DockModel.pinnedIds(dockConfig, defaultDockConfig)

  readonly property var pinned: {
    var revision = DesktopEntries.applications.values.length
    return root.pinnedKeys.filter(function(id) {
      return !!DesktopEntries.byId(id)
    })
  }

  function isPinned(key) {
    return root.pinnedKeys.indexOf(key) >= 0
  }

  function setPinned(key, pin) {
    if (!key) return
    if (pin) {
      root.pendingPins = root.pinnedKeys.concat([key])
      Util.execDetached("omarchy-dock pin " + Util.shellQuote(key))
    } else {
      root.pendingPins = root.pinnedKeys.filter(function(other) { return other !== key })
      Util.execDetached("omarchy-dock unpin " + Util.shellQuote(key))
    }
  }

  function quit(key) {
    var item = root.byKey[key]
    if (!item) return
    var windows = item.windows.slice()
    for (var i = 0; i < windows.length; i++) windows[i].toplevel.close()
  }

  // Hyprland's window and workspace lists do not follow fullscreen on their
  // own, and the dock hides under a fullscreen window.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event && String(event.name) === "fullscreen") {
        Hyprland.refreshWorkspaces()
        Hyprland.refreshToplevels()
      }
    }
  }

  // ── Windows → items ─────────────────────────────────────────────────────
  readonly property var terminalEntries: {
    var values = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (entry.runInTerminal || String(entry.execString || "").indexOf("--app-id=") >= 0)
        out.push({ id: entry.id, execString: entry.execString, command: entry.command, runInTerminal: entry.runInTerminal })
    }
    return out
  }

  readonly property var webAppEntries: {
    var values = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (String(entry.startupClass || "").indexOf("chrome-") === 0)
        out.push({ id: entry.id, startupClass: entry.startupClass })
    }
    return out
  }

  function entryForAppId(appId) {
    var entry = DesktopEntries.heuristicLookup(appId)
    if (entry) return entry
    var id = DockModel.claimingEntryId(appId, root.terminalEntries) || DockModel.webAppEntryId(appId, root.webAppEntries)
    return id ? DesktopEntries.byId(id) : null
  }

  readonly property var items: {
    var pins = root.pinned
    var windows = []
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var toplevel = toplevels[i].wayland
      if (!toplevel || !toplevel.appId) continue
      var workspace = toplevels[i].workspace
      var minimized = !!workspace && DockModel.isMinimizedWorkspace(workspace.name)
      if (toplevel.parent && !minimized) continue
      var entry = root.entryForAppId(toplevel.appId)
      windows.push({
        key: entry ? DockModel.standInKey(entry.id, entry.categories, pins) : toplevel.appId,
        hasEntry: !!entry && !entry.noDisplay,
        workspaceId: workspace ? workspace.id : -1,
        minimized: minimized,
        activated: toplevel.activated,
        address: toplevels[i].address,
        toplevel: toplevel,
        hypr: toplevels[i]
      })
    }
    return DockModel.buildItems(pins, windows)
  }

  // Item details by key, read by the delegates; the model itself holds only
  // keys so delegates (and their animations) survive window changes.
  readonly property var byKey: {
    var map = {}
    for (var i = 0; i < root.items.length; i++) map[root.items[i].key] = root.items[i]
    return map
  }

  // Slots that are no app: the line between pinned and other running apps,
  // the line before the apps button, and the apps button itself.
  readonly property string separatorKey: "__separator__"
  readonly property string appsSeparatorKey: "__separator_apps__"
  readonly property string appsKey: "__apps__"

  function isSeparator(key) {
    return key === root.separatorKey || key === root.appsSeparatorKey
  }

  function wantedKeys() {
    var keys = []
    var sawPinned = false
    var sepAdded = false
    for (var i = 0; i < root.items.length; i++) {
      var item = root.items[i]
      if (item.pinned) sawPinned = true
      else if (sawPinned && !sepAdded) { keys.push(root.separatorKey); sepAdded = true }
      keys.push(item.key)
    }
    if (keys.length > 0) keys.push(root.appsSeparatorKey)
    keys.push(root.appsKey)
    return keys
  }

  ListModel { id: slotModel }

  function syncModel() {
    var keys = wantedKeys()
    for (var i = slotModel.count - 1; i >= 0; i--) {
      if (keys.indexOf(slotModel.get(i).key) === -1) slotModel.remove(i)
    }
    for (var j = 0; j < keys.length; j++) {
      var at = -1
      for (var k = j; k < slotModel.count; k++) if (slotModel.get(k).key === keys[j]) { at = k; break }
      if (at === -1) slotModel.insert(j, { key: keys[j] })
      else if (at !== j) slotModel.move(at, j, 1)
    }
    root.updateRestLayout()
  }

  // ── Stock dock ──────────────────────────────────────────────────────────
  // This dock replaces Omarchy's, so the stock one is turned off whenever it
  // is found on: at start, and if `omarchy dock visibility` brings it back.
  // Otherwise both show. The request is sent once until the config catches up.
  readonly property bool stockDockShown: DockModel.stockDockShown(dockConfig, defaultDockConfig)
  property bool stockDockOffSent: false

  function turnStockDockOff() {
    if (!root.stockDockShown) { root.stockDockOffSent = false; return }
    if (root.stockDockOffSent) return
    root.stockDockOffSent = true
    Util.execArgv(["omarchy-dock", "visibility", "off"])
  }

  onStockDockShownChanged: turnStockDockOff()

  onItemsChanged: Qt.callLater(root.syncModel)
  Component.onCompleted: {
    syncModel()
    syncCorners(roundCorners)
    turnStockDockOff()
  }

  // ── Window corners ──────────────────────────────────────────────────────
  // Hyprland loads every toggle in Omarchy's toggles folder, so the dock puts
  // a copy of its rounding there while it runs. A copy, as the folder skips
  // links. Hyprland is reloaded only when the toggle changes: a shell restart
  // that finds it in place costs nothing. The script writes the toggle
  // atomically and never through a symlink.
  readonly property string cornersSource: String(Qt.resolvedUrl("hypr/rounded-corners.lua")).replace(/^file:\/\//, "")
  readonly property string cornersScript: String(Qt.resolvedUrl("scripts/sync-corners")).replace(/^file:\/\//, "")

  function syncCorners(on) {
    Util.execArgv(on ? ["bash", root.cornersScript, "on", root.cornersSource] : ["bash", root.cornersScript, "off"])
  }

  onRoundCornersChanged: syncCorners(roundCorners)

  // The dock also goes away when the shell restarts, which should leave the
  // corners alone; only a plugin taken out of shell.json takes them back.
  Component.onDestruction: {
    if (DockModel.pluginEntry(root.parseJson(userFile.text()), root.pluginId).id !== root.pluginId) syncCorners(false)
  }

  // Unscaled slot lengths along the dock, so magnification is reckoned from
  // where icons rest rather than from where they have been pushed (which
  // would feed back).
  function restWidth(key) {
    return root.isSeparator(key) ? Math.round(root.gap * 2 + 2) : root.iconSize + root.gap
  }

  // Worked out once per change of slots rather than per slot per pointer move.
  // A ListModel move leaves its count alone, so bindings on the model would
  // miss a reorder; syncModel updates these itself.
  property var restCenters: []
  property real restRowWidth: 0
  // The slots that hold apps, which a drag reorders, and their keys, in dock
  // order: the separators and the apps button stay where they are.
  property var appSlots: []
  property var appSlotKeys: []

  function updateRestLayout() {
    var centers = []
    var apps = []
    var keys = []
    var x = 0
    for (var i = 0; i < slotModel.count; i++) {
      var key = slotModel.get(i).key
      var w = restWidth(key)
      centers.push(x + w / 2)
      x += w
      if (!root.isSeparator(key) && key !== root.appsKey) {
        apps.push(i)
        keys.push(key)
      }
    }
    root.restCenters = centers
    root.restRowWidth = x
    root.appSlots = apps
    root.appSlotKeys = keys
  }

  // Moves an app to a place among the apps, pinning it there, and shows the
  // new order at once; the saved config catches up after.
  function moveApp(key, index) {
    var pins = DockModel.pinsAfterMove(root.appSlotKeys, root.pinnedKeys, key, index)
    root.pendingPins = pins
    Util.execDetached("omarchy-dock pinned " + pins.map(function(id) { return Util.shellQuote(id) }).join(" "))
    root.syncModel()
  }

  onIconSizeChanged: updateRestLayout()

  function restCenter(index) {
    return index >= 0 && index < root.restCenters.length ? root.restCenters[index] : 0
  }

  // ── Icons and actions ───────────────────────────────────────────────────
  function iconFor(key) {
    var entry = DesktopEntries.byId(key)
    var candidates = DockModel.iconCandidates(entry ? entry.icon : "", key)
    // The app library also finds icons in the user's own icon folder and
    // follows icon theme switches.
    if (root.appLibrary) return root.appLibrary.iconSource(candidates)
    for (var i = 0; i < candidates.length; i++) {
      var name = candidates[i]
      if (name.charAt(0) === "/") return "file://" + name
      var themed = Quickshell.iconPath(name, true)
      if (themed.length > 0) return themed
    }
    return Quickshell.iconPath("application-x-executable", true)
  }

  function nameFor(key) {
    if (key === root.appsKey) return strings.t("dock.apps")
    var entry = DesktopEntries.byId(key)
    if (entry && entry.name) return entry.name
    var item = root.byKey[key]
    if (item && item.windows.length > 0 && item.windows[0].toplevel.title) return item.windows[0].toplevel.title
    return key
  }

  // Launches in flight: key -> { at, windows }. A slot bounces until its app
  // gets another window or a few seconds pass.
  property var launches: ({})

  function isLaunching(key) {
    var launch = root.launches[key]
    if (!launch) return false
    var item = root.byKey[key]
    return !(item && item.windows.length > launch.windows)
  }

  Timer {
    interval: 500
    repeat: true
    running: Object.keys(root.launches).length > 0
    onTriggered: {
      var next = {}
      var now = Date.now()
      for (var key in root.launches) {
        if (now - root.launches[key].at < 5000 && root.isLaunching(key)) next[key] = root.launches[key]
      }
      root.launches = next
    }
  }

  function launch(key) {
    var entry = DesktopEntries.byId(key)
    if (!entry) return
    var item = root.byKey[key]
    var next = Object.assign({}, root.launches)
    next[key] = { at: Date.now(), windows: item ? item.windows.length : 0 }
    root.launches = next
    if (root.appLibrary) {
      root.appLibrary.launch(entry.id, entry.name)
    } else if (entry.runInTerminal && entry.command && entry.command.length > 0) {
      Util.execArgv(["omarchy-launch-tui"].concat(entry.command))
    } else {
      Util.execArgv(["uwsm-app", "--", "gtk-launch", "--", entry.id + ".desktop"])
    }
  }

  function hyprAddress(window) {
    var address = String(window.address || "").trim()
    if (address && address.indexOf("0x") !== 0) address = "0x" + address
    return /^0x[0-9a-f]+$/i.test(address) ? address : ""
  }

  // Hides windows to the dock, as Super+M would with the stock dock on.
  // still: without Hyprland's own animation, as the dock draws the windows
  // flying into its icon.
  function minimize(windows, workspaceId, still) {
    var addresses = windows.map(root.hyprAddress).filter(function(address) { return address !== "" })
    if (addresses.length === 0 || !(workspaceId >= 1)) return
    Util.execArgv(["bash", root.minimizeScript].concat(still ? ["--no-anim"] : [], [String(workspaceId)], addresses))
  }

  readonly property string minimizeScript: String(Qt.resolvedUrl("scripts/minimize-windows")).replace(/^file:\/\//, "")

  // still: a hidden window comes back without Hyprland's own animation, as
  // the dock has drawn it growing out of its icon.
  // A window that comes to this workspace, or is already on it, is only
  // raised: it takes focus when the pointer moves onto it. One elsewhere is
  // focused, which is what takes Hyprland to its workspace.
  function bringForward(window, still) {
    var address = root.hyprAddress(window)
    if (!address) {
      window.toplevel.activate()
      return
    }
    var monitor = Hyprland.focusedMonitor
    var workspace = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
    if (window.minimized && !(workspace >= 1)) return
    var raise = window.minimized || window.workspaceId === workspace
    var args = ["bash", root.focusScript].concat(still ? ["--no-anim"] : [], raise ? ["--raise"] : [], [address])
    if (window.minimized) args.push(String(workspace))
    if (raise) {
      var raised = Object.assign({}, root.raised)
      raised[address] = true
      root.raised = raised
    }
    Util.execArgv(args)
  }

  // Windows the dock raised without focusing, by address. They count as in
  // front, so a second click hides them again, until focus moves anywhere.
  property var raised: ({})

  Connections {
    target: Hyprland
    function onActiveToplevelChanged() { root.raised = ({}) }
  }

  readonly property string focusScript: String(Qt.resolvedUrl("scripts/focus-window")).replace(/^file:\/\//, "")

  // icon: where the app's icon was clicked, from the dock's iconBox, for
  // its windows to fly into and out of.
  function activate(key, icon) {
    var item = root.byKey[key]
    if (!item || item.windows.length === 0) {
      root.launch(key)
      return
    }
    var monitor = Hyprland.focusedMonitor
    var workspaceId = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
    // As macOS's dock with minimize-on-click: the app in front hides, and a
    // hidden app comes back with every window it hid.
    var click = DockModel.clickAction(item.windows.map(function(window) {
      return { workspaceId: window.workspaceId, minimized: window.minimized, activated: window.activated,
        raised: !!root.raised[root.hyprAddress(window)] }
    }), workspaceId)
    var windows = click.windows.map(function(index) { return item.windows[index] })
    if (click.action === "hide") {
      // Hidden once each window is captured, so the picture takes its place.
      var flying = root.fly(key, windows, icon, true,
        function() { root.minimize(windows, workspaceId, true) }, null)
      if (!flying) root.minimize(windows, workspaceId)
      return
    }
    if (click.action === "restore") {
      // Each window comes back as its picture lands where it was.
      var growing = root.fly(key, windows, icon, false, null,
        function(window) { root.bringForward(window, true) })
      if (!growing) for (var i = 0; i < windows.length; i++) root.bringForward(windows[i])
      return
    }
    // X-Omarchy-Dock-Click in the app's entry can ask for a fresh window, or
    // only this workspace's, instead of any of the app's windows.
    var mode = root.appLibrary ? root.appLibrary.dockClickMode(key) : ""
    var index = DockModel.pickClickWindow(mode, item.windows, workspaceId)
    if (index < 0) root.launch(key)
    else root.bringForward(item.windows[index])
  }


  // ── Minimize / restore flights ──────────────────────────────────────────
  // As macOS's scale effect: a window hidden from the dock shrinks into its
  // icon, and comes back growing out of it. A still picture of the window
  // flies on an overlay while Hyprland hides or shows the window itself.

  // Where hidden windows were, by address, for them to grow back into.
  property var hiddenRects: ({})

  // A window's rectangle on a screen, from Hyprland's last report of it.
  function windowRect(window, screen) {
    var ipc = window.hypr ? window.hypr.lastIpcObject : null
    if (!ipc || !ipc.at || !ipc.size || !(ipc.size[0] > 0) || !(ipc.size[1] > 0)) return null
    return { x: ipc.at[0] - screen.x, y: ipc.at[1] - screen.y, width: ipc.size[0], height: ipc.size[1] }
  }

  function stageFor(screen) {
    var stages = flightStages.instances
    for (var i = 0; i < stages.length; i++) if (stages[i].screen === screen) return stages[i]
    return null
  }

  // Flies windows between their places and the icon. whenReady runs once
  // every picture is up, whenLanded(window) as each one lands. False when
  // nothing flies, and the caller acts at once instead.
  function fly(key, windows, icon, hiding, whenReady, whenLanded) {
    if (!icon || Style.reduceMotion) return false
    var stage = root.stageFor(icon.screen)
    if (!stage) return false
    var flights = []
    for (var i = 0; i < windows.length; i++) {
      var window = windows[i]
      var address = root.hyprAddress(window)
      var rect = hiding ? root.windowRect(window, icon.screen)
        : root.hiddenRects[address] || root.restingRect(window, icon.screen)
      if (!rect) continue
      if (hiding && address) root.hiddenRects[address] = rect
      var small = DockModel.fitRect(rect.width, rect.height, icon.rect)
      flights.push({ window: window, from: hiding ? rect : small, to: hiding ? small : rect })
    }
    if (flights.length === 0) return false
    var waiting = flights.length
    flights.forEach(function(flight) {
      stage.launch({
        source: flight.window.toplevel,
        iconSource: root.iconFor(key),
        hiding: hiding,
        from: flight.from,
        to: flight.to
      }, function() {
        waiting--
        if (waiting === 0 && whenReady) whenReady()
      }, function() {
        if (whenLanded) whenLanded(flight.window)
      })
    })
    // A window the picture could not be had for goes with the rest.
    if (!hiding && whenLanded) {
      var flown = flights.map(function(flight) { return flight.window })
      windows.forEach(function(window) { if (flown.indexOf(window) < 0) whenLanded(window) })
    }
    return true
  }

  // Where a hidden window the dock did not hide comes back to: its size on
  // the hidden workspace, centred on the screen.
  function restingRect(window, screen) {
    var rect = root.windowRect(window, screen)
    if (!rect) return null
    var width = Math.min(rect.width, screen.width * 0.9)
    var height = Math.min(rect.height, screen.height * 0.9)
    return { x: (screen.width - width) / 2, y: (screen.height - height) / 2, width: width, height: height }
  }

  Variants {
    id: flightStages
    model: Quickshell.screens

    PanelWindow {
      id: stage

      required property var modelData
      screen: modelData

      property int flights: 0
      // Shown once at start, so the first flight does not wait for the
      // window to be made.
      property bool warming: true

      visible: flights > 0 || warming
      color: "transparent"
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "pphat-omac-dock-flight"
      // Above every window but under the dock, which sits on the overlay
      // layer: a window flies into its icon, not over it, and the overlay
      // coming and going never stacks over the dock or the bar.
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      mask: Region {}

      Timer {
        running: stage.warming && stage.backingWindowVisible
        interval: 100
        onTriggered: stage.warming = false
      }

      function launch(props, onReady, onLanded) {
        props.stage = stage
        var flier = flierComponent.createObject(stageArea, props)
        if (!flier) {
          onReady()
          onLanded()
          return
        }
        stage.flights++
        flier.ready.connect(onReady)
        flier.landed.connect(onLanded)
        flier.finished.connect(function() { stage.flights-- })
      }

      Item { id: stageArea; anchors.fill: parent }
    }
  }

  Component {
    id: flierComponent

    Item {
      id: flier

      property var stage: null
      property var source: null
      property string iconSource: ""
      property bool hiding: true
      property var from: ({ x: 0, y: 0, width: 1, height: 1 })
      property var to: ({ x: 0, y: 0, width: 1, height: 1 })
      property real t: 0
      property bool started: false
      property bool settled: false

      signal ready()
      signal landed()
      signal finished()

      readonly property var at: DockModel.lerpRect(from, to, t)
      x: at.x
      y: at.y
      width: at.width
      height: at.height
      // Unseen until the picture is up, then fading a little as it shrinks.
      opacity: !started ? 0 : hiding ? 1 - 0.35 * t : 0.65 + 0.35 * t

      ScreencopyView {
        id: shot
        anchors.fill: parent
        captureSource: flier.source
        live: false
        paintCursor: false
        visible: hasContent
        onHasContentChanged: flier.tryBegin()
      }

      // Without a picture of the window, its app's icon flies instead.
      Image {
        anchors.fill: parent
        visible: !shot.hasContent
        source: flier.iconSource
        sourceSize: Qt.size(256, 256)
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
      }

      // The window waits for the overlay to be on screen before going, or
      // for a while at most.
      readonly property bool shown: !stage || stage.backingWindowVisible
      Timer { interval: 32; running: flier.shown; onTriggered: { flier.settled = true; flier.tryBegin() } }
      Timer { interval: 400; running: true; onTriggered: flier.begin() }

      function tryBegin() { if (settled && shot.hasContent) begin() }

      function begin() {
        if (started) return
        started = true
        ready()
        flight.start()
      }

      SequentialAnimation {
        id: flight
        NumberAnimation {
          target: flier
          property: "t"
          from: 0
          to: 1
          duration: Style.duration(flier.hiding ? 420 : 360)
          easing.type: flier.hiding ? Easing.InOutCubic : Easing.OutCubic
        }
        ScriptAction { script: flier.landed() }
        // Over the window shown again, until Hyprland has drawn it.
        PauseAnimation { duration: flier.hiding ? 0 : 60 }
        NumberAnimation { target: flier; property: "opacity"; to: 0; duration: Style.duration(flier.hiding ? 80 : 140) }
        ScriptAction {
          script: {
            flier.finished()
            flier.destroy()
          }
        }
      }
    }
  }

  // ── All apps ────────────────────────────────────────────────────────────
  // Loaded by URL: the shell's qs: scheme does not resolve a plugin's sibling
  // files as types, so `AppGrid {}` would fail to load the whole dock.
  Loader {
    id: appGridLoader
    source: Qt.resolvedUrl("AppGrid.qml")
    onLoaded: item.dock = root
  }

  readonly property var appGrid: appGridLoader.item

  function openApps() { if (root.appGrid) root.appGrid.open() }
  function toggleApps() { if (root.appGrid) root.appGrid.toggle() }

  // `omarchy-shell pphat.omac-dock apps` opens or closes the grid, for a
  // keybinding.
  ShellIpc {
    target: root.pluginId
    function apps(): void { root.toggleApps() }
  }

  // ── Moving the dock ─────────────────────────────────────────────────────
  // While the apps button is dragged: the screen it is on, the edge it would
  // land on, and the dock's size, for the outline that previews the move.
  property var moveScreen: null
  property string moveEdge: ""
  property real moveLength: 0
  property real moveThickness: 0

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: preview

      required property var modelData
      screen: modelData

      readonly property string edge: root.moveEdge
      readonly property bool edgeVertical: edge === "left" || edge === "right"

      visible: root.moveScreen === modelData && edge !== ""
      color: "transparent"
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "pphat-omac-dock-preview"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      // Every click goes through.
      mask: Region {}

      Rectangle {
        readonly property real along: Math.round(((preview.edgeVertical ? preview.height : preview.width) - root.moveLength) / 2)
        x: DockModel.placeX(preview.edge, along, root.edgeGap, root.moveThickness, preview.width)
        y: DockModel.placeY(preview.edge, along, root.edgeGap, root.moveThickness, preview.height)
        width: preview.edgeVertical ? root.moveThickness : root.moveLength
        height: preview.edgeVertical ? root.moveLength : root.moveThickness
        radius: Math.round(root.moveThickness * 0.32)
        color: Util.alpha(Commons.Color.accent, 0.18)
        border.width: Style.normalBorderWidth
        border.color: Commons.Color.accent
      }
    }
  }

  // ── One dock per screen ─────────────────────────────────────────────────
  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: win

      required property var modelData
      screen: modelData

      readonly property string position: root.position
      readonly property bool vertical: root.vertical

      // Lays a box out along the dock's edge: along is its offset along the
      // edge, across its distance in from it. Every edge shares one layout.
      function px(along, across, acrossSize, width) { return DockModel.placeX(win.position, along, across, acrossSize, width) }
      function py(along, across, acrossSize, height) { return DockModel.placeY(win.position, along, across, acrossSize, height) }

      // Icons grow and press away from the edge.
      readonly property int popOrigin: position === "top" ? Item.Top
        : position === "left" ? Item.Left
        : position === "right" ? Item.Right
        : Item.Bottom

      readonly property real shelfDepth: root.iconSize + root.pad * 2
      readonly property real bodyLength: vertical ? body.height : body.width
      readonly property real rowLength: vertical ? row.height : row.width

      anchors {
        top: position !== "bottom"
        bottom: position !== "top"
        left: position !== "right"
        right: position !== "left"
      }
      // Room for the swollen icons and their name, or for the menu and its
      // submenu inward of the shelf, whichever needs more. Beside a vertical
      // dock the menu and submenu stand side by side.
      readonly property int depth: Math.ceil(root.edgeGap + shelfDepth + (vertical
        ? Math.max(root.iconSize * root.magnifyMax + Style.space(260), Style.space(200) * 2 + 24)
        : Math.max(root.iconSize * root.magnifyMax + 64, Style.spacing.popupRowHeight * 5 + Style.spacing.sm * 2 + 24)))
      implicitWidth: vertical ? depth : 0
      implicitHeight: vertical ? 0 : depth
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "pphat-omac-dock"
      // Over the flights' overlay, which is on the top layer, so windows
      // fly under the shelf into their icons.
      WlrLayershell.layer: WlrLayer.Overlay

      mask: Region {
        item: hitArea
        Region { item: menu.visible ? menu : null }
        Region { item: submenu.visible ? submenu : null }
      }

      // ── Fullscreen ──
      // A fullscreen window (Hyprland mode 2 or 3) on this screen's workspace
      // covers the dock entirely: no shelf and no edge strip to trip over in
      // a game or a video.
      readonly property var monitor: Hyprland.monitorFor(screen)
      readonly property int workspaceId: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
      readonly property bool covered: {
        var toplevels = Hyprland.toplevels.values
        for (var i = 0; i < toplevels.length; i++) {
          var toplevel = toplevels[i]
          if (!toplevel.workspace || toplevel.workspace.id !== workspaceId) continue
          var ipc = toplevel.lastIpcObject
          if (ipc && ipc.fullscreen >= 2) return true
        }
        return false
      }
      onCoveredChanged: if (covered) { resetMenu(); endMove(); endDrag(); revealed = false }

      // ── Visibility ──
      // Whether the workspace has a window on it. One minimized to the dock
      // waits on a workspace of its own, so it does not count.
      readonly property bool occupied: {
        var toplevels = Hyprland.toplevels.values
        for (var i = 0; i < toplevels.length; i++) {
          if (toplevels[i].workspace && toplevels[i].workspace.id === workspaceId) return true
        }
        return false
      }
      readonly property bool present: root.visibility !== "off"
      // Out always, out until the workspace has a window, or out only while
      // the pointer is at the edge.
      readonly property bool autohide: root.visibility === "hidden" || (root.visibility === "first-app" && occupied)
      onAutohideChanged: revealed = false

      // ── Menu ──
      // The slot a right-click opened the menu for: an app, or the apps
      // button, whose menu holds the dock's settings. Each setting opens its
      // choices in a submenu beside it, on hover as a menu bar's do.
      property string menuKey: ""
      property int menuIndex: -1
      readonly property bool menuOpen: menuKey !== ""
      readonly property bool settingsMenu: menuKey === root.appsKey
      property string openSubmenu: ""
      // Whether the submenu opens on the near side of the menu, for the
      // rows' marks to point that way.
      readonly property bool submenuBefore: submenu.x < menu.x

      function openMenu(key, index) {
        win.openSubmenu = ""
        win.menuKey = key
        win.menuIndex = index
        if (key === root.appsKey) win.readLayout()
      }

      function resetMenu() {
        win.menuKey = ""
        win.menuIndex = -1
        win.openSubmenu = ""
      }

      function closeMenu() {
        win.resetMenu()
        if (!win.pointerInside) hideTimer.restart()
      }

      // The layout of the workspace being looked at, read as its menu opens.
      property string layoutMode: ""

      function readLayout() {
        win.layoutMode = ""
        if (win.workspaceId < 1 || layoutProc.running) return
        layoutProc.command = ["omarchy-hyprland-workspace-layout-current", String(win.workspaceId)]
        layoutProc.running = true
      }

      Process {
        id: layoutProc
        stdout: StdioCollector {
          onStreamFinished: win.layoutMode = text.trim()
        }
      }

      // The layout picked here goes to the workspace the dock is on and
      // becomes the default every workspace uses, as the stock dock's does.
      // The layout commands act on the focused workspace, so a choice on
      // another screen's dock focuses that screen first. The default is saved
      // only when it changes, as saving it reloads Hyprland.
      function setLayout(mode) {
        var command = "omarchy-hyprland-workspace-layout-toggle " + mode
          + " && if [[ $(omarchy-hyprland-workspace-layout-default) != \"" + mode + "\" ]]; then omarchy-hyprland-workspace-layout-default " + mode + "; fi"
        if (win.monitor && !win.monitor.focused)
          command = "hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ monitor = \"" + win.monitor.name + "\" })") + " >/dev/null && { " + command + "; }"
        Util.execDetached(command)
      }

      // ── Moving ──
      // The apps button dragged toward another edge moves the dock there.
      property bool movingDock: false
      // A dock that has just moved stays out a moment, auto-hide or not, so
      // it is seen to have arrived rather than vanishing as it lands.
      property bool holdOpen: false

      Timer {
        id: holdTimer
        interval: 1000
        onTriggered: {
          win.holdOpen = false
          if (!win.pointerInside) hideTimer.restart()
        }
      }

      function moveTo(edge) {
        win.holdOpen = true
        holdTimer.restart()
        root.saveSetting("position", edge)
      }

      // Where this window sits on its screen, against its edge.
      function origin() {
        return Qt.point(win.position === "right" ? win.screen.width - win.width : 0,
          win.position === "bottom" ? win.screen.height - win.height : 0)
      }

      // An icon's square on its screen, for windows to fly into and out of.
      function iconBox(item) {
        var centre = item.mapToItem(null, item.width / 2, item.height / 2)
        var at = win.origin()
        var size = item.width
        return {
          screen: win.screen,
          rect: { x: at.x + centre.x - size / 2, y: at.y + centre.y - size / 2, width: size, height: size }
        }
      }

      // The edge nearest the pointer (given in window coordinates), shown by
      // the outline that previews the move.
      function trackMove(point) {
        var at = win.origin()
        root.moveScreen = win.screen
        root.moveLength = shelf.alongSize
        root.moveThickness = win.shelfDepth
        root.moveEdge = DockModel.nearestEdge(at.x + point.x, at.y + point.y, win.screen.width, win.screen.height, root.barEdge)
      }

      function endMove() {
        win.movingDock = false
        root.moveEdge = ""
        root.moveScreen = null
      }

      // ── Reveal ──
      property bool revealed: false
      readonly property bool pointerInside: bodyHover.hovered
      readonly property bool out: present && !covered && (!autohide || revealed || menuOpen || movingDock || holdOpen || dragging)

      // Leaving the dock closes its menu too: as a layer surface it never
      // hears of clicks elsewhere.
      Timer {
        id: hideTimer
        interval: 450
        onTriggered: {
          if (win.pointerInside || win.movingDock || win.holdOpen || win.dragging) return
          win.resetMenu()
          if (win.autohide) win.revealed = false
        }
      }
      onPointerInsideChanged: {
        if (pointerInside) {
          win.revealed = true
          hideTimer.stop()
          // Fresh window places, for a click to fly them from.
          Hyprland.refreshToplevels()
        }
        else hideTimer.restart()
      }

      // How far the shelf is slid past the edge.
      property real slide: out ? 0 : shelfDepth + root.edgeGap + 8
      Behavior on slide {
        NumberAnimation {
          duration: Style.duration(win.out ? 260 : 170)
          easing.type: win.out ? Easing.OutBack : Easing.OutCubic
          easing.overshoot: 1.1
        }
      }

      // ── Hover / magnify ──
      // Icons rest while the menu is open, so it stays over its own icon, and
      // while an app is dragged, so the slots it passes are where they rest.
      property real hoverAmount: pointerInside && out && !menuOpen && !movingDock && !dragging ? 1 : 0
      Behavior on hoverAmount {
        NumberAnimation { duration: Style.duration(hoverAmount > 0.5 ? 140 : 200); easing.type: Easing.OutCubic }
      }
      property real pointerAlong: -1
      readonly property real restStart: (win.bodyLength - root.restRowWidth) / 2

      function magnifyAt(index, key) {
        if (root.isSeparator(key) || win.hoverAmount <= 0 || win.pointerAlong < 0) return 1
        var center = win.restStart + root.restCenter(index)
        var d = Math.abs(win.pointerAlong - center)
        var reach = (root.iconSize + root.gap) * root.magnifyReach
        if (d >= reach) return 1
        var t = Math.cos((d / reach) * Math.PI / 2)
        return 1 + root.magnifyMax * t * t * win.hoverAmount
      }

      // ── Reordering ──
      // The app being dragged along the dock, where the pointer has it, and
      // the place among the apps it would land in. Indices count apps only.
      property string dragKey: ""
      property int dragFrom: -1
      property int dropTo: -1
      property real dragAlong: 0
      readonly property bool dragging: dragKey !== ""

      function appCenter(appIndex) {
        return win.restStart + root.restCenter(root.appSlots[appIndex])
      }

      function nearestApp(along) {
        var best = -1
        var bestDistance = Infinity
        for (var i = 0; i < root.appSlots.length; i++) {
          var distance = Math.abs(win.appCenter(i) - along)
          if (distance < bestDistance) { best = i; bestDistance = distance }
        }
        return best
      }

      // How far a slot is moved off its own place: the dragged app follows
      // the pointer, and the apps it passes step into the next slot over,
      // separators and all.
      function shiftFor(appIndex, lifted) {
        if (!win.dragging || appIndex < 0) return 0
        if (lifted) return win.dragAlong - win.appCenter(appIndex)
        return win.appCenter(DockModel.shiftedIndex(appIndex, win.dragFrom, win.dropTo)) - win.appCenter(appIndex)
      }

      function endDrag() {
        win.dragKey = ""
        win.dragFrom = -1
        win.dropTo = -1
        if (!win.pointerInside) hideTimer.restart()
      }

      Item {
        id: body
        anchors.fill: parent

        // Only this area takes the pointer, with the menus: a strip along the
        // edge while tucked away, the shelf and the room inward of it for
        // swollen icons while out. Under a fullscreen window it takes nothing.
        Item {
          id: hitArea
          readonly property real acrossSize: win.covered || !win.present ? 0
            : win.out ? root.edgeGap + win.shelfDepth + root.iconSize * root.magnifyMax * win.hoverAmount + 24
            : 2
          readonly property real along: win.out ? shelf.along - 24 : 0
          readonly property real alongSize: win.out ? shelf.alongSize + 48 : win.bodyLength
          x: win.px(along, 0, acrossSize, body.width)
          y: win.py(along, 0, acrossSize, body.height)
          width: win.vertical ? acrossSize : alongSize
          height: win.vertical ? alongSize : acrossSize
        }

        HoverHandler {
          id: bodyHover
          onPointChanged: win.pointerAlong = win.vertical ? point.position.y : point.position.x
        }

        // ── Shelf ──
        Rectangle {
          id: shelf
          readonly property real alongSize: win.rowLength + root.pad * 2
          readonly property real along: Math.round((win.bodyLength - alongSize) / 2)
          x: win.px(along, root.edgeGap - win.slide, win.shelfDepth, body.width)
          y: win.py(along, root.edgeGap - win.slide, win.shelfDepth, body.height)
          width: win.vertical ? win.shelfDepth : alongSize
          height: win.vertical ? alongSize : win.shelfDepth
          radius: Math.round(win.shelfDepth * 0.32)
          color: Util.alpha(Commons.Color.background, 0.55)
          border.width: 1
          border.color: Util.alpha(Commons.Color.foreground, 0.14)
          // Dimmed while the dock is dragged to another edge.
          opacity: !win.out ? 0 : win.movingDock ? 0.45 : 1
          Behavior on opacity { NumberAnimation { duration: Style.duration(win.out ? 160 : 220); easing.type: Easing.OutCubic } }

          // A sheen across it, like light catching frosted glass.
          Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: parent.radius - 1
            gradient: Gradient {
              orientation: win.vertical ? Gradient.Horizontal : Gradient.Vertical
              GradientStop { position: 0.0; color: Util.alpha(Commons.Color.foreground, 0.10) }
              GradientStop { position: 0.45; color: Util.alpha(Commons.Color.foreground, 0.02) }
              GradientStop { position: 1.0; color: "transparent" }
            }
          }
        }

        // ── Icons ──
        Grid {
          id: row
          columns: win.vertical ? 1 : Math.max(1, slotModel.count)
          readonly property real along: Math.round((win.bodyLength - win.rowLength) / 2)
          x: win.px(along, root.edgeGap - win.slide + root.pad, root.iconSize, body.width)
          y: win.py(along, root.edgeGap - win.slide + root.pad, root.iconSize, body.height)
          opacity: shelf.opacity

          Repeater {
            model: slotModel

            delegate: Item {
              id: slot

              required property int index
              required property string key
              readonly property bool isSeparator: root.isSeparator(key)
              readonly property bool isApps: key === root.appsKey
              readonly property var item: root.byKey[key] || null
              readonly property bool running: !!item && item.windows.length > 0
              readonly property bool focused: {
                if (!item) return false
                for (var i = 0; i < item.windows.length; i++) if (item.windows[i].activated) return true
                return false
              }
              readonly property bool launching: !isSeparator && root.launches[key] !== undefined && root.isLaunching(key)
              readonly property real mag: win.magnifyAt(index, key)
              readonly property real size: root.iconSize * mag
              readonly property bool hovered: mouse.containsMouse && !isSeparator
              readonly property real alongSize: isSeparator ? root.restWidth(key) : size + root.gap
              readonly property int appIndex: root.appSlots.indexOf(index)
              readonly property bool lifted: win.dragging && win.dragKey === key
              // Apps step aside smoothly; the dragged one sticks to the pointer.
              // The drop reorders the slots in the same frame as the shifts
              // clear, so nothing slides back.
              property real displayedShift: win.shiftFor(appIndex, lifted)
              Behavior on displayedShift {
                enabled: win.dragging && !slot.lifted
                NumberAnimation { duration: Style.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
              }

              z: lifted ? 5 : 0
              transform: Translate {
                x: win.vertical ? 0 : slot.displayedShift
                y: win.vertical ? slot.displayedShift : 0
              }

              width: win.vertical ? root.iconSize : alongSize
              height: win.vertical ? alongSize : root.iconSize

              // Separator between pinned and other running apps, and before
              // the apps button.
              Rectangle {
                visible: slot.isSeparator
                width: win.vertical ? root.iconSize * 0.8 : 1
                height: win.vertical ? 1 : root.iconSize * 0.8
                anchors.centerIn: parent
                color: Util.alpha(Commons.Color.foreground, 0.25)
              }

              // Bounce height while launching.
              property real bounce: 0
              SequentialAnimation {
                running: slot.launching && !Style.reduceMotion
                loops: Animation.Infinite
                onRunningChanged: if (!running) settle.restart()
                NumberAnimation { target: slot; property: "bounce"; to: root.iconSize * 0.45; duration: Style.duration(260); easing.type: Easing.OutQuad }
                NumberAnimation { target: slot; property: "bounce"; to: 0; duration: Style.duration(260); easing.type: Easing.InQuad }
                PauseAnimation { duration: Style.duration(80) }
              }
              NumberAnimation { id: settle; target: slot; property: "bounce"; to: 0; duration: Style.duration(160); easing.type: Easing.OutCubic }

              // A tap gives a little, so a click is felt.
              // A lifted app grows a little instead.
              property real press: slot.lifted ? 1.12 : mouse.pressed && !win.movingDock ? 0.88 : 1
              Behavior on press { NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }

              // Where the icon sits in the slot: centred along it, standing on
              // the edge side, lifted by the bounce.
              readonly property real iconAlong: (slot.alongSize - slot.size) / 2

              Image {
                id: icon
                visible: !slot.isSeparator && !slot.isApps
                width: slot.size
                height: slot.size
                x: win.px(slot.iconAlong, slot.bounce, slot.size, slot.width)
                y: win.py(slot.iconAlong, slot.bounce, slot.size, slot.height)
                source: visible ? root.iconFor(slot.key) : ""
                sourceSize: Qt.size(root.iconSize * 2, root.iconSize * 2)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
                mipmap: true
                scale: slot.press
                transformOrigin: win.popOrigin
                opacity: slot.press < 1 ? 0.8 : 1
              }

              // The apps button: a grid of app squares reads as "all apps" in
              // any icon theme. Drawn rather than taken from a font, so its
              // edges stay crisp and it swells like the icons beside it.
              Item {
                visible: slot.isApps
                width: slot.size
                height: slot.size
                x: win.px(slot.iconAlong, slot.bounce, slot.size, slot.width)
                y: win.py(slot.iconAlong, slot.bounce, slot.size, slot.height)
                scale: slot.press
                transformOrigin: win.popOrigin
                opacity: slot.press < 1 ? 0.8 : 1

                Rectangle {
                  anchors.fill: parent
                  anchors.margins: parent.width * 0.04
                  radius: width * 0.24
                  color: Util.alpha(Commons.Color.foreground, 0.10)
                  border.width: 1
                  border.color: Util.alpha(Commons.Color.foreground, 0.16)
                }

                Grid {
                  readonly property real square: Math.round(slot.size * 0.16 * Screen.devicePixelRatio) / Screen.devicePixelRatio
                  anchors.centerIn: parent
                  columns: 3
                  spacing: Math.round(slot.size * 0.07)

                  Repeater {
                    model: 9

                    delegate: Rectangle {
                      width: parent.square
                      height: parent.square
                      radius: Math.max(1, Math.round(parent.square * 0.25))
                      color: Commons.Color.foreground
                    }
                  }
                }
              }

              // Running dot, between the icon and the edge.
              Rectangle {
                readonly property real dotGap: Math.max(1, (root.pad - width) / 2 - 2)
                visible: slot.running
                width: slot.focused ? 6 : 4
                height: width
                radius: width / 2
                x: win.px((slot.alongSize - width) / 2, -(dotGap + width), width, slot.width)
                y: win.py((slot.alongSize - width) / 2, -(dotGap + width), width, slot.height)
                color: slot.focused ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.75)
                Behavior on width { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
              }

              // Name label inward of the hovered icon.
              Rectangle {
                id: label
                readonly property bool shown: slot.hovered && win.hoverAmount > 0.5 && !win.menuOpen
                readonly property real alongSize: win.vertical ? height : width
                readonly property real acrossSize: win.vertical ? width : height
                readonly property real across: slot.bounce + slot.size + 10 - (shown ? 0 : 4)
                width: labelText.width + 20
                height: labelText.implicitHeight + 10
                radius: height / 2
                x: win.px((slot.alongSize - alongSize) / 2, across, acrossSize, slot.width)
                y: win.py((slot.alongSize - alongSize) / 2, across, acrossSize, slot.height)
                color: Util.alpha(Commons.Color.background, 0.85)
                border.width: 1
                border.color: Util.alpha(Commons.Color.foreground, 0.15)
                opacity: shown ? 1 : 0
                scale: shown ? 1 : 0.96
                z: 10
                Behavior on opacity { NumberAnimation { duration: Style.duration(label.shown ? 160 : 100); easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }

                Text {
                  id: labelText
                  anchors.centerIn: parent
                  width: Math.min(implicitWidth, Style.space(240))
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  text: slot.isSeparator ? "" : root.nameFor(slot.key)
                  color: Commons.Color.foreground
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                }
              }

              // The icon and the padding between it and the edge.
              MouseArea {
                id: mouse
                readonly property real acrossSize: slot.size + slot.bounce + root.pad
                property point pressPoint
                property bool dragged: false

                enabled: !slot.isSeparator
                x: win.px(0, -root.pad, acrossSize, slot.width)
                y: win.py(0, -root.pad, acrossSize, slot.height)
                width: win.vertical ? acrossSize : slot.alongSize
                height: win.vertical ? slot.alongSize : acrossSize
                hoverEnabled: true
                cursorShape: (win.movingDock && slot.isApps) || slot.lifted ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton

                // A drag dropped away from the button is followed by no click
                // to clear its mark, so any press outside a drag starts clean.
                // Points are kept in window coordinates: magnification moves
                // the slot under a still pointer.
                onPressed: function(event) {
                  if (!win.movingDock) mouse.dragged = false
                  if (event.button === Qt.LeftButton) mouse.pressPoint = mouse.mapToItem(win.contentItem, event.x, event.y)
                }

                // Past a short way from where it was pressed, a press is a
                // drag rather than a click: on the apps button it moves the
                // whole dock, on an app it moves the app along the dock.
                onPositionChanged: function(event) {
                  if (!(mouse.pressedButtons & Qt.LeftButton)) return
                  var point = mouse.mapToItem(win.contentItem, event.x, event.y)
                  if (slot.isApps) {
                    if (!win.movingDock) {
                      if (Math.hypot(point.x - mouse.pressPoint.x, point.y - mouse.pressPoint.y) < Style.space(6)) return
                      win.resetMenu()
                      mouse.dragged = true
                      win.movingDock = true
                    }
                    win.trackMove(point)
                    return
                  }
                  if (slot.appIndex < 0) return
                  var along = win.vertical ? point.y : point.x
                  if (!win.dragging) {
                    var pressAlong = win.vertical ? mouse.pressPoint.y : mouse.pressPoint.x
                    if (Math.abs(along - pressAlong) < Style.space(6)) return
                    win.resetMenu()
                    mouse.dragged = true
                    win.dragFrom = slot.appIndex
                    win.dropTo = slot.appIndex
                    win.dragKey = slot.key
                  }
                  if (!slot.lifted) return
                  win.dragAlong = along
                  win.dropTo = win.nearestApp(along)
                }

                onReleased: function(event) {
                  if (event.button !== Qt.LeftButton) return
                  if (slot.lifted) {
                    var key = win.dragKey
                    var from = win.dragFrom
                    var to = win.dropTo
                    // Reordered before the shifts clear, in one frame.
                    if (to >= 0 && to !== from) root.moveApp(key, to)
                    win.endDrag()
                    return
                  }
                  if (!win.movingDock) return
                  win.trackMove(mouse.mapToItem(win.contentItem, event.x, event.y))
                  var edge = root.moveEdge
                  win.endMove()
                  if (edge && edge !== win.position) win.moveTo(edge)
                  else if (!win.pointerInside) hideTimer.restart()
                }

                onCanceled: {
                  if (slot.lifted) win.endDrag()
                  if (win.movingDock) win.endMove()
                }

                onClicked: function(event) {
                  // A drag ends in a release over the button, which is not a
                  // click on it.
                  if (mouse.dragged) {
                    mouse.dragged = false
                    return
                  }
                  if (event.button === Qt.RightButton) {
                    if (win.menuKey === slot.key) win.closeMenu()
                    else win.openMenu(slot.key, slot.index)
                    return
                  }
                  win.closeMenu()
                  if (slot.isApps) root.openApps()
                  else if (event.button === Qt.MiddleButton) root.launch(slot.key)
                  else root.activate(slot.key, win.iconBox(icon))
                }
              }
            }
          }
        }

        // ── Menu ──
        // Opens inward of the right-clicked icon, which rests while it is open.
        Rectangle {
          id: menu

          readonly property var item: win.menuOpen && !win.settingsMenu ? (root.byKey[win.menuKey] || null) : null
          readonly property bool hasEntry: win.menuOpen && !win.settingsMenu && !!DesktopEntries.byId(win.menuKey)
          readonly property bool running: !!item && item.windows.length > 0
          readonly property bool isPinned: win.menuOpen && root.isPinned(win.menuKey)
          readonly property real anchorAlong: win.restStart + root.restCenter(win.menuIndex)
          readonly property real alongSize: win.vertical ? height : width
          readonly property real acrossSize: win.vertical ? width : height
          readonly property real along: Math.max(8, Math.min(win.bodyLength - alongSize - 8, anchorAlong - alongSize / 2))
          readonly property real across: root.edgeGap + win.shelfDepth + 8

          visible: win.menuOpen && win.out
          width: Math.max(Style.space(140), positionRow.contentWidth, layoutRow.contentWidth, visibilityRow.contentWidth,
            cornersRow.contentWidth, newRow.contentWidth, pinRow.contentWidth, quitRow.contentWidth) + Style.spacing.sm * 2
          height: menuColumn.implicitHeight + Style.spacing.sm * 2
          x: Math.round(win.px(along, across, acrossSize, body.width))
          y: Math.round(win.py(along, across, acrossSize, body.height))
          z: 20
          radius: Style.cornerRadius
          color: Commons.Color.popups.background
          border.width: Style.normalBorderWidth
          border.color: Commons.Color.popups.border

          opacity: visible ? 1 : 0
          scale: visible ? 1 : 0.97
          transformOrigin: win.popOrigin
          Behavior on opacity { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
          Behavior on scale { NumberAnimation { duration: Style.duration(140); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

          Column {
            id: menuColumn
            x: Style.spacing.sm
            y: Style.spacing.sm
            width: menu.width - Style.spacing.sm * 2

            // The apps button's menu: the dock's settings.
            PopupMenuRow {
              id: positionRow
              visible: win.settingsMenu
              text: strings.t("menu.position")
              submenu: true
              submenuBefore: win.submenuBefore
              highlighted: win.openSubmenu === "position"
              onHoveredChanged: if (hovered) win.openSubmenu = "position"
              onTriggered: win.openSubmenu = "position"
            }

            PopupMenuRow {
              id: layoutRow
              visible: win.settingsMenu
              text: strings.t("menu.layout")
              submenu: true
              submenuBefore: win.submenuBefore
              highlighted: win.openSubmenu === "layout"
              onHoveredChanged: if (hovered) win.openSubmenu = "layout"
              onTriggered: win.openSubmenu = "layout"
            }

            PopupMenuRow {
              id: visibilityRow
              visible: win.settingsMenu
              text: strings.t("menu.visibility")
              submenu: true
              submenuBefore: win.submenuBefore
              highlighted: win.openSubmenu === "visibility"
              onHoveredChanged: if (hovered) win.openSubmenu = "visibility"
              onTriggered: win.openSubmenu = "visibility"
            }

            PopupMenuRow {
              id: cornersRow
              visible: win.settingsMenu
              text: strings.t("menu.roundCorners")
              checked: root.roundCorners
              onHoveredChanged: if (hovered) win.openSubmenu = ""
              onTriggered: {
                var round = !root.roundCorners
                win.closeMenu()
                root.saveSetting("windowCorners", round ? "rounded" : "theme")
              }
            }

            // An app's menu.
            PopupMenuRow {
              id: newRow
              visible: menu.hasEntry && menu.running
              text: strings.t("menu.newWindow")
              onTriggered: {
                var key = win.menuKey
                win.closeMenu()
                root.launch(key)
              }
            }

            PopupMenuRow {
              id: pinRow
              visible: menu.hasEntry
              text: menu.isPinned ? strings.t("menu.removeFromDock") : strings.t("menu.keepInDock")
              onTriggered: {
                var key = win.menuKey
                var pin = !menu.isPinned
                win.closeMenu()
                root.setPinned(key, pin)
              }
            }

            PopupMenuRow {
              id: quitRow
              visible: menu.running
              text: strings.t("menu.quit")
              onTriggered: {
                var key = win.menuKey
                win.closeMenu()
                root.quit(key)
              }
            }
          }
        }

        // ── Submenu ──
        // Beside the menu, away from a side dock, with its first row level
        // with the row that opened it as far as the room allows. It overlaps
        // the menu by a border, so the two share one edge.
        Rectangle {
          id: submenu

          readonly property Item row: win.openSubmenu === "position" ? positionRow
            : win.openSubmenu === "layout" ? layoutRow
            : win.openSubmenu === "visibility" ? visibilityRow
            : null
          readonly property real widest: {
            var widest = 0
            for (var i = 0; i < submenuColumn.children.length; i++) {
              var choice = submenuColumn.children[i]
              if (choice.visible && choice.contentWidth > widest) widest = choice.contentWidth
            }
            return widest
          }
          readonly property real after: menu.x + menu.width - Style.normalBorderWidth
          readonly property real before: menu.x - width + Style.normalBorderWidth
          readonly property real low: win.position === "top" ? root.edgeGap + win.shelfDepth + 8 : 8
          readonly property real high: win.position === "bottom" ? body.height - root.edgeGap - win.shelfDepth - 8 - height : body.height - height - 8

          visible: menu.visible && win.settingsMenu && !!row
          width: Math.max(Style.space(140), Math.ceil(widest)) + Style.spacing.sm * 2
          height: submenuColumn.implicitHeight + Style.spacing.sm * 2
          x: Math.round(win.position === "left" ? after
            : win.position === "right" ? before
            : after + width <= body.width - 8 ? after : before)
          y: Math.round(Math.max(low, Math.min(high, menu.y + (row ? row.y : 0))))
          z: 21
          radius: Style.cornerRadius
          color: Commons.Color.popups.background
          border.width: Style.normalBorderWidth
          border.color: Commons.Color.popups.border

          Column {
            id: submenuColumn
            x: Style.spacing.sm
            y: Style.spacing.sm
            width: submenu.width - Style.spacing.sm * 2

            // The bar's edge is no place for the dock, so it isn't offered.
            Repeater {
              model: [["top", "position.top"], ["bottom", "position.bottom"], ["left", "position.left"], ["right", "position.right"]]

              delegate: PopupMenuRow {
                required property var modelData

                visible: win.openSubmenu === "position" && modelData[0] !== root.barEdge
                text: strings.t(modelData[1])
                checked: win.position === modelData[0]
                onTriggered: {
                  var edge = modelData[0]
                  win.closeMenu()
                  if (edge !== win.position) win.moveTo(edge)
                }
              }
            }

            Repeater {
              model: [["dwindle", "layout.tiling"], ["floating", "layout.floating"], ["scrolling", "layout.scrolling"]]

              delegate: PopupMenuRow {
                required property var modelData

                visible: win.openSubmenu === "layout"
                text: strings.t(modelData[1])
                checked: win.layoutMode !== "" && win.layoutMode === modelData[0]
                onTriggered: {
                  var mode = modelData[0]
                  win.closeMenu()
                  win.setLayout(mode)
                }
              }
            }

            Repeater {
              model: [["always", "visibility.always"], ["first-app", "visibility.firstApp"], ["hidden", "visibility.hidden"]]

              delegate: PopupMenuRow {
                required property var modelData

                visible: win.openSubmenu === "visibility"
                text: strings.t(modelData[1])
                checked: root.visibility === modelData[0]
                onTriggered: {
                  var value = modelData[0]
                  win.closeMenu()
                  root.saveSetting("visibility", value)
                }
              }
            }
          }
        }
      }
    }
  }
}
