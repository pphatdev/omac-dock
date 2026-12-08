// Run with: node --test tests/*.test.cjs
const test = require("node:test")
const assert = require("node:assert/strict")
const DockModel = require("../DockModel.js")

test("edgesFor leaves out the bar's edge", () => {
  assert.deepEqual(DockModel.edgesFor("top"), ["bottom", "left", "right"])
  assert.deepEqual(DockModel.edgesFor(""), ["top", "bottom", "left", "right"])
})

test("usablePosition defaults to bottom and moves off the bar's edge", () => {
  assert.equal(DockModel.usablePosition(undefined, "top"), "bottom")
  assert.equal(DockModel.usablePosition("left", "top"), "left")
  assert.equal(DockModel.usablePosition("top", "top"), "bottom")
  assert.equal(DockModel.usablePosition("bottom", "bottom"), "top")
  assert.equal(DockModel.usablePosition("right", "right"), "left")
  assert.equal(DockModel.usablePosition("nonsense", ""), "bottom")
})

test("placeX/placeY put a box against each edge", () => {
  // A 40-deep box, 10 in from the edge, 100 along, in a 1000x500 container.
  const at = (position) => [
    DockModel.placeX(position, 100, 10, 40, 1000),
    DockModel.placeY(position, 100, 10, 40, 500)
  ]
  assert.deepEqual(at("bottom"), [100, 450])
  assert.deepEqual(at("top"), [100, 10])
  assert.deepEqual(at("left"), [10, 100])
  assert.deepEqual(at("right"), [950, 100])
  // Negative across reaches past the edge side (the running dot).
  assert.equal(DockModel.placeY("bottom", 0, -6, 4, 50), 52)
})

test("pluginEntry finds this plugin's settings and nothing else", () => {
  const config = { dock: { visibility: "off" }, plugins: [{ id: "other" }, { id: "pphat.omac-dock", position: "left" }] }
  assert.deepEqual(DockModel.pluginEntry(config, "pphat.omac-dock"), { id: "pphat.omac-dock", position: "left" })
  assert.deepEqual(DockModel.pluginEntry(config, "missing"), {})
  assert.deepEqual(DockModel.pluginEntry({}, "pphat.omac-dock"), {})
  assert.deepEqual(DockModel.pluginEntry(null, "pphat.omac-dock"), {})
})

test("normalizeVisibility keeps this dock auto-hiding by default", () => {
  assert.equal(DockModel.normalizeVisibility(undefined, true), "hidden")
  assert.equal(DockModel.normalizeVisibility("always", true), "always")
  assert.equal(DockModel.normalizeVisibility("first-app", true), "first-app")
})

test("gridApps sorts by name, drops hidden and duplicate entries, and filters on every word", () => {
  const entries = [
    { id: "zed", name: "Zed", genericName: "Text Editor" },
    { id: "alacritty", name: "Alacritty", keywords: ["terminal", "shell"] },
    { id: "hidden", name: "Hidden", noDisplay: true },
    { id: "zed", name: "Zed again" },
    { id: "brave", name: "brave", genericName: "Web Browser" },
    null
  ]
  assert.deepEqual(DockModel.gridApps(entries, "").map((e) => e.id), ["alacritty", "brave", "zed"])
  assert.deepEqual(DockModel.gridApps(entries, "TERM").map((e) => e.id), ["alacritty"])
  assert.deepEqual(DockModel.gridApps(entries, "web browser").map((e) => e.id), ["brave"])
  assert.deepEqual(DockModel.gridApps(entries, "web editor").map((e) => e.id), [])
  assert.deepEqual(DockModel.gridApps(entries, "hidden"), [])
})

test("nearestEdge skips the bar's edge", () => {
  assert.equal(DockModel.nearestEdge(500, 5, 1000, 800, ""), "top")
  assert.equal(DockModel.nearestEdge(500, 5, 1000, 800, "top"), "left")
  assert.equal(DockModel.nearestEdge(990, 400, 1000, 800, "top"), "right")
})

test("pinsAfterMove reorders pins and pins a dropped running app", () => {
  // Dock shows pins a, b, c then running d; pin x is not installed.
  const shown = ["a", "b", "c", "d"]
  const pins = ["a", "b", "c", "x"]
  assert.deepEqual(DockModel.pinsAfterMove(shown, pins, "c", 0), ["c", "a", "b", "x"])
  assert.deepEqual(DockModel.pinsAfterMove(shown, pins, "a", 2), ["b", "c", "a", "x"])
  assert.deepEqual(DockModel.pinsAfterMove(shown, pins, "d", 1), ["a", "d", "b", "c", "x"])
})

test("shiftedIndex makes room between where a drag started and where it is", () => {
  // Dragging 1 to 3: 2 and 3 step back.
  assert.deepEqual([0, 1, 2, 3, 4].map((i) => DockModel.shiftedIndex(i, 1, 3)), [0, 1, 1, 2, 4])
  // Dragging 3 to 1: 1 and 2 step forward.
  assert.deepEqual([0, 1, 2, 3, 4].map((i) => DockModel.shiftedIndex(i, 3, 1)), [0, 2, 3, 3, 4])
  assert.equal(DockModel.shiftedIndex(2, -1, -1), 2)
})

test("clickAction hides an app in front and brings a hidden one back", () => {
  const w = (workspaceId, extra) => ({ workspaceId, minimized: false, activated: false, ...extra })
  // Focused here: hide every window of it on this workspace, not elsewhere.
  assert.deepEqual(DockModel.clickAction([w(1, { activated: true }), w(1), w(2)], 1), { action: "hide", windows: [0, 1] })
  // Only minimized windows: restore them all.
  assert.deepEqual(DockModel.clickAction([w(-1, { minimized: true }), w(-1, { minimized: true })], 1), { action: "restore", windows: [0, 1] })
  // Here but not focused: bring one forward as before.
  assert.equal(DockModel.clickAction([w(1), w(-1, { minimized: true })], 1).action, "pick")
  // Focused on another workspace only: not in front here.
  assert.equal(DockModel.clickAction([w(2, { activated: true })], 1).action, "pick")
  assert.equal(DockModel.clickAction([], 1).action, "pick")
})

test("fitRect keeps a window's proportions inside its dock icon", () => {
  const icon = { x: 100, y: 900, width: 48, height: 48 }
  // A wide window fills the icon's width and sits centred in its height.
  assert.deepEqual(DockModel.fitRect(1600, 800, icon), { x: 100, y: 912, width: 48, height: 24 })
  // A tall one fills its height.
  assert.deepEqual(DockModel.fitRect(400, 800, icon), { x: 112, y: 900, width: 24, height: 48 })
  // Nothing to scale: the icon itself.
  assert.equal(DockModel.fitRect(0, 0, icon), icon)
})

test("lerpRect moves and resizes between two rectangles", () => {
  const from = { x: 0, y: 0, width: 100, height: 50 }
  const to = { x: 100, y: 200, width: 10, height: 10 }
  assert.deepEqual(DockModel.lerpRect(from, to, 0), from)
  assert.deepEqual(DockModel.lerpRect(from, to, 1), to)
  assert.deepEqual(DockModel.lerpRect(from, to, 0.5), { x: 50, y: 100, width: 55, height: 30 })
})

test("clickAction hides an app the dock just raised, before it has focus", () => {
  const windows = [{ workspaceId: 1, minimized: false, activated: false, raised: true }]
  assert.deepEqual(DockModel.clickAction(windows, 1), { action: "hide", windows: [0] })
  windows[0].raised = false
  assert.equal(DockModel.clickAction(windows, 1).action, "pick")
})

test("stockDockShown reads the user's dock settings, else the defaults'", () => {
  const defaults = { visibility: "first-app" }
  assert.equal(DockModel.stockDockShown({ visibility: "off" }, defaults), false)
  assert.equal(DockModel.stockDockShown({ visibility: "always" }, defaults), true)
  assert.equal(DockModel.stockDockShown({ visibility: "OFF " }, defaults), false)
  // Only an older autohide flag: still on, hidden.
  assert.equal(DockModel.stockDockShown({ autohide: true }, defaults), true)
  // No visibility of the user's own: the defaults decide.
  assert.equal(DockModel.stockDockShown({ pinned: ["folio"] }, defaults), true)
  assert.equal(DockModel.stockDockShown({}, { visibility: "off" }), false)
  assert.equal(DockModel.stockDockShown(undefined, undefined), true)
})
