// Run with: node --test tests/*.test.cjs
const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")

const dir = path.join(__dirname, "..", "i18n")
const read = (file) => JSON.parse(fs.readFileSync(path.join(dir, file), "utf8"))
const english = read("en.json")
const catalogs = fs.readdirSync(dir).filter((file) => file.endsWith(".json") && file !== "en.json")

for (const file of catalogs) {
  test(`${file} translates every English string and nothing else`, () => {
    const catalog = read(file)
    assert.deepEqual(Object.keys(catalog).sort(), Object.keys(english).sort())
  })

  test(`${file} keeps placeholders and gives plurals an "other" form`, () => {
    const catalog = read(file)
    for (const [key, value] of Object.entries(english)) {
      const forms = (entry) => (typeof entry === "string" ? [entry] : Object.values(entry))
      const placeholders = (text) => (text.match(/%\d/g) || []).sort().join()
      if (typeof value === "object") assert.equal(typeof catalog[key].other, "string", `${key} needs "other"`)
      const wanted = placeholders(forms(value)[0])
      for (const form of forms(catalog[key])) assert.equal(placeholders(form), wanted, `${key}: ${form}`)
    }
  })
}
