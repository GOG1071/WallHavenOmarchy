// Run: node --test tests/model.test.js
const test = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const path = require("node:path")

const source = fs.readFileSync(path.join(__dirname, "..", "model.js"), "utf8").replace(/^\.pragma library$/m, "")
const M = new Function(source + `;return { ratioFor, defaultFilters, searchUrl, wallhavenItem, localItem,
  fileNameFor, parseSearch, rotateSeconds, sanitizeFavorite, sanitizeState, sanitizeLock, pickRandom, isImagePath, selectClick }`)()

const raw = {
  id: "j32lkq", resolution: "5160x2160",
  path: "https://w.wallhaven.cc/full/j3/wallhaven-j32lkq.png",
  thumbs: { large: "https://th.wallhaven.cc/lg/j3/j32lkq.jpg" }
}
const reply = (body, status = 200) => JSON.stringify(body) + "\n" + status

test("monitor shapes map to Wallhaven ratios", () => {
  assert.equal(M.ratioFor(3840, 2160), "16x9")
  assert.equal(M.ratioFor(5120, 2160), "21x9")
  assert.equal(M.ratioFor(3440, 1440), "21x9")
  assert.equal(M.ratioFor(2160, 3840), "9x16")
  assert.equal(M.ratioFor(0, 100), "")
})

test("search URL is SFW only and encodes the query", () => {
  const filters = Object.assign(M.defaultFilters(), { query: "a&purity=111 b", purity: "111" })
  const url = new URL(M.searchUrl(filters, { width: 5120, height: 2160 }, 2, ""))
  assert.equal(url.host, "wallhaven.cc")
  assert.deepEqual(url.searchParams.getAll("purity"), ["100"])
  assert.equal(url.searchParams.get("q"), "a&purity=111 b")
  assert.equal(url.searchParams.get("ratios"), "21x9")
  assert.equal(url.searchParams.get("atleast"), "5120x2160")
  assert.equal(url.searchParams.get("page"), "2")
})

test("shape and size filters can be turned off; topRange only with toplist", () => {
  const off = Object.assign(M.defaultFilters(), { matchShape: false, nativeSize: false })
  const url = new URL(M.searchUrl(off, { width: 3840, height: 2160 }, 1, ""))
  assert.equal(url.searchParams.has("ratios"), false)
  assert.equal(url.searchParams.has("atleast"), false)
  assert.equal(url.searchParams.has("topRange"), false)
  const top = new URL(M.searchUrl(Object.assign(off, { sorting: "toplist" }), null, 1, ""))
  assert.equal(top.searchParams.get("topRange"), "1M")
})

test("custom minimum size applies only when native size is off", () => {
  const atleast = (extra) => new URL(M.searchUrl(Object.assign(M.defaultFilters(), extra),
    { width: 3840, height: 2160 }, 1, "")).searchParams.get("atleast")
  assert.equal(atleast({ minWidth: "1920", minHeight: "1080" }), "3840x2160")
  assert.equal(atleast({ nativeSize: false, minWidth: "1920", minHeight: "1080" }), "1920x1080")
  assert.equal(atleast({ nativeSize: false, minWidth: " 2560 ", minHeight: "" }), "2560x0")
  assert.equal(atleast({ nativeSize: false, minWidth: "", minHeight: "" }), null)
  assert.equal(atleast({ nativeSize: false, minWidth: "-5", minHeight: "1e3" }), null)
  assert.equal(new URL(M.searchUrl(Object.assign(M.defaultFilters(), { nativeSize: false, minWidth: "800" }),
    null, 1, "")).searchParams.get("atleast"), "800x0")
})

test("no category selected searches all categories", () => {
  const none = Object.assign(M.defaultFilters(), { general: false })
  assert.equal(new URL(M.searchUrl(none, null, 1, "")).searchParams.get("categories"), "111")
})

test("search replies are parsed and foreign URLs dropped", () => {
  const evil = [
    Object.assign({}, raw, { path: "https://evil.example/full/j3/wallhaven-j32lkq.png" }),
    Object.assign({}, raw, { path: "file:///etc/passwd" }),
    Object.assign({}, raw, { path: "https://w.wallhaven.cc/full/j3/../../x.png" }),
    Object.assign({}, raw, { thumbs: { large: "http://th.wallhaven.cc/lg/j3/j32lkq.jpg" } }),
    Object.assign({}, raw, { id: "<img src=x>" })
  ]
  const result = M.parseSearch(reply({ data: [raw, ...evil], meta: { current_page: 1, last_page: 3, total: 50 } }))
  assert.equal(result.error, "")
  assert.equal(result.items.length, 1)
  assert.equal(result.items[0].key, "wh:j32lkq")
  assert.equal(result.lastPage, 3)
})

test("failures are reported, not shown as empty results", () => {
  assert.match(M.parseSearch(reply({}, 429)).error, /rate limit/)
  assert.match(M.parseSearch(reply({}, 500)).error, /500/)
  assert.match(M.parseSearch("\n000").error, /reach/)
  assert.match(M.parseSearch("<html>\n200").error, /unreadable/)
  assert.match(M.parseSearch(reply({ nope: 1 })).error, /unexpected/)
})

test("download file name comes only from a valid URL", () => {
  assert.equal(M.fileNameFor(raw.path), "wallhaven-j32lkq.png")
  assert.equal(M.fileNameFor("https://w.wallhaven.cc/full/j3/../evil.sh"), "")
})

test("favorites survive a save and load round trip", () => {
  const favorites = [M.wallhavenItem(raw), M.localItem("/home/u/WallPaper/a b.jpg")]
  const state = M.sanitizeState(JSON.parse(JSON.stringify({ favorites })))
  assert.deepEqual(state.favorites, favorites)
})

test("bad saved state is dropped field by field", () => {
  const state = M.sanitizeState({
    assignments: { "DP-1": "/a.jpg", "DP-2": "relative.jpg", "x y": "/b.jpg" },
    favorites: [{ kind: "local", path: "/etc/passwd" }, null],
    rotate: { minutes: 1, source: "elsewhere" },
    filters: { query: 5, anime: true }
  })
  assert.deepEqual(state.assignments, { "DP-1": "/a.jpg" })
  assert.deepEqual(state.favorites, [])
  assert.deepEqual(state.rotate, { seconds: -1, source: "favorites" })
  assert.deepEqual(state.lockRotate, { seconds: -1, source: "favorites" })
  assert.equal(state.filters.query, "")
  assert.equal(state.filters.anime, true)
})

test("desktop and lock screen auto-change are saved separately", () => {
  const state = M.sanitizeState({ rotate: { seconds: 90, source: "local" },
    lockRotate: { seconds: 3600, source: "search" } })
  assert.deepEqual(state.rotate, { seconds: 90, source: "local" })
  assert.deepEqual(state.lockRotate, { seconds: 3600, source: "search" })
  assert.deepEqual(M.sanitizeState({ lockRotate: { seconds: 5, source: "x" } }).lockRotate,
    { seconds: 15, source: "favorites" })
  assert.deepEqual(M.sanitizeState({ lockRotate: { seconds: "x" } }).lockRotate,
    { seconds: -1, source: "favorites" })
})

test("auto-change seconds: below 0 is off, below 15 becomes 15, junk is rejected", () => {
  for (const off of ["-1", "-2", "-9999999"]) assert.equal(M.rotateSeconds(off), -1, off)
  for (const low of ["0", "3", "14", "15"]) assert.equal(M.rotateSeconds(low), 15, low)
  assert.equal(M.rotateSeconds(" 300 "), 300)
  assert.equal(M.rotateSeconds(2147483), 2147483)
  assert.equal(M.rotateSeconds("9999999"), 2147483)
  for (const bad of ["", "-", "1.5", "abc", null]) assert.equal(M.rotateSeconds(bad), null, String(bad))
})

test("old minute presets carry over as seconds", () => {
  assert.deepEqual(M.sanitizeState({ rotate: { minutes: 60, source: "search" } }).rotate, { seconds: 3600, source: "search" })
  assert.deepEqual(M.sanitizeState({ rotate: { minutes: 0 } }).rotate, { seconds: -1, source: "favorites" })
})

test("lock settings keep only image paths and default to blurred and dimmed", () => {
  const lock = M.sanitizeLock({ monitors: { "DP-1": "/a.jpg", "DP-2": "/etc/shadow" }, keys: { "DP-1": "wh:abc" } })
  const defaults = { blur: true, blurPercent: 100, dim: true, dimPercent: 10, dimFadeMs: 2500, dimDelaySeconds: 5,
    brightness: true, brightnessPercent: 0, monitorOff: false, monitorOffSeconds: 60 }
  assert.deepEqual(lock, Object.assign({ monitors: { "DP-1": "/a.jpg" }, keys: { "DP-1": "wh:abc" } }, defaults))
  assert.deepEqual(M.sanitizeLock(null), Object.assign({ monitors: {}, keys: {} }, defaults))
})

test("lock switches keep a saved boolean and ignore anything else", () => {
  for (const key of ["blur", "dim", "brightness", "monitorOff"]) {
    const flipped = !M.sanitizeLock({})[key]
    assert.equal(M.sanitizeLock({ [key]: flipped })[key], flipped, key)
    assert.equal(M.sanitizeLock({ [key]: "no" })[key], !flipped, key)
  }
})

test("lock numbers keep in-range integers and fall back otherwise", () => {
  const cases = { blurPercent: [0, 100, 100], dimPercent: [0, 100, 10], dimFadeMs: [0, 10000, 2500],
    dimDelaySeconds: [1, 3600, 5], brightnessPercent: [0, 100, 0], monitorOffSeconds: [0, 86400, 60] }
  for (const [key, [min, max, fallback]] of Object.entries(cases)) {
    assert.equal(M.sanitizeLock({ [key]: min })[key], min, key + " min")
    assert.equal(M.sanitizeLock({ [key]: max })[key], max, key + " max")
    for (const bad of [min - 1, max + 1, 1.5, String(min), null])
      assert.equal(M.sanitizeLock({ [key]: bad })[key], fallback, key + " " + String(bad))
  }
})

test("random pick avoids pictures already on screen when it can", () => {
  const list = [{ key: "a" }, { key: "b" }]
  assert.equal(M.pickRandom(list, ["a"], 0).key, "b")
  assert.equal(M.pickRandom(list, ["a", "b"], 0).key, "a")
  assert.equal(M.pickRandom([], [], 0), null)
})

test("click selection follows Ctrl and Shift conventions", () => {
  const keys = ["a", "b", "c", "d", "e"]
  const keysOf = (r) => Object.keys(r.selection).sort().join("")
  let r = M.selectClick({}, keys, 1, -1, false, false)
  assert.equal(keysOf(r), "b"); assert.equal(r.anchor, 1)
  r = M.selectClick(r.selection, keys, 3, r.anchor, false, true)
  assert.equal(keysOf(r), "bcd"); assert.equal(r.anchor, 1)
  r = M.selectClick(r.selection, keys, 0, r.anchor, false, true)
  assert.equal(keysOf(r), "ab")
  r = M.selectClick(r.selection, keys, 4, 4, true, false)
  assert.equal(keysOf(r), "abe"); assert.equal(r.anchor, 4)
  r = M.selectClick(r.selection, keys, 0, r.anchor, true, false)
  assert.equal(keysOf(r), "be"); assert.equal(r.anchor, 0)
  r = M.selectClick({ e: true }, keys, 2, 0, true, true)
  assert.equal(keysOf(r), "abce")
  r = M.selectClick({ e: true }, keys, 2, -1, false, true)
  assert.equal(keysOf(r), "c"); assert.equal(r.anchor, 2)
})
