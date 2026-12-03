--[[
The secret puzzle: the logo's "piclo" as "pic" over "lo", opened by tapping
the credit line in Settings five times. It belongs to no pack, so it stays
out of the solved totals and the home card, and a game in play is put aside
while it's open.
]]

local H = require("ui_harness")
local UIManager = require("ui/uimanager")
local Solver = require("piclo/model/solver")
local SettingsScreen = require("piclo/ui/screens/settings")

local top, tapRect, clean = H.top, H.tapRect, H.clean
local function screen() return H.host.screen end

local function launchHome()
    H.launch()
    if top() == "help" then H.app:back() end
end

local function tapCredits(n)
    for _ = 1, n do tapRect(screen().credits_rect) end
end

local function openSecret()
    H.app:showSettings()
    tapCredits(SettingsScreen.SECRET_TAPS)
end

describe("secret puzzle", function()
    it("is the logo's letters, 13x16, and line logic solves it", function()
        local _, app = H.launch()
        local p = assert(app:secretPuzzle())
        assert.are.equal(13, p.w)
        assert.are.equal(16, p.h)
        assert.is_true(p.secret)
        assert.is_true(Solver.validate(p))
    end)

    it("opens after five taps on the credit line, not four", function()
        launchHome()
        H.app:showSettings()
        tapCredits(SettingsScreen.SECRET_TAPS - 1)
        assert.are.equal("settings", top())
        -- Another tap in between (here on the title) starts the count over.
        H.gesture("tap", math.floor(screen().dimen.w / 2), 5)
        tapCredits(1)
        assert.are.equal("settings", top())
        tapCredits(SettingsScreen.SECRET_TAPS - 1)
        assert.are.equal("game", top())
        assert.are.equal("Piclo", screen().header.title)
        -- No block lines every 5 squares: only hairlines inside the border.
        local g = screen().board.geom
        assert.is_false(g.blocks)
        assert.are.equal(g.lines.hair, g:colLineWeight(5))
        assert.are.equal(g.lines.hair, g:rowLineWeight(10))
        H.shot("secret_board")
        clean()
    end)

    it("stays out of the totals and the home card", function()
        launchHome()
        H.app:openPuzzle(H.app:catalog().packs[1].puzzles[2])
        H.tapCell(screen(), 1, 1)
        H.app:back()
        openSecret()
        H.tapCell(screen(), 1, 8)
        H.app:back()
        H.app:back()
        assert.are.equal("home", top())
        local spot = H.app:collection():spotlight()
        assert.are.equal("continue", spot.kind)
        assert.are.equal(H.app:catalog().packs[1].puzzles[2].id, spot.puzzle.id)
        H.app:progress():markSolved("secret/logo", 30)
        local solved, total = H.app:collection():totals()
        assert.are.equal(0, solved)
        assert.are.equal(71, total)
        clean()
    end)

    it("reveals with Done back to Settings, then shows its picture with Play again", function()
        launchHome()
        openSecret()
        H.solveByTapping(screen(), H.app.game)
        UIManager:runScheduled()
        assert.are.equal("reveal", top())
        assert.is_nil(screen().progress)
        assert.are.equal(1, #screen().buttons)
        H.shot("secret_reveal")
        tapRect(screen().primary.rect)
        assert.are.equal("settings", top())
        -- Solved: the credit line now opens the picture.
        tapCredits(SettingsScreen.SECRET_TAPS)
        assert.are.equal("reveal", top())
        assert.are.equal(2, #screen().buttons)
        tapRect(screen().secondary.rect)
        assert.are.equal("settings", top())
        clean()
    end)

    it("puts the game in play aside and gives it back", function()
        launchHome()
        H.app:openPuzzle(H.app:catalog().packs[1].puzzles[2])
        local game = H.app.game
        H.tapCell(screen(), 1, 1)
        -- Settings from the game's menu, then the secret puzzle.
        H.app:showSettings()
        tapCredits(SettingsScreen.SECRET_TAPS)
        assert.are.equal("Piclo", screen().header.title)
        -- Its own menu leads to Settings again: no second secret puzzle on top.
        H.app:showSettings()
        tapCredits(SettingsScreen.SECRET_TAPS)
        assert.are.equal("settings", top())
        H.app:back()
        -- Practice from the secret puzzle's menu comes back to it.
        local secret = H.app.game
        H.app:showHelp()
        H.app:startPractice(1)
        H.app:back()
        H.app:back()
        assert.are.equal(secret, H.app.game)
        H.app:back()
        H.app:back()
        assert.are.equal("game", top())
        assert.are.equal(game, H.app.game)
        assert.are.equal(game, screen().game)
        assert.is_false(H.app.nav:hasSide())
        clean()
    end)

    it("is cleared by Reset all progress", function()
        launchHome()
        openSecret()
        H.tapCell(screen(), 1, 8)
        H.app:back()
        assert.is_true(H.app:progress():inProgress("secret/logo"))
        H.app:resetProgress()
        assert.is_false(H.app:progress():inProgress("secret/logo"))
        clean()
    end)
end)
