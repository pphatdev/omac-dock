// The dock's state that does not need Quickshell: where it sits, which apps it
// shows, and which window a click brings forward.

var POSITIONS = ["top", "bottom", "left", "right"]

function normalizePosition(value) {
  var position = String(value || "").trim().toLowerCase()
  return POSITIONS.indexOf(position) >= 0 ? position : "bottom"
}

// When the dock is out: always, until the workspace has a window, only while
// the pointer is at its edge, or never. A config from before this setting said
// autohide instead, which hid it always.
var VISIBILITIES = ["always", "first-app", "hidden", "off"]

function normalizeVisibility(value, autohide) {
  var visibility = String(value || "").trim().toLowerCase()
  if (VISIBILITIES.indexOf(visibility) >= 0) return visibility
  return autohide === true ? "hidden" : "first-app"
}

// Whether Omarchy's stock dock is out: the user's `dock` settings, else the
// defaults'. This dock replaces it, so it turns it off while it runs.
function stockDockShown(dockConfig, defaultsConfig) {
  var config = dockConfig && (dockConfig.visibility !== undefined || dockConfig.autohide !== undefined) ? dockConfig
    : (defaultsConfig || {})
  return normalizeVisibility(config.visibility, config.autohide) !== "off"
}

// The screen edge a point is closest to, for the dock dragged by its apps
// button. The bar's edge is left out: the dock would sit on top of the bar.
function nearestEdge(x, y, width, height, excluded) {
  var distances = { left: x, right: width - x, top: y, bottom: height - y }
  var best = ""
  for (var i = 0; i < POSITIONS.length; i++) {
    var edge = POSITIONS[i]
    if (edge === excluded) continue
    if (!best || distances[edge] < distances[best]) best = edge
  }
  return best
}

function isVertical(position) {
  var normalized = normalizePosition(position)
  return normalized === "left" || normalized === "right"
}

// The edges the dock can be put on: every one but the bar's.
function edgesFor(barEdge) {
  return POSITIONS.filter(function(edge) { return edge !== barEdge })
}

// The saved position, unless the bar has since taken that edge: the dock then
// sits on the opposite one.
function usablePosition(value, barEdge) {
  var position = normalizePosition(value)
  if (position !== barEdge) return position
  return { top: "bottom", bottom: "top", left: "right", right: "left" }[position]
}

// Where a box sits in a container laid along the dock's edge. along is its
// offset along the edge, across its distance in from the edge, and
// acrossSize its depth. The same layout serves every edge this way.
function placeX(position, along, across, acrossSize, width) {
  if (position === "left") return across
  if (position === "right") return width - across - acrossSize
  return along
}

function placeY(position, along, across, acrossSize, height) {
  if (position === "top") return across
  if (position === "bottom") return height - across - acrossSize
  return along
}

// This plugin's own entry in shell.json's plugins list, where its settings
// live: the stock dock's `dock` section is not ours to change, since
// `dock.visibility: "off"` is what keeps the stock dock away.
function pluginEntry(config, id) {
  var list = config && Array.isArray(config.plugins) ? config.plugins : []
  for (var i = 0; i < list.length; i++) {
    if (list[i] && list[i].id === id) return list[i]
  }
  return {}
}

// The apps the grid shows: every entry meant for a menu, once each, by name,
// narrowed to those whose name, generic name, keywords or id hold every word
// of the query. Entries are { id, name, genericName, keywords, noDisplay }.
function gridApps(entries, query) {
  var words = String(query || "").toLowerCase().split(/\s+/).filter(function(word) { return word.length > 0 })
  var seen = {}
  var out = []
  for (var i = 0; i < (entries || []).length; i++) {
    var entry = entries[i]
    if (!entry || !entry.id || entry.noDisplay || seen[entry.id]) continue
    seen[entry.id] = true
    var haystack = [entry.name, entry.genericName, (entry.keywords || []).join(" "), entry.id].join(" ").toLowerCase()
    var matches = true
    for (var j = 0; j < words.length; j++) {
      if (haystack.indexOf(words[j]) === -1) { matches = false; break }
    }
    if (matches) out.push(entry)
  }
  out.sort(function(a, b) {
    return String(a.name || a.id).localeCompare(String(b.name || b.id), undefined, { sensitivity: "base" })
  })
  return out
}

function normalizeId(value) {
  var id = String(value || "").trim()
  if (id.slice(-8) === ".desktop") id = id.slice(0, -8)
  return id
}

function pinnedIds(dockConfig, defaultsConfig) {
  var source = dockConfig && Array.isArray(dockConfig.pinned) ? dockConfig.pinned
    : (defaultsConfig && Array.isArray(defaultsConfig.pinned) ? defaultsConfig.pinned : [])
  var ids = []
  for (var i = 0; i < source.length; i++) {
    var id = normalizeId(source[i])
    if (id && ids.indexOf(id) === -1) ids.push(id)
  }
  return ids
}

// Only app windows on regular workspaces belong in the dock. Helpers without a
// visible desktop entry, such as the agent window, and anything parked on a
// special workspace, such as the scratchpad, stay out of it. A minimized window
// always belongs, entry or not, since the dock is the only way back to it.
function isDockWindow(window) {
  if (!window || !window.key) return false
  if (window.minimized === true) return true
  return window.hasEntry === true && window.workspaceId >= 1
}

// Minimizing moves a window to this special workspace, and the dock brings it
// back.
var MINIMIZED_WORKSPACE = "special:minimized"

function isMinimizedWorkspace(name) {
  return String(name || "") === MINIMIZED_WORKSPACE
}

// A terminal app's window carries the app id its launcher gave the terminal,
// which no desktop entry names as its class. The entry that passes that app id
// claims it, and so does a terminal entry for the command Omarchy's TUI
// launcher named it after (org.omarchy.nvim for nvim). Entries are
// { id, execString, command, runInTerminal }.
function claimingEntryId(appId, entries) {
  var id = String(appId || "")
  if (!id) return ""
  var list = entries || []
  var flag = "--app-id=" + id
  for (var i = 0; i < list.length; i++) {
    var words = String(list[i].execString || "").split(/\s+/)
    if (words.indexOf(flag) >= 0) return list[i].id
  }
  if (id.indexOf("org.omarchy.") !== 0) return ""
  var command = id.slice("org.omarchy.".length)
  for (var j = 0; j < list.length; j++) {
    var program = String((list[j].command || [])[0] || "")
    if (list[j].runInTerminal && program.slice(program.lastIndexOf("/") + 1) === command) return list[j].id
  }
  return ""
}

// A web app's window is named after the address it opened at, and its launcher
// names only the window the app starts at. One opened further into the app,
// such as HEY's compose window from an email link or a Zoom meeting, is no
// entry's class, so the entry whose own window is on the same host claims it.
// Entries are { id, startupClass }.
function webAppEntryId(appId, entries) {
  var id = String(appId || "")
  var end = id.indexOf("__")
  if (id.indexOf("chrome-") !== 0 || end <= "chrome-".length) return ""
  var host = id.slice(0, end + 2)
  var list = entries || []
  for (var i = 0; i < list.length; i++) {
    if (String(list[i].startupClass || "").indexOf(host) === 0) return list[i].id
  }
  return ""
}

// Icon names to try for a dock slot in order, matching the titlebars plugin:
// the claiming entry's icon if it has one, else the window's app id, and for
// unclaimed Omarchy windows (org.omarchy.<name> or Omarchy) the suffix and
// then Omarchy's own icon.
function iconCandidates(entryIcon, key) {
  var icon = String(entryIcon || "").trim()
  if (icon) return [icon]
  var id = String(key || "").trim()
  if (!id) return []
  var names = [id]
  if (id.indexOf("org.omarchy.") === 0) {
    var suffix = id.slice("org.omarchy.".length)
    if (suffix && suffix !== "omarchy") names.push(suffix)
    names.push("omarchy")
  } else if (id.toLowerCase() === "omarchy" && id !== "omarchy") {
    names.push("omarchy")
  }
  return names
}

// The launcher's Terminal and Browser open the default terminal and browser,
// whose windows carry that app's own id. A pinned Terminal or Browser claims
// the windows of any app in its category, unless that app is pinned itself.
var STAND_INS = [
  { id: "omarchy-terminal", category: "TerminalEmulator" },
  { id: "omarchy-browser", category: "WebBrowser" }
]

function standInKey(key, categories, pinned) {
  var pins = pinned || []
  if (pins.indexOf(key) >= 0) return key
  for (var i = 0; i < STAND_INS.length; i++) {
    var standIn = STAND_INS[i]
    if (key !== standIn.id && pins.indexOf(standIn.id) >= 0 && (categories || []).indexOf(standIn.category) >= 0)
      return standIn.id
  }
  return key
}

// Pinned apps come first, in pin order, whether or not they run. Running apps
// that are not pinned follow in the order their first window appeared. Each
// window is { key, hasEntry, workspaceId, ... } where key is the desktop id of
// the entry that claims it.
function buildItems(pinned, windows) {
  var items = []
  var byKey = {}

  function itemFor(key, isPinned) {
    if (!byKey[key]) {
      byKey[key] = { key: key, pinned: isPinned, windows: [] }
      items.push(byKey[key])
    }
    return byKey[key]
  }

  for (var i = 0; i < (pinned || []).length; i++) {
    if (pinned[i]) itemFor(pinned[i], true)
  }

  for (var j = 0; j < (windows || []).length; j++) {
    var window = windows[j]
    if (isDockWindow(window)) itemFor(window.key, false).windows.push(window)
  }

  return items
}

// Puts the items in the dock's own order, which the dock keeps for the
// session: an app keeps its slot while it stays in the dock, and an app that
// joins goes at the end. Items the order does not know yet follow in the order
// buildItems gave them.
function orderItems(items, order) {
  var byKey = {}
  for (var i = 0; i < (items || []).length; i++) byKey[items[i].key] = items[i]
  var result = []
  var placed = {}
  for (var j = 0; j < (order || []).length; j++) {
    var key = order[j]
    if (byKey[key] && !placed[key]) {
      result.push(byKey[key])
      placed[key] = true
    }
  }
  for (var k = 0; k < (items || []).length; k++) {
    if (!placed[items[k].key]) result.push(items[k])
  }
  return result
}

// Whether the session order still shows the pins in the order they are saved
// in. Pins set from outside the dock, such as a reset to the defaults, can
// disagree with it.
function orderKeepsPins(order, pins) {
  var items = (pins || []).map(function(key) { return { key: key } })
  var shown = orderItems(items, order)
  for (var i = 0; i < shown.length; i++) {
    if (shown[i].key !== pins[i]) return false
  }
  return true
}

// The order with key moved to index, counted once key has left its old slot.
function orderWithKeyAt(order, key, index) {
  var keys = (order || []).filter(function(other) { return other !== key })
  keys.splice(Math.max(0, Math.min(keys.length, index)), 0, key)
  return keys
}

// Where a dragged icon lands: its own slot moved by however many slots the
// pointer has travelled, kept within the dock.
function dropIndex(fromIndex, offset, slotSize, count) {
  if (count <= 0 || !(slotSize > 0)) return fromIndex
  var target = fromIndex + Math.round(offset / slotSize)
  return Math.max(0, Math.min(count - 1, target))
}

// The pins to save for the dock's order: the pinned apps in that order, then
// pins the dock is not showing, because their app is not installed, as they
// were. pinned holds the pinned desktop ids as keys.
function pinsInOrder(order, pinned, allPinned) {
  var result = (order || []).filter(function(key) { return pinned[key] === true })
  for (var i = 0; i < (allPinned || []).length; i++) {
    if (result.indexOf(allPinned[i]) === -1 && (order || []).indexOf(allPinned[i]) === -1) result.push(allPinned[i])
  }
  return result
}

// The pins to save after an app is dragged to index among the apps the dock
// shows (keys, in dock order). The dragged app is pinned where it lands;
// pinned apps the dock does not show keep their place at the end.
function pinsAfterMove(shown, pins, key, index) {
  var order = orderWithKeyAt(shown, key, index)
  var pinned = {}
  for (var i = 0; i < (pins || []).length; i++) pinned[pins[i]] = true
  pinned[key] = true
  return pinsInOrder(order, pinned, pins)
}

// Where the app at index sits while the app at from is dragged toward to:
// the apps in between step one place toward from to make room. Gives the
// index whose slot it borrows.
function shiftedIndex(index, from, to) {
  if (from < 0 || to < 0 || index === from) return index
  if (from < index && index <= to) return index - 1
  if (to <= index && index < from) return index + 1
  return index
}

// The window a click on an app brings forward. Windows on the workspace in
// front of the user come first, then minimized ones, which come back to it,
// and only then those on other workspaces. Clicking again while one of them
// is focused moves on to the next in that order. Windows are
// { workspaceId, minimized, activated }.
function pickWindow(windows, workspaceId) {
  var list = windows || []
  if (list.length === 0) return -1

  function rank(window) {
    if (window.minimized) return 1
    return window.workspaceId === workspaceId ? 0 : 2
  }

  var order = list.map(function(window, index) { return index })
  order.sort(function(a, b) { return rank(list[a]) - rank(list[b]) || a - b })

  for (var i = 0; i < order.length; i++) {
    if (list[order[i]].activated) return order[(i + 1) % order.length]
  }
  return order[0]
}


// What a click on an app does, as macOS's dock with minimize-on-click: an app
// in front (one of its windows on this workspace is focused, or was just
// raised by the dock and not yet focused) hides, every one
// of its windows here minimized to the dock; an app with nothing here but
// minimized windows comes back whole. Anything else is left to
// pickClickWindow. Gives { action: "hide" | "restore" | "pick", windows }
// with windows the indices acted on. Windows are
// { workspaceId, minimized, activated, raised }.
function clickAction(windows, workspaceId) {
  var list = windows || []
  var here = []
  var minimized = []
  var focused = false
  for (var i = 0; i < list.length; i++) {
    if (list[i].minimized) {
      minimized.push(i)
    } else if (list[i].workspaceId === workspaceId) {
      here.push(i)
      if (list[i].activated || list[i].raised) focused = true
    }
  }
  if (focused) return { action: "hide", windows: here }
  if (here.length === 0 && minimized.length > 0) return { action: "restore", windows: minimized }
  return { action: "pick", windows: [] }
}

// A width x height box scaled to fit inside box, keeping its proportions,
// centred in it: where a window lands in its dock icon as it minimizes.
function fitRect(width, height, box) {
  if (!(width > 0) || !(height > 0) || !box) return box
  var scale = Math.min(box.width / width, box.height / height)
  var w = width * scale
  var h = height * scale
  return { x: box.x + (box.width - w) / 2, y: box.y + (box.height - h) / 2, width: w, height: h }
}

// The rectangle t of the way from one to another, t from 0 to 1.
function lerpRect(from, to, t) {
  return {
    x: from.x + (to.x - from.x) * t,
    y: from.y + (to.y - from.y) * t,
    width: from.width + (to.width - from.width) * t,
    height: from.height + (to.height - from.height) * t
  }
}

// The window a click on the app brings forward, or -1 to launch it instead.
// The mode is the app's X-Omarchy-Dock-Click: "new" launches, since each
// window is wanted fresh, and "workspace" brings back a window only from the
// workspace in front of the user, since one elsewhere was opened for other
// work. Either way a minimized window comes back first, since the dock is
// the only way back to it. Any other mode picks among all the app's windows.
function pickClickWindow(mode, windows, workspaceId) {
  var list = windows || []
  if (mode !== "new" && mode !== "workspace") return pickWindow(list, workspaceId)

  var candidates = []
  for (var i = 0; i < list.length; i++) {
    if (list[i].minimized || (mode === "workspace" && list[i].workspaceId === workspaceId)) candidates.push(i)
  }
  var picked = pickWindow(candidates.map(function(index) { return list[index] }), workspaceId)
  return picked < 0 ? -1 : candidates[picked]
}

if (typeof module !== "undefined") {
  module.exports = {
    normalizePosition: normalizePosition,
    normalizeVisibility: normalizeVisibility,
    stockDockShown: stockDockShown,
    isVertical: isVertical,
    edgesFor: edgesFor,
    usablePosition: usablePosition,
    placeX: placeX,
    placeY: placeY,
    pluginEntry: pluginEntry,
    gridApps: gridApps,
    nearestEdge: nearestEdge,
    normalizeId: normalizeId,
    pinnedIds: pinnedIds,
    isDockWindow: isDockWindow,
    isMinimizedWorkspace: isMinimizedWorkspace,
    claimingEntryId: claimingEntryId,
    webAppEntryId: webAppEntryId,
    iconCandidates: iconCandidates,
    standInKey: standInKey,
    buildItems: buildItems,
    orderItems: orderItems,
    orderKeepsPins: orderKeepsPins,
    orderWithKeyAt: orderWithKeyAt,
    dropIndex: dropIndex,
    pinsInOrder: pinsInOrder,
    pinsAfterMove: pinsAfterMove,
    shiftedIndex: shiftedIndex,
    clickAction: clickAction,
    fitRect: fitRect,
    lerpRect: lerpRect,
    pickWindow: pickWindow,
    pickClickWindow: pickClickWindow
  }
}
