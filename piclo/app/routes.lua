--[[
Moving around, mixed into App (piclo/app.lua): which screen each route builds,
and every change of screen. The stack itself and the rule for side boards are
in piclo/app/navigator.lua; the game in play is in piclo/app/play.lua, which
this part calls.

Screens are rebuilt from data and settings each time they show, so a changed
setting takes effect as soon as its screen is back on top.
]]

local UIManager = require("ui/uimanager")
local Coach = require("piclo/coach")
local GameScreen = require("piclo/ui/screens/game")
local HelpScreen = require("piclo/ui/screens/help")
local HomeScreen = require("piclo/ui/screens/home")
local Host = require("piclo/ui/host")
local PackScreen = require("piclo/ui/screens/pack")
local PacksScreen = require("piclo/ui/screens/packs")
local RevealScreen = require("piclo/ui/screens/reveal")
local SettingsScreen = require("piclo/ui/screens/settings")
local T = require("ffi/util").template
local _ = require("gettext")
local C_ = require("piclo/l10n").pgettext

local Routes = {}

-- Seconds the finished grid stays up before the reveal.
Routes.REVEAL_DELAY = 0.8

-- A practice board: guided, no menu or timer, and nothing is saved.
local function buildPractice(app, k)
    local n = #app:lessons()
    return GameScreen.new{
        app = app,
        game = app.game,
        title = T(_("Practice %1 of %2"), k, n),
        highlight_done = app:setting("highlight_done"),
        hold_action = app:setting("hold_action"),
        rail_side = app:setting("rail_side"),
        practice = {
            coach = Coach.new(app:lessons()[k]),
            button = k < n and _("Next practice") or C_("Piclo", "Done"),
            on_button = function()
                if k < n then app:startPractice(k + 1, true) else app:finishPractice() end
            end,
        },
    }
end

local function buildGame(app)
    local p = app.game.puzzle
    local deghost = app:setting("deghost_every")
    return GameScreen.new{
        app = app,
        game = app.game,
        -- e.g. "Around the House · 7"; the secret puzzle has no pack
        title = p.secret and p.title or T(_("%1 · %2"), app:catalog():pack(p.pack_id).title, p.number),
        deghost_every = (deghost and deghost > 0) and deghost or nil,
        highlight_done = app:setting("highlight_done"),
        hold_action = app:setting("hold_action"),
        show_timer = app:setting("show_timer"),
        rail_side = app:setting("rail_side"),
        unlock_room = not p.secret and app:collection():wouldUnlock(p),
    }
end

-- The screen for each route name; only builds, changes nothing.
local BUILDERS = {
    home = function(app) return HomeScreen.new{ app = app } end,
    help = function(app, route) return HelpScreen.new{ app = app, first_run = route.first_run } end,
    settings = function(app, route) return SettingsScreen.new{ app = app, cleared = route.cleared } end,
    packs = function(app, route) return PacksScreen.new{ app = app, page = route.page } end,
    pack = function(app, route)
        return PackScreen.new{ app = app, pack = app:catalog():pack(route.pack_id), page = route.page,
            marked = route.marked }
    end,
    game = function(app, route)
        if route.practice then return buildPractice(app, route.practice) end
        return buildGame(app)
    end,
    reveal = function(app, route)
        return RevealScreen.new{ app = app, data = route.data, rail_side = app:setting("rail_side") }
    end,
}

function Routes:build(route)
    return BUILDERS[route.name](self, route)
end

--- Opens the app on its home screen (with help first, on the very first run).
function Routes:open()
    -- Still open but covered, e.g. a home-screen plugin put itself on top
    -- when the device woke: rendering would stay out of sight, so close
    -- (which saves) and open again on top.
    -- Also when a close is pending: start over rather than close under the player.
    if self.host and (self.close_task or UIManager:getTopmostVisibleWidget() ~= self.host) then
        self:close()
    end
    if not self.host then
        self.host = Host:new{ app = self }
        UIManager:show(self.host)
    end
    -- Also covers saves from before unlocks were remembered.
    self:collection():recordUnlocks()
    self.nav:reset({ { name = "home" } })
    if not self:progress().seen_help then
        self:progress():setSeenHelp()
        self.nav:push({ name = "help", first_run = true })
    end
    self:render()
end

--[[
Shows the top route. The timer runs only while the board is on screen, and a
board that comes back on screen picks up the mistake checking set meanwhile.
]]
function Routes:render(refresh)
    local route, game = self.nav:top(), self.game
    if game then
        if route.name == "game" then
            game:setMistakeMode(route.practice and "off" or self:setting("mistakes"))
            game:resume()
        else
            game:pause()
        end
    end
    self.host:setScreen(self:build(route), refresh)
end

function Routes:push(route)
    self.nav:push(route)
    self:render()
end

function Routes:replaceTop(route, refresh)
    self.nav:replaceTop(route)
    self:render(refresh)
end

--[[
Takes the top route off: leaving a side board brings back the game held for
it, and leaving a board ends its game.
]]
function Routes:popRoute()
    local top = self.nav:pop()
    if top and top.side then
        self:stopGame()
        self.game = top.held
    elseif top and top.name == "game" then
        self:stopGame()
    end
end

function Routes:back()
    self:cancelReveal()
    self:popRoute()
    if self.nav:depth() == 0 then
        self:closeSoon()
    else
        self:render()
    end
end

--[[
Leaving: the window stays a moment (dropping taps) before it closes, so the
second tap of a double tap can't open something in the file browser below.
]]
function Routes:closeSoon()
    if not self.host or Host.TAP_GUARD <= 0 then return self:close() end
    self.host:guard()
    self.close_task = function()
        self.close_task = nil
        self:close()
    end
    UIManager:scheduleIn(Host.TAP_GUARD, self.close_task)
end

function Routes:showHelp()
    self:push{ name = "help" }
end

function Routes:showSettings()
    self:push{ name = "settings" }
end

function Routes:showPacks()
    self:push{ name = "packs" }
end

function Routes:showPack(pack_id)
    self:push{ name = "pack", pack_id = pack_id }
end

--- Paged screens remember their page so back returns to it.
function Routes:rememberPage(page)
    local top = self.nav:top()
    if top then top.page = page end
end

-- Practice ----------------------------------------------------------------

--[[
Opens practice puzzle k on a fresh board. By default as a side board over How
to play, which can be opened from a game's menu; with `replace`, in the place
of the practice before it.
]]
function Routes:startPractice(k, replace)
    local puzzle = self:lessons()[k].puzzle
    local route = { name = "game", practice = k }
    if replace then
        self:stopGame()
        self:startPracticeGame(puzzle)
        self:replaceTop(route)
    else
        local held = self:holdGame()
        self:startPracticeGame(puzzle)
        self.nav:pushSide(route, held)
        self:render()
    end
end

--[[
"Done" after the last practice moves on rather than back to How to play:
on the first run to the first puzzle, otherwise to wherever How to play
was opened from.
]]
function Routes:finishPractice()
    self:popRoute()
    local help = self.nav:top()
    if help and help.name == "help" then self.nav:pop() end
    local spot = self:collection():spotlight()
    if help and help.first_run and spot.puzzle and not self.game then
        return self:openPuzzle(spot.puzzle)
    end
    self:render()
end

-- Puzzles -----------------------------------------------------------------

--- The route for a puzzle: unsolved opens the board, solved and revealed their picture.
function Routes:puzzleRoute(puzzle)
    local progress = self:progress()
    local revealed = progress:isRevealed(puzzle.id)
    if revealed or progress:isSolved(puzzle.id) then
        return { name = "reveal", data = {
            mode = "view",
            puzzle = puzzle,
            best = progress:best(puzzle.id),
            revealed = revealed,
        } }
    end
    self:startGame(puzzle)
    return { name = "game" }
end

function Routes:openPuzzle(puzzle)
    -- Leaving a collection for a puzzle ends its "just solved" moment.
    local top = self.nav:top()
    if top and top.name == "pack" then top.marked = nil end
    self:push(self:puzzleRoute(puzzle))
end

--[[
"Continue" on the home card: back to the board as it was left. Unlike a tile
in the collection this always means the board, also when a puzzle whose
solution was shown is being played again.
]]
function Routes:continuePuzzle(puzzle)
    self:startGame(puzzle)
    self:push{ name = "game" }
end

--[[
The secret puzzle, from the credit line in Settings, as a side board: Settings
can be opened from a game's menu. Only one at a time, as the secret puzzle's
own menu leads to Settings too.
]]
function Routes:openSecret()
    local puzzle = self:secretPuzzle()
    if not puzzle or self.nav:hasSide() then return end
    local held = self:holdGame()
    self.nav:pushSide(self:puzzleRoute(puzzle), held)
    self:render()
end

function Routes:playAgain(puzzle)
    self:progress():restart(puzzle.id)
    self:startGame(puzzle)
    self:replaceTop{ name = "game" }
end

--- Clears the board in play and shows it again.
function Routes:restartGame()
    if not self.game then return end
    self:clearGame()
    self:render()
end

--- "Show solution": on to the picture, with the puzzle recorded as revealed.
function Routes:showSolution()
    if not self.game then return end
    self:replaceTop({ name = "reveal", data = self:recordReveal() }, "full")
end

-- Records the solve, then shows the reveal after a short pause.
function Routes:onSolved(game)
    local data = self:recordSolve(game)
    self.reveal_task = function()
        self.reveal_task = nil
        if not self.host then return end
        self.game = nil
        self:replaceTop({ name = "reveal", data = data }, "full")
    end
    UIManager:scheduleIn(self.REVEAL_DELAY, self.reveal_task)
end

function Routes:cancelReveal()
    if self.reveal_task then
        UIManager:unschedule(self.reveal_task)
        self.reveal_task = nil
    end
end

--- Forgets all puzzle progress (settings stay) and lands on Settings, saying so.
function Routes:resetProgress()
    self:cancelReveal()
    self:forgetProgress()
    self.nav:reset({ { name = "home" }, { name = "settings", cleared = true } })
    self:render()
end

-- Collections -------------------------------------------------------------

--[[
From a reveal to the pack's collection, reusing it from the stack if
present. Otherwise (the puzzle came from the home card) the collection
takes the reveal's place, so back goes home rather than to Packs.
marked (optional): the puzzle id just solved, which the collection frames.
]]
function Routes:backToCollection(pack_id, marked)
    local route = self.nav:popTo(function(r) return r.name == "pack" and r.pack_id == pack_id end)
    if not route then
        route = { name = "pack", pack_id = pack_id }
        self.nav:replaceTop(route)
    end
    route.marked = marked
    -- Open on the page with the new picture.
    if marked then route.page = nil end
    self:render()
end

--[[
From the reveal of a pack's last puzzle to the next pack's collection. It
takes the place of the reveal and the finished pack's collection, so back
goes where that collection would have: Packs, or home.
]]
function Routes:showNextPack(pack_id)
    self.nav:pop()
    local below = self.nav:top()
    if below and below.name == "pack" then self.nav:pop() end
    self:push{ name = "pack", pack_id = pack_id }
end

return Routes
