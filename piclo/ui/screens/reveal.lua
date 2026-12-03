--[[
Reveal screen, the payoff: the finished picture drawn large in its reveal
tones (no grid, no clues), the title in display size, one line about the
time, and two actions. Also used to look at a solved picture again from the
collection ("view" mode), where the main action is "Play again".

The picture sits exactly on the board's grid, from the same placement the
game screen uses (board_placement.lua), so the grid seems to turn into the
picture. The title and time go in the band above it (where the header and
column clues were); the actions go below it in portrait and beside it in
landscape. If the title doesn't fit above, landscape stacks it beside too.
Only when the text can't fit around the grid does a general layout take over.

Each layout is a plan: it says where the text and buttons would go, or returns
nil when they don't fit, and moves nothing. layout() applies the first that
fits. A plan does rebuild the labels for its widths, so the labels on screen
are always those of the last plan tried, which is the one applied.

After a solve there is one action, back to the collection, where the new
picture is marked. When the solve finished its pack, "Next pack" (the main
action) opens the next pack's collection instead. Under the time a line
says how far the pack is ("4 of 10 in In the Woods"), when there is room
for it.
]]

local T = require("ffi/util").template
local _ = require("gettext")
local C_ = require("piclo/l10n").pgettext
local logger = require("logger")
local Base = require("piclo/ui/screens/base")
local BoardPlacement = require("piclo/ui/board_placement")
local Format = require("piclo/util/format")
local Layout = require("piclo/ui/layout")
local Picture = require("piclo/ui/picture")
local Refresh = require("piclo/ui/refresh")
local TextButton = require("piclo/ui/components/text_button")
local Theme = require("piclo/ui/theme")

local RevealScreen = setmetatable({}, { __index = Base })
RevealScreen.__index = RevealScreen

--- The secondary line under the title.
function RevealScreen.summary(data)
    if data.revealed then return _("Revealed") end
    local best = data.best and Format.duration(data.best)
    if data.mode == "view" then
        return best and T(_("Best %1"), best) or ""
    end
    local line = T(_("Solved in %1"), Format.duration(data.elapsed))
    if data.result and data.result.new_best then
        return line .. " · " .. _("New best")
    elseif best and data.best < math.floor(data.elapsed) then
        return line .. " · " .. T(_("Best %1"), best)
    end
    return line
end

-- The reveal's actions as { text, on_tap }: the main one, and an optional second.
local function actions(app, data)
    local p = data.puzzle
    local viewing = data.mode == "view"
    local play_again = { text = _("Play again"), on_tap = function() app:playAgain(p) end }
    -- After a solve the collection frames the new picture.
    local collection = { text = _("Back to collection"), on_tap = function()
        app:backToCollection(p.pack_id, not viewing and p.id or nil)
    end }
    -- The secret puzzle has no pack to go back to: back where it was opened (Settings).
    local done = { text = C_("Piclo", "Done"), on_tap = function() app:back() end }
    if viewing then return play_again, p.secret and done or collection end
    if p.secret then return done end
    if data.next_pack then
        return { text = _("Next pack"), on_tap = function() app:showNextPack(data.next_pack) end }, collection
    end
    return collection
end

--[[
data: mode ("solved" | "view"), puzzle, elapsed, best, result
({first, new_best}), revealed, next_pack (pack id, when the pack is finished),
unlocked (pack titles),
unlock_room (the board left room for an unlock line; the picture must match)
]]
function RevealScreen.new(opts)
    local app, data = opts.app, opts.data
    local self = setmetatable({ app = app, data = data, rail_side = opts.rail_side, labels = {} }, RevealScreen)
    local main, other = actions(app, data)
    self.primary = TextButton.new{ text = main.text, primary = true, on_tap = main.on_tap }
    self.buttons = { self.primary }
    if other then
        self.secondary = TextButton.new{ text = other.text, on_tap = other.on_tap }
        self.buttons[2] = self.secondary
    end
    return self
end

function RevealScreen:free()
    self:freeLabels()
    for __, b in ipairs(self.buttons) do b:free() end
end

--- "4 of 10 in In the Woods" after a solve (also a revealed one); nil when viewing.
function RevealScreen:progressText()
    if self.data.mode == "view" or self.data.puzzle.secret then return nil end
    local catalog = self.app:catalog()
    local pack = catalog:pack(self.data.puzzle.pack_id)
    local info = self.app:collection():packInfo(pack)
    return T(_("%1 of %2 in %3"), info.solved, info.total, pack.title)
end

-- (Re)builds the labels: unlock lines for a column of at most col_w, title
-- and time for title_w (default col_w).
function RevealScreen:makeLabels(col_w, title_w)
    self:freeLabels()
    local p = self.data.puzzle
    title_w = title_w or col_w
    self.title = self:label{ text = p.title, role = "title", size = "display", max_width = title_w }
    self.summary = self:label{ text = RevealScreen.summary(self.data), color = Theme.SECONDARY, max_width = title_w }
    local progress = self:progressText()
    self.progress = progress and self:label{ text = progress, color = Theme.SECONDARY, max_width = title_w }
    self.unlocked = {}
    for __, title in ipairs(self.data.unlocked or {}) do self:addUnlockLines(title, col_w) end
end

--[[
"New pack unlocked: <title>" on one line when it fits, else the pack title on
a line of its own right under "New pack unlocked:" (cut short only if even
that is too long). A continuation line has follows = true: no gap above it.
]]
function RevealScreen:addUnlockLines(title, col_w)
    local function line(text)
        return self:label{ text = text, size = BoardPlacement.UNLOCK_SIZE, color = Theme.SECONDARY,
            max_width = col_w }
    end
    local one = line(T(_("New pack unlocked: %1"), title))
    if not one.truncated then
        self.unlocked[#self.unlocked + 1] = one
        return
    end
    self.unlocked[#self.unlocked + 1] = line(_("New pack unlocked:"))
    local name = line(title)
    name.follows = true
    self.unlocked[#self.unlocked + 1] = name
end

-- Plans ---------------------------------------------------------------------

local function newPlan()
    return { text_pos = {}, buttons = {} }
end

local function placeText(plan, l, x, y)
    plan.text_pos[#plan.text_pos + 1] = { item = l, x = x, y = y }
end

local function placeButton(plan, b, x, y, w)
    plan.buttons[#plan.buttons + 1] = { button = b, x = x, y = y, w = w }
end

-- Moves everything in a plan by (dx, dy).
local function shift(plan, dx, dy)
    for __, list in ipairs({ plan.text_pos, plan.buttons }) do
        for __, pos in ipairs(list) do
            pos.x, pos.y = pos.x + dx, pos.y + dy
        end
    end
end

-- Space above an unlock line: none under the line it continues.
local function gapAbove(l)
    return l.follows and 0 or Theme.space.s
end

-- Left edge for something w wide centered on cx, kept m inside the screen.
local function centerOn(cx, w, W, m)
    return math.max(m, math.min(W - m - w, cx - math.floor(w / 2)))
end

-- A button's width in max_w. pill_max (set beside the grid): a pill's width
-- that keeps the usual margin.
local function buttonWidth(b, max_w, pill_max)
    if b.primary and pill_max and b:minWidth() <= pill_max then
        max_w = math.min(max_w, pill_max)
    end
    return b:standardWidth(max_w)
end

function RevealScreen:unlockedHeight()
    local h = 0
    for __, l in ipairs(self.unlocked) do h = h + gapAbove(l) + l.h end
    return h
end

-- Places the unlock lines going down from y, each at x_of(line); returns the y below them.
function RevealScreen:placeUnlocked(plan, y, x_of)
    for __, l in ipairs(self.unlocked) do
        y = y + gapAbove(l)
        placeText(plan, l, x_of(l), y)
        y = y + l.h
    end
    return y
end

--[[
The lines above the picture: title, time and, when it fits in max_h too,
the pack progress. Returns them and their height.
]]
function RevealScreen:aboveLines(max_h)
    local lines = { self.title, self.summary }
    local h = self.title.h + self.summary.h
    if self.progress and h + self.progress.h <= max_h then
        lines[3] = self.progress
        h = h + self.progress.h
    end
    return lines, h
end

-- Places those lines, centered on cx, in the middle of the band above the picture.
local function placeAbove(plan, lines, h, pic, cx, W, m)
    local y = math.floor((pic.y - h) / 2)
    for __, l in ipairs(lines) do
        placeText(plan, l, centerOn(cx, l.w, W, m), y)
        y = y + l.h
    end
end

--[[
Title, time, pack progress, buttons and unlock lines stacked in one column,
centered on x = 0 from y = 0: shift it into place. Returns the plan and the
column's height.
]]
function RevealScreen:columnPlan(col_w, pill_max)
    local plan, h = newPlan(), 0
    local function text(l)
        placeText(plan, l, -math.floor(l.w / 2), h)
        h = h + l.h
    end
    text(self.title)
    text(self.summary)
    if self.progress then text(self.progress) end
    h = h + Theme.space.xxl
    for __, b in ipairs(self.buttons) do
        local w = buttonWidth(b, col_w, pill_max)
        placeButton(plan, b, -math.floor(w / 2), h, w)
        h = h + Theme.touch + Theme.space.s
    end
    h = self:placeUnlocked(plan, h, function(l) return -math.floor(l.w / 2) end)
    return plan, h
end

--[[
Portrait, around the grid: title and time centered in the space above it,
the buttons side by side (main action on the right) and any unlock lines in
the space below. All centered on the screen, not the picture: the grid sits
right of center (the row clues needed room on its left), and text that
follows it reads as off-center. nil when it doesn't fit.
]]
function RevealScreen:planAround(W, H, pic)
    local m = Theme.space.xl
    self:makeLabels(W - 2 * m)
    local above, above_h = self:aboveLines(pic.y - 2 * m)
    if above_h > pic.y - 2 * m then return nil end

    local widths, row_w = {}, 0
    for k, b in ipairs(self.buttons) do
        widths[k] = buttonWidth(b, W - 2 * m)
        row_w = row_w + widths[k] + (k > 1 and Theme.space.l or 0)
    end
    if row_w > W - 2 * m then return nil end
    local below_h = Theme.touch + self:unlockedHeight()
    local bottom = pic.y + pic.h
    if H - bottom < BoardPlacement.revealRoom(#self.unlocked) then return nil end
    local y = bottom + math.floor((H - bottom - below_h) / 2)

    local plan, cx = newPlan(), math.floor(W / 2)
    placeAbove(plan, above, above_h, pic, cx, W, m)
    -- Center what's visible: shift by the difference in blank space at the
    -- row's two ends (a quiet button's padding doesn't show).
    local n = #self.buttons
    local blank = math.floor((self.buttons[1]:blankSide(widths[1]) - self.buttons[n]:blankSide(widths[n])) / 2)
    local x = centerOn(cx + blank, row_w, W, m)
    for k = n, 1, -1 do
        placeButton(plan, self.buttons[k], x, y, widths[k])
        x = x + widths[k] + Theme.space.l
    end
    self:placeUnlocked(plan, y + Theme.touch, function(l) return centerOn(cx, l.w, W, m) end)
    return plan
end

--[[
Landscape with the title and time in the band above the picture, centered
on it, and the buttons and unlock lines in the side column ({ x, w, col_w,
pill_max }), centered on the picture's middle. nil when the title doesn't fit
the band.
]]
function RevealScreen:planTitleAbove(W, H, pic, zone)
    local m = Theme.space.xl
    self:makeLabels(zone.col_w, W - 2 * m)
    local above, above_h = self:aboveLines(pic.y - 2 * m)
    if self.title.truncated or above_h > pic.y - 2 * m then return nil end

    local col_h = #self.buttons * Theme.touch + (#self.buttons - 1) * Theme.space.s + self:unlockedHeight()
    if col_h > H - 2 * m then return nil end

    local plan = newPlan()
    placeAbove(plan, above, above_h, pic, pic.x + math.floor(pic.w / 2), W, m)
    local y = pic.y + math.floor((pic.h - col_h) / 2)
    y = math.max(m, math.min(H - m - col_h, y))
    local zcx = zone.x + math.floor(zone.w / 2)
    for k, b in ipairs(self.buttons) do
        local w = buttonWidth(b, zone.col_w, zone.pill_max)
        placeButton(plan, b, zcx - math.floor(w / 2), y, w)
        y = y + Theme.touch + (k < #self.buttons and Theme.space.s or 0)
    end
    self:placeUnlocked(plan, y, function(l) return zcx - math.floor(l.w / 2) end)
    return plan
end

--[[
Landscape, beside the grid: one column in the wider side (where the row
clues or the toolbar rail were), so it gets a slim margin and buttons may
give up some padding. A pill narrows instead, when its label allows, to keep
the usual margin from the screen edge and the picture (a quiet button only
shows its text). nil when the title or a button label would have to be cut
short.
]]
function RevealScreen:planBeside(W, H, pic)
    local zone = { x = 0, w = pic.x }
    if W - (pic.x + pic.w) > zone.w then
        zone.x, zone.w = pic.x + pic.w, W - (pic.x + pic.w)
    end
    zone.col_w = zone.w - 2 * Theme.space.s
    zone.pill_max = zone.w - 2 * Theme.space.xl
    for __, b in ipairs(self.buttons) do
        if b:minWidth() > zone.col_w then return nil end
    end
    local plan = self:planTitleAbove(W, H, pic, zone)
    if plan then return plan end

    self:makeLabels(zone.col_w)
    if self.title.truncated then return nil end
    local h
    plan, h = self:columnPlan(zone.col_w, zone.pill_max)
    if h > H - 2 * Theme.space.xl then return nil end
    shift(plan, zone.x + math.floor(zone.w / 2), math.floor((H - h) / 2))
    return plan
end

-- Fallback when the text can't go around the grid: picture and text placed
-- on their own. Always fits; the picture gets its own box.
function RevealScreen:planGeneral(W, H)
    local p, m = self.data.puzzle, Theme.space.xxl
    if W > H then
        local col_w = math.floor(W / 2) - 2 * m
        self:makeLabels(col_w)
        local plan, text_h = self:columnPlan(col_w)
        shift(plan, math.floor(W * 3 / 4), math.floor((H - text_h) / 2))
        plan.box = { x = m, y = m, w = math.floor(W / 2) - 2 * m, h = H - 2 * m }
        return plan
    end
    local col_w = W - 2 * m
    self:makeLabels(col_w)
    local plan, text_h = self:columnPlan(col_w)
    -- At most ~70% of the width, so even a 5x5 picture keeps a calm margin.
    local bw = math.min(W - 2 * m, math.floor(W * 0.7))
    local scale = Layout.fitPicture(p.w, p.h, bw, H - text_h - 3 * m)
    local pic_h = p.h * scale
    -- Center picture plus text as one block.
    local top = math.floor((H - pic_h - m - text_h) / 2)
    shift(plan, math.floor(W / 2), top + pic_h + m)
    plan.box = { x = math.floor((W - bw) / 2), y = top, w = bw, h = pic_h }
    return plan
end

function RevealScreen:layout(dimen)
    local W, H = dimen.w, dimen.h
    local p = self.data.puzzle
    local placement = BoardPlacement.compute(p, W, H,
        { rail_side = self.rail_side, unlock_room = self.data.unlock_room })
    local plan
    if placement.geom then
        local pic = BoardPlacement.pictureBox(placement.geom)
        -- A wide grid in landscape keeps its buttons under it, as in portrait.
        if placement.landscape and p.w <= p.h then
            plan = self:planBeside(W, H, pic)
        else
            plan = self:planAround(W, H, pic)
        end
        if plan then
            plan.box = pic
        else
            logger.info("piclo: reveal text does not fit around the board for", p.id)
        end
    end
    plan = plan or self:planGeneral(W, H)
    self.box, self.text_pos = plan.box, plan.text_pos
    for __, pos in ipairs(plan.buttons) do
        pos.button:setRect(pos.x, pos.y, pos.w, Theme.touch)
    end
end

function RevealScreen:paint(bb)
    Picture.paint(bb, self.data.puzzle, self.box)
    for __, pos in ipairs(self.text_pos) do
        pos.item:paint(bb, pos.x, pos.y)
    end
    for __, b in ipairs(self.buttons) do b:paint(bb) end
end

function RevealScreen:onTap(ges)
    local x, y = ges.pos.x, ges.pos.y
    for __, b in ipairs(self.buttons) do
        if b:contains(x, y) then
            Refresh.press(self.window, b.rect, function(bb) b:paint(bb, true) end)
            return b.on_tap()
        end
    end
end

return RevealScreen
