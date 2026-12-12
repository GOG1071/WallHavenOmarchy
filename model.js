.pragma library

// Pure logic: no Qt types, so tests/model.test.js can run it under node.
// Everything that comes from the network or from disk is validated here.

var API = "https://wallhaven.cc/api/v1/search"
var FULL_URL = /^https:\/\/w\.wallhaven\.cc\/full\/[a-z0-9]{2}\/(wallhaven-[a-z0-9]{1,12}\.(?:jpg|png))$/
var THUMB_URL = /^https:\/\/th\.wallhaven\.cc\/(?:small|orig|lg)\/[a-z0-9]{2}\/[a-z0-9]{1,12}\.(?:jpg|png)$/
var SORTS = ["relevance", "toplist", "date_added", "random", "views", "favorites"]
var TOP_RANGES = ["1d", "3d", "1w", "1M", "3M", "6M", "1y"]
var COLORS = ["", "cc0000", "ea4c88", "993399", "333399", "0066cc", "66cccc", "669900",
  "ffff00", "ff9900", "996633", "000000", "999999", "ffffff", "424153"]
// Auto-change interval in seconds; -1 is off. The floor keeps "This search"
// well under Wallhaven's 45 requests a minute; the ceiling is what a QML Timer
// can count in milliseconds.
var ROTATE_OFF = -1
var ROTATE_MIN_SECONDS = 15
var ROTATE_MAX_SECONDS = 2147483
// Older saves stored one of these minute presets.
var LEGACY_ROTATE_MINUTES = [0, 15, 30, 60, 180, 1440]
var ROTATE_SOURCES = ["favorites", "local", "search"]
var RATIOS = [["32x9", 32 / 9], ["21x9", 21 / 9], ["16x9", 16 / 9], ["16x10", 16 / 10],
  ["4x3", 4 / 3], ["5x4", 5 / 4], ["10x16", 10 / 16], ["9x16", 9 / 16]]
var MAX_FAVORITES = 500

function ratioFor(width, height) {
  if (!(width > 0) || !(height > 0)) return ""
  var target = Math.log(width / height)
  var best = RATIOS[0]
  for (var i = 1; i < RATIOS.length; i++) {
    if (Math.abs(Math.log(RATIOS[i][1]) - target) < Math.abs(Math.log(best[1]) - target)) best = RATIOS[i]
  }
  return best[0]
}

function defaultFilters() {
  return { query: "", general: true, anime: false, people: false, sorting: "relevance",
    topRange: "1M", color: "", matchShape: true, nativeSize: true,
    minWidth: "", minHeight: "" }
}

// A typed size side: whole pixels from 1 to 99999, anything else is 0 (no limit).
function sizeValue(text) {
  var value = String(text || "").trim()
  return /^\d{1,5}$/.test(value) ? parseInt(value, 10) : 0
}

// monitor: { width, height } in physical pixels.
function searchUrl(filters, monitor, page, seed) {
  var categories = (filters.general ? "1" : "0") + (filters.anime ? "1" : "0") + (filters.people ? "1" : "0")
  if (categories === "000") categories = "111"
  var sorting = SORTS.indexOf(filters.sorting) >= 0 ? filters.sorting : "relevance"
  // purity=100 is SFW only, and is deliberately not configurable.
  var params = [["purity", "100"], ["categories", categories], ["sorting", sorting], ["order", "desc"]]
  var query = String(filters.query || "").trim().slice(0, 200)
  if (query) params.push(["q", query])
  if (sorting === "toplist" && TOP_RANGES.indexOf(filters.topRange) >= 0) params.push(["topRange", filters.topRange])
  if (filters.color && COLORS.indexOf(filters.color) >= 0) params.push(["colors", filters.color])
  if (monitor && monitor.width > 0 && monitor.height > 0) {
    if (filters.matchShape) params.push(["ratios", ratioFor(monitor.width, monitor.height)])
    if (filters.nativeSize) params.push(["atleast", Math.round(monitor.width) + "x" + Math.round(monitor.height)])
  }
  if (!filters.nativeSize) {
    // Custom minimum size; a blank side means no limit on that side.
    var width = sizeValue(filters.minWidth), height = sizeValue(filters.minHeight)
    if (width || height) params.push(["atleast", width + "x" + height])
  }
  if (seed && /^[A-Za-z0-9]{6}$/.test(seed)) params.push(["seed", seed])
  params.push(["page", String(Math.max(1, Math.floor(page || 1)))])
  return API + "?" + params.map(function(p) { return p[0] + "=" + encodeURIComponent(p[1]) }).join("&")
}

function wallhavenItem(raw) {
  if (!raw || typeof raw !== "object") return null
  var id = String(raw.id || "")
  var full = String(raw.path || raw.full || "")
  var thumb = String((raw.thumbs && (raw.thumbs.large || raw.thumbs.small)) || raw.thumb || "")
  if (!/^[a-z0-9]{1,12}$/.test(id) || !FULL_URL.test(full) || !THUMB_URL.test(thumb)) return null
  var resolution = String(raw.resolution || "")
  if (!/^\d{1,5}x\d{1,5}$/.test(resolution)) resolution = ""
  return { key: "wh:" + id, kind: "wallhaven", full: full, thumb: thumb, path: "", resolution: resolution }
}

function isImagePath(path) {
  return typeof path === "string" && path.charAt(0) === "/" && path.length < 4096
    && /\.(jpe?g|png|webp)$/i.test(path)
}

function localItem(path) {
  if (!isImagePath(path)) return null
  return { key: "file:" + path, kind: "local", full: "", thumb: "", path: path, resolution: "" }
}

function fileNameFor(url) {
  var match = FULL_URL.exec(String(url || ""))
  return match ? match[1] : ""
}

// text is curl output: the body, then a newline and the HTTP status.
function parseSearch(text) {
  var raw = String(text || "")
  var cut = raw.lastIndexOf("\n")
  var status = parseInt(raw.slice(cut + 1), 10) || 0
  if (status === 429) return { error: "Wallhaven rate limit reached (45 a minute). Wait a moment." }
  if (status !== 200) return { error: status ? "Wallhaven answered HTTP " + status : "Could not reach Wallhaven" }
  var body
  try { body = JSON.parse(raw.slice(0, cut)) } catch (e) { return { error: "Wallhaven sent an unreadable reply" } }
  if (!body || !Array.isArray(body.data) || !body.meta) return { error: "Wallhaven sent an unexpected reply" }
  var items = []
  for (var i = 0; i < body.data.length && i < 64; i++) {
    var item = wallhavenItem(body.data[i])
    if (item) items.push(item)
  }
  var seed = String(body.meta.seed || "")
  return {
    error: "",
    items: items,
    page: Number(body.meta.current_page) || 1,
    lastPage: Number(body.meta.last_page) || 1,
    total: Number(body.meta.total) || 0,
    seed: /^[A-Za-z0-9]{6}$/.test(seed) ? seed : ""
  }
}

function sanitizeFavorite(raw) {
  if (!raw || typeof raw !== "object") return null
  if (raw.kind === "local") return localItem(raw.path)
  var id = String(raw.key || "").replace(/^wh:/, "")
  return wallhavenItem({ id: id, full: raw.full, thumb: raw.thumb, resolution: raw.resolution })
}

// Monitor name to picture path, plus which search result each one came from.
function sanitizeAssignments(paths, itemKeys) {
  var assignments = {}
  var assignedKeys = {}
  var source = paths && typeof paths === "object" ? paths : {}
  var keys = itemKeys && typeof itemKeys === "object" ? itemKeys : {}
  Object.keys(source).forEach(function(name) {
    if (!/^[A-Za-z0-9_-]{1,64}$/.test(name) || !isImagePath(source[name])) return
    assignments[name] = source[name]
    assignedKeys[name] = typeof keys[name] === "string" ? keys[name] : "file:" + source[name]
  })
  return { assignments: assignments, assignedKeys: assignedKeys }
}

// lock.json, which the patched lock screen reads (it imports this file too).
// Idle sequence while locked: after dimDelaySeconds the lock fades to dimPercent
// over dimFadeMs; once the fade is done the monitors' backlight goes to
// brightnessPercent (DDC), and monitorOffSeconds later they turn off. A step
// that is switched off is skipped; with dim off, the rest starts after Omarchy's
// own 5 s idle run-up.
var LOCK_DEFAULTS = {
  blur: true, blurPercent: 100,
  dim: true, dimPercent: 10, dimFadeMs: 2500, dimDelaySeconds: 5,
  brightness: true, brightnessPercent: 0,
  monitorOff: false, monitorOffSeconds: 60
}
// Allowed [min, max] of each number; anything else (out of range, fractional,
// not a number) falls back to the default.
var LOCK_RANGES = {
  blurPercent: [0, 100], dimPercent: [0, 100], dimFadeMs: [0, 10000], dimDelaySeconds: [1, 3600],
  brightnessPercent: [0, 100], monitorOffSeconds: [0, 86400]
}

function sanitizeLock(raw) {
  var data = raw && typeof raw === "object" ? raw : {}
  var clean = sanitizeAssignments(data.monitors, data.keys)
  var lock = { monitors: clean.assignments, keys: clean.assignedKeys }
  Object.keys(LOCK_DEFAULTS).forEach(function(key) {
    var fallback = LOCK_DEFAULTS[key]
    var value = data[key]
    var range = LOCK_RANGES[key]
    if (!range) lock[key] = typeof value === "boolean" ? value : fallback
    else lock[key] = Number.isInteger(value) && value >= range[0] && value <= range[1] ? value : fallback
  })
  return lock
}

// Typed or saved seconds: below 0 is off (-1), 0 up to the floor becomes the
// floor, over the ceiling becomes the ceiling. Returns null for a non-number.
function rotateSeconds(value) {
  var text = String(value === undefined || value === null ? "" : value).trim()
  if (!/^-?\d{1,7}$/.test(text)) return null
  var seconds = parseInt(text, 10)
  if (seconds < 0) return ROTATE_OFF
  return Math.min(ROTATE_MAX_SECONDS, Math.max(ROTATE_MIN_SECONDS, seconds))
}

function sanitizeRotate(raw) {
  var rotate = raw && typeof raw === "object" ? raw : {}
  var seconds = typeof rotate.seconds === "number" ? rotateSeconds(rotate.seconds) : null
  if (seconds === null && LEGACY_ROTATE_MINUTES.indexOf(rotate.minutes) >= 0)
    seconds = rotate.minutes > 0 ? rotate.minutes * 60 : ROTATE_OFF
  return {
    seconds: seconds === null ? ROTATE_OFF : seconds,
    source: ROTATE_SOURCES.indexOf(rotate.source) >= 0 ? rotate.source : "favorites"
  }
}

function sanitizeState(raw) {
  var data = raw && typeof raw === "object" ? raw : {}
  var assigned = sanitizeAssignments(data.assignments, data.assignedKeys)
  var favorites = (Array.isArray(data.favorites) ? data.favorites : [])
    .slice(0, MAX_FAVORITES).map(sanitizeFavorite).filter(Boolean)
  var filters = defaultFilters()
  var saved = data.filters && typeof data.filters === "object" ? data.filters : {}
  Object.keys(filters).forEach(function(key) {
    if (typeof saved[key] === typeof filters[key]) filters[key] = saved[key]
  })
  return {
    assignments: assigned.assignments,
    assignedKeys: assigned.assignedKeys,
    favorites: favorites,
    rotate: sanitizeRotate(data.rotate),
    // The lock screen changes on its own schedule, independent of the desktop.
    lockRotate: sanitizeRotate(data.lockRotate),
    filters: filters
  }
}

// A random entry whose key is not in `avoid`; falls back to any entry.
function pickRandom(list, avoid, random) {
  if (!list || list.length === 0) return null
  var fresh = list.filter(function(item) { return avoid.indexOf(item.key) < 0 })
  var pool = fresh.length ? fresh : list
  return pool[Math.min(pool.length - 1, Math.floor((random === undefined ? Math.random() : random) * pool.length))]
}

// Selection after a click on keys[index]. Plain click selects only it, Ctrl
// toggles it, Shift selects the range from the anchor (Ctrl+Shift adds the
// range). Returns the new { selection, anchor }; selection maps key -> true.
function selectClick(selection, keys, index, anchor, ctrl, shift) {
  var next = {}
  if (shift && anchor >= 0 && anchor < keys.length) {
    if (ctrl) Object.keys(selection).forEach(function(key) { next[key] = true })
    for (var i = Math.min(anchor, index); i <= Math.max(anchor, index); i++) next[keys[i]] = true
    return { selection: next, anchor: anchor }
  }
  if (ctrl) {
    Object.keys(selection).forEach(function(key) { next[key] = true })
    if (next[keys[index]]) delete next[keys[index]]
    else next[keys[index]] = true
    return { selection: next, anchor: index }
  }
  next[keys[index]] = true
  return { selection: next, anchor: index }
}
