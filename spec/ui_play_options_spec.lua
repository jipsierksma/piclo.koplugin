--[[
Headless UI specs for settings and the play helpers (see spec/ui_harness.lua):
the settings screen, the more menu and its sheets, hints, mistake checking,
the header timer, the hold action and the landscape rail side.
]]

local H = require("ui_harness")
local Cell = require("piclo/model/cell")
local Event = require("ui/event")
local Game = require("piclo/game")
local Theme = require("piclo/ui/theme")
local UIManager = require("ui/uimanager")

local gesture, tapRect, tapCell, cellPoint = H.gesture, H.tapRect, H.tapCell, H.cellPoint
local shot, clean, top = H.shot, H.clean, H.top

--- Opens settings from the home menu.
local function openSettings(w, h)
    H.launch(w, h)
    if top() == "help" then H.app:back() end
    tapRect(H.host.screen.settings_row.rect)
    assert.are.equal("settings", top())
    return H.host.screen
end

--- The settings entry for a key on the current page.
local function entry(screen, key)
    for __, e in ipairs(screen.pages[screen.page]) do
        if e.row and (e.row.key == key or e.row.action == key) then return e end
    end
end

--- Taps the segment showing `text` in a settings row.
local function choose(screen, key, text)
    local seg = entry(screen, key).control
    for k, item in ipairs(seg.items) do
        if item.text == text then return tapRect(seg.segs[k]) end
    end
    error("no segment " .. text)
end

--- Plays a puzzle with some settings already saved.
local function playWith(settings, pack, n, w, h)
    H.launch(w, h)
    for k, v in pairs(settings) do H.app:setSetting(k, v) end
    if top() == "help" then H.app:back() end
    H.app:openPuzzle(H.app:catalog().packs[pack or 2].puzzles[n or 1])
    H.settle()
    return H.host.screen, H.app.game
end

-- A cell that is empty in the solution.
local function wrongCell(game)
    local p = game.puzzle
    for r = 1, p.h do
        for c = 1, p.w do
            if not p:isFilled(r, c) then return r, c end
        end
    end
end

describe("settings screen", function()
    for __, size in ipairs({ { 1264, 1680 }, { 1680, 1264 }, { 1072, 1448 }, { 758, 1024 }, { 800, 600 } }) do
        it("draws in bounds at " .. size[1] .. "x" .. size[2], function()
            local screen = openSettings(size[1], size[2])
            assert.is_true(#screen.pages >= 1)
            for p = 1, #screen.pages do
                screen.page = p
                screen:layout(screen.dimen)
                for __, e in ipairs(screen.pages[p]) do
                    if e.rect then
                        assert.is_true(e.rect.y + e.rect.h <= size[2])
                        if e.control then assert.is_true(e.control.rect.x + e.control.rect.w <= size[1]) end
                    end
                end
            end
            if size[1] == 1264 then
                assert.are.equal(1, #screen.pages, "one page on the Oasis")
                shot("settings_portrait")
            end
            clean()
        end)
    end

    it("saves a switch and a choice at once", function()
        local screen = openSettings()
        tapRect(entry(screen, "show_timer").rect)
        assert.is_false(H.app:setting("show_timer"))
        assert.is_false(entry(screen, "show_timer").control.on)
        choose(screen, "mistakes", "Instant")
        assert.are.equal("instant", H.app:setting("mistakes"))
        assert.are.equal("instant", entry(screen, "mistakes").control.selected)
        assert.is_nil(entry(screen, "mistakes").note, "the control says it all")
        choose(screen, "deghost_every", "Never")
        assert.are.equal(0, H.app:setting("deghost_every"))
        H.host:handleEvent(Event:new("FlushSettings"))
        clean()
    end)

    it("resets all progress after confirming", function()
        local screen = openSettings()
        local first = H.app:catalog().packs[1].puzzles[1]
        H.app:progress():markSolved(first.id, 30)
        tapRect(entry(screen, "reset").rect)
        local sheet = H.host.sheet
        assert.are.equal("confirm", sheet.kind)
        shot("settings_reset_confirm")
        tapRect(sheet.ok_btn.rect)
        assert.is_nil(H.host.sheet)
        assert.is_false(H.app:progress():isSolved(first.id))
        assert.are.equal("settings", top())
        assert.are.equal("All progress cleared", entry(H.host.screen, "reset").note.widget.text)
        H.app:back()
        assert.are.equal("home", top())
    end)

    it("keeps progress when the reset is cancelled", function()
        local screen = openSettings()
        local first = H.app:catalog().packs[1].puzzles[1]
        H.app:progress():markSolved(first.id, 30)
        tapRect(entry(screen, "reset").rect)
        tapRect(H.host.sheet.cancel_btn.rect)
        assert.is_nil(H.host.sheet)
        assert.is_true(H.app:progress():isSolved(first.id))
    end)
end)

describe("more menu", function()
    local function openMenu()
        local screen, game = playWith({})
        tapRect(screen.header.right.rect)
        local sheet = H.host.sheet
        assert.are.equal("menu", sheet.kind)
        return screen, game, sheet
    end

    local function item(sheet, text)
        for __, row in ipairs(sheet.rows) do
            if row.item.text == text then return row end
        end
    end

    it("lets the panel show the pressed button before the menu paints", function()
        local screen = playWith({})
        UIManager:takeRefreshes()
        local before = UIManager.yields
        tapRect(screen.header.right.rect)
        assert.are.equal(before + 1, UIManager.yields)
        local modes = {}
        for _, r in ipairs(UIManager:takeRefreshes()) do modes[#modes + 1] = r.mode end
        assert.are.equal("fast", modes[1])
        assert.is_not_nil(H.host.sheet)
    end)

    it("shows the time played and closes on a tap outside or the back key", function()
        local _, _, sheet = openMenu()
        assert.truthy(sheet.subtitle.widget.text:find("^Played for "))
        shot("game_more_menu")
        clean()
        H.gesture("tap", 5, Theme.header_h + 5)
        assert.is_nil(H.host.sheet)
        assert.are.equal("game", top())
        tapRect(H.host.screen.header.right.rect)
        H.host:handleEvent(Event:new("Close"))
        assert.is_nil(H.host.sheet)
        assert.are.equal("game", top())
    end)

    it("ignores the board while open", function()
        local screen, game = openMenu()
        tapCell(screen, 1, 1)
        assert.is_true(game.board:isEmpty())
    end)

    it("restarts a started puzzle after confirming", function()
        local screen, game = playWith({})
        tapCell(screen, 1, 1)
        tapRect(screen.header.right.rect)
        tapRect(item(H.host.sheet, "Restart puzzle").rect)
        assert.are.equal("confirm", H.host.sheet.kind)
        tapRect(H.host.sheet.ok_btn.rect)
        assert.is_nil(H.host.sheet)
        assert.is_true(H.app.game.board:isEmpty())
        assert.are.equal(game, H.app.game)
        assert.are.equal("game", top())
    end)

    it("shows the solution as revealed, not solved", function()
        local _, game, sheet = openMenu()
        local p = game.puzzle
        tapRect(item(sheet, "Show solution").rect)
        tapRect(H.host.sheet.ok_btn.rect)
        assert.are.equal("reveal", top())
        assert.are.equal("Revealed", H.host.screen.summary.widget.text)
        assert.is_true(H.app:progress():isRevealed(p.id))
        assert.is_false(H.app:progress():isSolved(p.id))
        assert.is_nil(H.app:collection():continueTarget())
        clean()
        -- The collection shows the picture, with the title in gray.
        tapRect(H.host.screen.primary.rect)
        assert.are.equal("pack", top())
        local tile = H.host.screen.tiles[p.number]
        assert.is_true(tile.shown)
        assert.is_false(tile.solved)
        shot("pack_revealed")
        tapRect(tile.rect)
        assert.are.equal("reveal", top())
        assert.are.equal("Revealed", H.host.screen.summary.widget.text)
    end)

    it("continues a revealed puzzle being played again on its board", function()
        local _, game, sheet = openMenu()
        local p = game.puzzle
        tapRect(item(sheet, "Show solution").rect)
        tapRect(H.host.sheet.ok_btn.rect)
        H.app:playAgain(p)
        tapCell(H.host.screen, 1, 1)
        local state = H.app:progress():record(p.id).state
        assert.is_not_nil(state)
        while top() ~= "home" do H.app:back() end
        local home = H.host.screen
        assert.are.equal("continue", home.spot.kind)
        tapRect(home.primary.rect)
        assert.are.equal("game", top())
        assert.are.equal(p, H.app.game.puzzle)
        assert.are.equal(state, H.app:progress():record(p.id).state)
        assert.are.equal(Cell.FILLED, H.app.game:cell(1, 1))
        -- The collection still opens its picture.
        H.app:back()
        H.app:openPuzzle(p)
        assert.are.equal("reveal", top())
        clean()
    end)

    it("doesn't keep a board for a solved puzzle being played again", function()
        local _, screen, game = H.play(1, 1)
        local p = game.puzzle
        H.solveByTapping(screen, game)
        UIManager:runScheduled()
        H.app:playAgain(p)
        tapCell(H.host.screen, 1, 1)
        H.app:back()
        assert.is_nil(H.app:progress():record(p.id).state)
        assert.is_true(H.app:progress():isSolved(p.id))
        assert.is_nil(H.app:collection():continueTarget())
        clean()
    end)

    it("opens settings and returns to the game with them applied", function()
        local _, _, sheet = openMenu()
        tapRect(item(sheet, "Settings").rect)
        assert.are.equal("settings", top())
        assert.is_nil(H.app.game.running_since)
        choose(H.host.screen, "mistakes", "On request")
        H.host:handleEvent(Event:new("Suspend"))
        H.host:handleEvent(Event:new("Resume"))
        assert.is_nil(H.app.game.running_since)
        H.app:back()
        assert.are.equal("game", top())
        assert.is_not_nil(H.app.game.running_since)
        assert.truthy(H.host.screen.toolbar.check_btn)
        assert.are.equal("request", H.app.game.mistakes)
    end)
end)

describe("hints", function()
    it("fills one line as one undo step and highlights its clues", function()
        local screen, game = playWith({})
        tapRect(screen.toolbar.hint_btn.rect)
        assert.is_false(game.board:isEmpty())
        assert.truthy(game.focus)
        shot("game_hint")
        clean()
        tapRect(screen.toolbar.undo_btn.rect)
        assert.is_true(game.board:isEmpty())
        assert.is_nil(game.focus)
    end)

    it("can finish a puzzle", function()
        local screen, game = playWith({}, 1, 1)
        for __ = 1, 25 do
            if game.solved then break end
            tapRect(screen.toolbar.hint_btn.rect)
        end
        assert.is_true(game.solved)
        UIManager:runScheduled()
        assert.are.equal("reveal", top())
    end)
end)

describe("mistake checking", function()
    it("has no check button unless checking is on request", function()
        local screen = playWith({ mistakes = "off" })
        assert.is_nil(screen.toolbar.check_btn)
        screen = playWith({ mistakes = "instant" })
        assert.is_nil(screen.toolbar.check_btn)
    end)

    it("marks wrong squares on request and says how many", function()
        -- Without the timer, which shares the header's message place.
        local screen, game = playWith({ mistakes = "request", show_timer = false })
        local r, c = wrongCell(game)
        tapCell(screen, r, c)
        assert.are.equal(Cell.FILLED, game:cell(r, c))
        tapRect(screen.toolbar.check_btn.rect)
        assert.are.equal("wrong", game:mark((r - 1) * game.puzzle.w + c))
        -- The message sits beside the title, which stays.
        assert.are.equal("1 square is wrong", screen.header.aside)
        assert.are.equal(screen.title, screen.header.title)
        shot("game_check")
        clean()
        -- the next move clears the message
        tapCell(screen, r, c)
        assert.is_nil(screen.header.aside)
    end)

    it("keeps a wrong fill hatched and draws a wrong cross heavy", function()
        local screen, game = playWith({ mistakes = "request" })
        local p = game.puzzle
        local fr, fc = wrongCell(game)
        tapCell(screen, fr, fc)
        -- A cross on a square that belongs filled.
        local cr, cc
        for r = 1, p.h do
            for c = 1, p.w do
                if not cr and p:isFilled(r, c) then cr, cc = r, c end
            end
        end
        tapRect(screen.toolbar.tools.segs[2])
        tapCell(screen, cr, cc)
        tapRect(screen.toolbar.check_btn.rect)
        assert.are.equal("2 squares are wrong", screen.header.aside)
        -- The heavy cross is black at the cell's center; the hatch leaves
        -- white between its stripes, the heavy cross doesn't at the center.
        local x, y = H.cellPoint(screen, cr, cc)
        assert.are.equal(0, require("device").screen.bb:get(x, y))
        clean()
    end)

    it("keeps the toolbar in place whether or not checking is on", function()
        local off = playWith({})
        local hint_off = off.toolbar.hint_btn.rect
        local on = playWith({ mistakes = "request" })
        assert.are.same(hint_off, on.toolbar.hint_btn.rect)
        -- Undo and redo sit side by side.
        local u, r = on.toolbar.undo_btn.rect, on.toolbar.redo_btn.rect
        assert.are.equal(u.x + u.w, r.x)
    end)

    it("says so when there are no mistakes", function()
        local screen = playWith({ mistakes = "request" })
        tapRect(screen.toolbar.check_btn.rect)
        assert.are.equal("No mistakes so far", screen.header.aside)
    end)

    it("turns a wrong fill into a marked cross at once when instant", function()
        local screen, game = playWith({ mistakes = "instant" })
        local r, c = wrongCell(game)
        tapCell(screen, r, c)
        assert.are.equal(Cell.CROSSED, game:cell(r, c))
        assert.are.equal("rejected", game:mark((r - 1) * game.puzzle.w + c))
        assert.are.equal("That square stays empty", screen.header.aside)
        clean()
    end)
end)

describe("other settings", function()
    it("shows minutes played in the header and moves on with the clock", function()
        local screen, game = playWith({ show_timer = true })
        assert.are.equal("0 min", screen.header.aside)
        game.elapsed_before = 125
        UIManager:runScheduled()
        assert.are.equal("2 min", screen.header.aside)
        assert.are.equal(1, #UIManager.tasks)
        shot("game_timer")
        clean()
        H.app:back()
        assert.are.equal(0, #UIManager.tasks)
    end)

    it("keeps the header timer going while the menu is open", function()
        local screen, game = playWith({ show_timer = true })
        tapRect(screen.header.right.rect)
        assert.is_not_nil(H.host.sheet)
        UIManager:takeRefreshes()
        game.elapsed_before = 65
        UIManager:runScheduled()
        assert.are.equal("1 min", screen.header.aside)
        local painted = false
        for __, r in ipairs(UIManager:takeRefreshes()) do
            if r.region and r.region.y < screen.header.rect.y + screen.header.rect.h then painted = true end
        end
        assert.is_true(painted, "header refreshed above the sheet")
        clean()
    end)

    it("starts with the header timer and checking on request", function()
        local screen = playWith({})
        assert.are.equal("0 min", screen.header.aside)
        assert.is_not_nil(screen.toolbar.check_btn)
        screen = playWith({ show_timer = false })
        assert.is_nil(screen.header.aside)
    end)

    it("crosses with a hold whatever the tool when set to", function()
        local screen, game = playWith({ hold_action = "cross" })
        game:setTool(Game.TOOL_CROSS)
        gesture("hold", cellPoint(screen, 1, 1))
        gesture("hold_release", cellPoint(screen, 1, 1))
        assert.are.equal(Cell.CROSSED, game:cell(1, 1))
    end)

    it("leaves gray clues black when highlighting is off", function()
        local screen = playWith({ highlight_done = false })
        assert.is_false(screen.board.highlight_done)
    end)

    it("puts the landscape rail on the left, and the reveal follows the board", function()
        local screen, game = playWith({ rail_side = "left" }, 2, 1, 1680, 1264)
        assert.are.equal(0, screen.toolbar.rect.x)
        assert.is_true(screen.board.geom.board.x > screen.toolbar.rect.w)
        local grid = H.gridBox(screen)
        shot("game_rail_left")
        H.solveByTapping(screen, game)
        UIManager:runScheduled()
        assert.are.same(grid, H.host.screen.box)
        clean()
    end)
end)
