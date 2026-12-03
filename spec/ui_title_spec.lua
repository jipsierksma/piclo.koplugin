--[[
Headless specs for the title screen and the Packs screen (see
spec/ui_harness.lua): Continue or Play, the pack list, paging and the way
back out.
]]

local H = require("ui_harness")
local Theme = require("piclo/ui/theme")
local UIManager = require("ui/uimanager")

local host, app
local function launch(...)
    host, app = H.launch(...)
    return host, app
end
local top, gesture, tapRect, shot, clean = H.top, H.gesture, H.tapRect, H.shot, H.clean

--- From the title screen to the Packs screen.
local function openPacks()
    tapRect(host.screen.packs_row.rect)
    assert.are.equal("packs", top())
end

describe("title screen", function()
    it("starts with the first pack in the card and a light menu", function()
        launch()
        app:back()
        local home = host.screen
        assert.are.equal("start", home.spot.kind)
        assert.are.equal("Start", home.primary.text)
        assert.are.equal("First Steps", home.card_title.widget.text)
        assert.are.equal("4 pictures to discover", home.card_sub.widget.text)
        assert.is_not_nil(home.thumb)
        assert.is_nil(home.header)
        assert.are.equal("0 of 71 solved", home.packs_row.aside.widget.text)
        assert.are.equal(4, #home.rows)
        assert.is_false(home.close_row.chevron)
        shot("home_start")
        clean()
        tapRect(home.primary.rect)
        assert.are.equal("game", top())
        assert.are.equal(app:catalog().packs[1].puzzles[1], app.game.puzzle)
    end)

    it("offers the next puzzle in a card once one was played", function()
        launch()
        app:back()
        app:progress():markSolved(app:catalog().packs[1].puzzles[1].id, 30)
        app:render()
        local home = host.screen
        assert.are.equal("Play", home.primary.text)
        assert.are.equal("First Steps · 2", home.card_title.widget.text)
        assert.are.equal("7×7 · New", home.card_sub.widget.text)
        -- A faint empty 5x5 grid in the card: its lines are gray, its cells white.
        H.settle()
        local th = home.thumb
        local found = false
        for x = th.x + 1, th.x + th.w - 2 do
            local v = require("device").screen.bb:get(x, th.y + math.floor(th.h / 2))
            if v == 0xAA then found = true end
        end
        assert.is_true(found, "faint grid lines in the card")
        shot("home_play")
        clean()
        tapRect(home.thumb)
        assert.are.equal("game", top())
        assert.are.equal(app:catalog().packs[1].puzzles[2], app.game.puzzle)
    end)

    it("shows the latest picture when everything is solved, with Packs only once", function()
        launch()
        app:back()
        local clock = 0
        app:progress().clock = function() clock = clock + 1 return clock end
        for __, pack in ipairs(app:catalog().packs) do
            for _, p in ipairs(pack.puzzles) do app:progress():markSolved(p.id, 10) end
        end
        local starter = app:catalog().packs[1].puzzles[3]
        app:progress().puzzles[starter.id].solved_at = clock + 1
        app:render()
        local home = host.screen
        assert.are.equal("done", home.spot.kind)
        assert.are.equal(starter, home.spot.puzzle)
        assert.is_nil(home.primary)
        shot("home_done")
        clean()
        tapRect(home.packs_row.rect)
        assert.are.equal("packs", top())
        for __, row in ipairs(host.screen.rows) do assert.is_true(row.done) end
        assert.are.equal("71 of 71 solved", host.screen.summary.widget.text)
        shot("packs_complete")
        clean()
    end)

    for _, size in ipairs({ { 1264, 1680 }, { 1680, 1264 }, { 758, 1024 }, { 600, 800 }, { 800, 600 } }) do
        it("spaces logo, card and menu evenly at " .. size[1] .. "x" .. size[2], function()
            launch(size[1], size[2])
            app:back()
            app:progress():markSolved(app:catalog().packs[1].puzzles[1].id, 30)
            app:render()
            local home = host.screen
            local logo, thumb = home.logo, home.thumb
            assert.is_not_nil(logo)
            assert.is_not_nil(thumb)
            local first, last = home.rows[1].rect, home.rows[#home.rows].rect
            assert.is_true(last.y + last.h <= size[2])
            assert.is_true(home.primary.rect.x + home.primary.rect.w <= size[1])
            local gaps = { logo.y, thumb.y - (logo.y + logo.h) }
            if size[1] > size[2] then
                -- Landscape: logo and card stay together, centered.
                assert.is_true(thumb.x + thumb.w <= first.x)
                assert.is_true(gaps[2] <= Theme.space.xxl)
                gaps = { logo.y, size[2] - (thumb.y + thumb.h) }
            else
                gaps[3] = first.y - (thumb.y + thumb.h)
                gaps[4] = size[2] - (last.y + last.h)
            end
            for k = 2, #gaps do assert.is_true(math.abs(gaps[k] - gaps[1]) <= #gaps, "even gaps") end
            clean()
        end)
    end

    -- As fb:scaleBySize in KOReader's framebuffer with a DPI override.
    local function withDpi(dpi, fn)
        local Screen = require("device").screen
        local original = Screen.scaleBySize
        Screen.scaleBySize = function(self, px)
            return math.ceil(px * (math.min(self.w, self.h) / 600 + dpi / 160) / 2)
        end
        local ok, err = pcall(fn)
        Screen.scaleBySize = original
        Theme.update()
        if not ok then error(err, 0) end
    end

    it("gives up the logo, not the menu, when a large DPI leaves too little height", function()
        withDpi(400, function()
            launch(600, 800)
            app:back()
            local home = host.screen
            assert.is_nil(home.logo)
            assert.is_not_nil(home.thumb)
            assert.are.equal(4, #home.rows)
            assert.is_true(home.primary.rect.w > 0)
            clean()
            tapRect(home.close_row.rect)
            assert.are.equal(0, #UIManager.stack)
        end)
    end)

    it("still has its menu when even the card doesn't fit", function()
        withDpi(1200, function()
            launch(1264, 1680)
            app:back()
            local home = host.screen
            assert.is_nil(home.thumb)
            assert.are.equal(4, #home.rows)
            H.settle()
            tapRect(home.close_row.rect)
            assert.are.equal(0, #UIManager.stack)
        end)
    end)

    it("keeps the menu and the card without a logo, both ways round", function()
        local Icons = require("piclo/ui/icons")
        local aspect = Icons.aspect
        Icons.aspect = function() return nil end
        local ok, err = pcall(function()
            for __, size in ipairs({ { 758, 1024 }, { 1024, 758 } }) do
                launch(size[1], size[2])
                app:back()
                assert.is_nil(host.screen.logo)
                assert.is_not_nil(host.screen.thumb)
                assert.are.equal(4, #host.screen.rows)
                clean()
            end
        end)
        Icons.aspect = aspect
        if not ok then error(err, 0) end
    end)

    it("shows the version in the settings header", function()
        launch()
        app:back()
        tapRect(host.screen.settings_row.rect)
        assert.are.equal("Piclo 0.4.0", host.screen.header.aside)
        clean()
    end)

    it("goes back from a collection to the packs, the title and out", function()
        launch()
        app:back()
        openPacks()
        tapRect(host.screen.rows[1].rect)
        assert.are.equal("pack", top())
        tapRect(host.screen.header.back.rect)
        assert.are.equal("packs", top())
        tapRect(host.screen.header.back.rect)
        assert.are.equal("home", top())
        tapRect(host.screen.close_row.rect)
        assert.are.equal(0, #UIManager.stack)
    end)

    it("pages through many packs and remembers the page", function()
        launch(600, 800)
        app:back()
        local catalog = app:catalog()
        local packs = catalog.packs
        -- Solved, so every pack on every page opens.
        for _, pack in ipairs(packs) do
            for _, p in ipairs(pack.puzzles) do app:progress():markSolved(p.id, 10) end
        end
        for k = 1, 9 do
            local copy = {}
            for key, v in pairs(packs[1]) do copy[key] = v end
            copy.id, copy.title, copy.unlock = "extra" .. k, "Extra " .. k, nil
            packs[#packs + 1] = copy
            catalog.by_pack[copy.id] = copy
        end
        openPacks()
        local screen = host.screen
        assert.is_true(screen.pages > 1)
        assert.is_not_nil(screen.pager)
        clean()
        local first = screen.rows[1].pack
        gesture("swipe", 300, 400, { direction = "west" })
        assert.are.equal(2, screen.page)
        assert.is_true(first ~= screen.rows[1].pack)
        clean()
        local row = screen.rows[1]
        tapRect(row.rect)
        assert.are.equal("pack", top())
        app:back()
        assert.are.equal(2, host.screen.page)
        assert.are.equal(row.pack, host.screen.rows[1].pack)
        for k = 1, 9 do
            catalog.by_pack["extra" .. k] = nil
            packs[#packs] = nil
        end
    end)
end)
