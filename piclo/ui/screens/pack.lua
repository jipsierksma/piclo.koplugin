--[[
Pack screen, the collection: a grid of square tiles.
  solved       the finished picture, crisp at a whole-pixel scale, and its title
  revealed     the same, with the title in gray: seen with "Show solution", not earned
  in progress  the board so far on a faint grid, its number underneath
  new          a hairline square with "???" inside, its number underneath
Pages with swipes and the page-turn keys when the tiles don't fit one screen.

Right after a solve (opts.marked) the new picture gets a heavy frame and the
screen opens on its page; the next puzzle is a tap on its tile.
]]

local _ = require("gettext")
local HeaderBar = require("piclo/ui/components/header_bar")
local Layout = require("piclo/ui/layout")
local Paged = require("piclo/ui/screens/paged")
local Picture = require("piclo/ui/picture")
local Rect = require("piclo/ui/rect")
local Refresh = require("piclo/ui/refresh")
local Theme = require("piclo/ui/theme")

local PackScreen = setmetatable({ remembers_page = true }, { __index = Paged })
PackScreen.__index = PackScreen

--- opts: app, pack, page (1-based, optional), marked (puzzle id)
function PackScreen.new(opts)
    local app = opts.app
    local self = setmetatable({ app = app, pack = opts.pack, page = opts.page, marked = opts.marked, labels = {} },
        PackScreen)
    self.header = HeaderBar.new{ title = opts.pack.title, on_back = function() app:back() end }
    return self
end

function PackScreen:free()
    self.header:freeText()
    self:freeLabels()
end

function PackScreen:pageCount()
    return self.grid.pages
end

function PackScreen:layout(dimen)
    self.dimen = dimen
    self:freeLabels()
    local W, H = dimen.w, dimen.h
    self.header:layout(0, 0, W)

    local m, gutter = Theme.space.xl, Theme.space.l
    local caption_h = self:label{ text = "?", size = "caption" }.h + Theme.space.xs
    local area = { x = m, y = Theme.header_h + Theme.space.l, w = W - 2 * m,
        h = H - Theme.header_h - 2 * Theme.space.l }
    local bottom = H - Theme.space.s
    local t = Theme.touch
    local n = #self.pack.puzzles
    local grid = Layout.tileGrid(n, area.w, area.h, caption_h, gutter, Theme.min_tile)
    if grid.pages > 1 then
        area.h = area.h - t
        grid = Layout.tileGrid(n, area.w, area.h, caption_h, gutter, Theme.min_tile)
    end
    self.grid = grid
    if not self.page then self.page = self:pageOf(self.marked, grid.per_page) end
    self.page = math.max(1, math.min(self.page, grid.pages))

    local used_w = grid.cols * grid.tile + (grid.cols - 1) * gutter
    local x0 = area.x + math.floor((area.w - used_w) / 2)
    local first = (self.page - 1) * grid.per_page + 1
    local last = math.min(n, first + grid.per_page - 1)
    local progress = self.app:progress()
    self.tiles = {}
    for k = first, last do
        local p = self.pack.puzzles[k]
        local slot = k - first
        local col, row = slot % grid.cols, math.floor(slot / grid.cols)
        local rect = {
            x = x0 + col * (grid.tile + gutter),
            y = area.y + row * (grid.tile + caption_h + gutter),
            w = grid.tile,
            h = grid.tile,
        }
        local solved = progress:isSolved(p.id)
        local shown = solved or progress:isRevealed(p.id)
        local tile = {
            puzzle = p,
            rect = rect,
            -- A tap on the caption counts too.
            tap_rect = { x = rect.x, y = rect.y, w = rect.w, h = rect.h + caption_h },
            caption_rect = { x = rect.x, y = rect.y + rect.h + Theme.space.xs, w = rect.w, h = caption_h },
            solved = solved,
            shown = shown,
            cells = (not shown) and progress:board(p) or nil,
            caption = self:label{
                text = shown and p.title or tostring(p.number),
                size = "caption",
                color = solved and Theme.BLACK or Theme.SECONDARY,
                max_width = rect.w,
            },
        }
        if not shown and not tile.cells then
            tile.unknown = self:label{ text = _("???"), role = "title", color = Theme.SECONDARY }
        end
        self.tiles[#self.tiles + 1] = tile
    end
    self:layoutPager(W, bottom - t)
end

--- The page showing a puzzle id (1 when nil or not in this pack).
function PackScreen:pageOf(id, per_page)
    for k, p in ipairs(self.pack.puzzles) do
        if p.id == id then return math.ceil(k / per_page) end
    end
    return 1
end

function PackScreen:paintTile(bb, tile)
    local r, g = tile.rect, Theme.space.s
    local inner = { x = r.x + g, y = r.y + g, w = r.w - 2 * g, h = r.h - 2 * g }
    -- Every tile gets the same hairline frame, so the grid reads as one set;
    -- the picture just solved gets a heavy one.
    local frame = tile.puzzle.id == self.marked and Theme.line.strong or Theme.line.hair
    bb:paintBorder(r.x, r.y, r.w, r.h, frame, Theme.BLACK)
    if tile.shown then
        Picture.paint(bb, tile.puzzle, inner)
    else
        if tile.cells then
            -- The faint grid with the squares filled so far already says "started".
            Picture.paint(bb, tile.puzzle, inner, { cells = tile.cells })
        else
            tile.unknown:paintIn(bb, r, "center")
        end
    end
    tile.caption:paintIn(bb, tile.caption_rect, "center")
end

function PackScreen:paint(bb)
    self.header:paint(bb)
    for __, tile in ipairs(self.tiles) do self:paintTile(bb, tile) end
    self:paintPager(bb)
end

function PackScreen:onTap(ges)
    local x, y = ges.pos.x, ges.pos.y
    local btn = self.header:buttonAt(x, y)
    if btn then
        Refresh.press(self.window, btn.rect, function(b) btn:paint(b, true) end)
        return btn.on_tap()
    end
    for __, tile in ipairs(self.tiles) do
        if Rect.contains(tile.tap_rect, x, y) then
            local r = tile.rect
            Refresh.press(self.window, r, function(b) b:invertRect(r.x, r.y, r.w, r.h) end)
            return self.app:openPuzzle(tile.puzzle)
        end
    end
end

return PackScreen
