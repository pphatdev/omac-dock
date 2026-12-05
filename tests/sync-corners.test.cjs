// Runs scripts/sync-corners against a temporary state folder, with Hyprland's
// reload replaced by a stub that counts calls.

const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const os = require("node:os")
const path = require("node:path")
const { spawnSync } = require("node:child_process")

const script = path.join(__dirname, "..", "scripts", "sync-corners")
const source = path.join(__dirname, "..", "hypr", "rounded-corners.lua")

function setup() {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "omac-dock-corners-"))
  const bin = path.join(root, "bin")
  fs.mkdirSync(bin)
  const reloads = path.join(root, "reloads")
  fs.writeFileSync(path.join(bin, "omarchy-restart-hyprctl"), `#!/bin/sh\necho reload >> "${reloads}"\n`, { mode: 0o755 })
  const dir = path.join(root, "state", "omarchy", "toggles", "hypr")
  const run = (...args) => spawnSync("bash", [script, ...args], {
    env: { ...process.env, XDG_STATE_HOME: path.join(root, "state"), PATH: `${bin}:${process.env.PATH}` },
    encoding: "utf8"
  })
  const reloadCount = () => fs.existsSync(reloads) ? fs.readFileSync(reloads, "utf8").split("\n").filter(Boolean).length : 0
  return { root, dir, target: path.join(dir, "omac-dock-corners.lua"), run, reloadCount }
}

test("on writes the toggle as a regular file and reloads once", () => {
  const t = setup()
  assert.equal(t.run("on", source).status, 0)
  assert.ok(fs.lstatSync(t.target).isFile())
  assert.equal(fs.readFileSync(t.target, "utf8"), fs.readFileSync(source, "utf8"))
  assert.equal(t.reloadCount(), 1)
  // In place already: no rewrite, no reload, and no temporary file left.
  assert.equal(t.run("on", source).status, 0)
  assert.equal(t.reloadCount(), 1)
  assert.deepEqual(fs.readdirSync(t.dir), ["omac-dock-corners.lua"])
})

test("on replaces a symlink at the destination without writing through it", () => {
  const t = setup()
  const victim = path.join(t.root, "victim.txt")
  fs.writeFileSync(victim, "do not touch\n")
  fs.mkdirSync(t.dir, { recursive: true })
  fs.symlinkSync(victim, t.target)

  assert.equal(t.run("on", source).status, 0)
  assert.equal(fs.readFileSync(victim, "utf8"), "do not touch\n")
  assert.ok(!fs.lstatSync(t.target).isSymbolicLink())
  assert.equal(fs.readFileSync(t.target, "utf8"), fs.readFileSync(source, "utf8"))
})

test("on replaces a symlink even when it points at identical content", () => {
  const t = setup()
  const copy = path.join(t.root, "copy.lua")
  fs.copyFileSync(source, copy)
  fs.mkdirSync(t.dir, { recursive: true })
  fs.symlinkSync(copy, t.target)

  assert.equal(t.run("on", source).status, 0)
  assert.ok(!fs.lstatSync(t.target).isSymbolicLink())
  assert.equal(t.reloadCount(), 1)
})

test("on refuses a source that is not a regular file", () => {
  const t = setup()
  const link = path.join(t.root, "link.lua")
  fs.symlinkSync(source, link)
  assert.equal(t.run("on", link).status, 1)
  assert.equal(t.run("on", path.join(t.root, "missing.lua")).status, 1)
  assert.ok(!fs.existsSync(t.target))
  assert.equal(t.reloadCount(), 0)
})

test("off removes the toggle, and a symlink there only as a link", () => {
  const t = setup()
  assert.equal(t.run("off").status, 0)
  assert.equal(t.reloadCount(), 0)

  t.run("on", source)
  assert.equal(t.run("off").status, 0)
  assert.ok(!fs.existsSync(t.target))
  assert.equal(t.reloadCount(), 2)

  const victim = path.join(t.root, "victim.txt")
  fs.writeFileSync(victim, "do not touch\n")
  fs.symlinkSync(victim, t.target)
  assert.equal(t.run("off").status, 0)
  assert.equal(fs.readFileSync(victim, "utf8"), "do not touch\n")
  assert.throws(() => fs.lstatSync(t.target))
})
