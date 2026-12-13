-- Builds the book page sprite (one frame per book page) from the bNNN.png
-- pages written by extract_book_quote_pages.py. Frame size comes from the
-- first page (235x330 by default). Frame i = book page first + i, matching
-- the "frame" field in assets/data/book_quotes.json.
--
-- Usage (batch mode):
--   Aseprite.exe -b \
--     --script-param dir=/path/to/book_pages \
--     --script-param first=28 --script-param last=409 \
--     --script-param out=assets/source/c235x330_book.aseprite \
--     --script scripts/build_book_sprite.lua

local dir = app.params["dir"]
local first = tonumber(app.params["first"])
local last = tonumber(app.params["last"])
local out = app.params["out"]
if not (dir and first and last and out) then
  error("need dir, first, last and out params")
end

local function pagePath(bp)
  return app.fs.joinPath(dir, string.format("b%03d.png", bp))
end

local probe = Image{ fromFile = pagePath(first) }
local spr = Sprite(probe.width, probe.height, ColorMode.RGB)
local layer = spr.layers[1]
layer.name = "Pages"

local count = 0
for bp = first, last do
  local path = pagePath(bp)
  if not app.fs.isFile(path) then error("missing page " .. path) end
  local frame = (count == 0) and spr.frames[1] or spr:newEmptyFrame()
  spr:newCel(layer, frame, Image{ fromFile = path }, Point(0, 0))
  count = count + 1
end

spr:saveAs(out)
print(string.format("%d frames (%dx%d) -> %s", count, spr.width, spr.height, out))
