--[[
The game in play, mixed into App (piclo/app.lua): starting and letting go of
it, recording how it ended, and the debounced progress writes.

This part knows nothing about screens: piclo/app/routes.lua calls it, never
the other way round. It records what happened and hands back what the next
screen needs.
]]

local UIManager = require("ui/uimanager")
local Game = require("piclo/game")

local Play = {}

-- At most one progress write per this many seconds while playing.
Play.FLUSH_DELAY = 5

function Play:startGame(puzzle)
    self:stopGame()
    local progress = self:progress()
    self.game = Game.new{
        puzzle = puzzle,
        cells = progress:board(puzzle),
        elapsed = progress:elapsed(puzzle.id),
    }
    self.game:resume()
    -- Continue on the home card is for the packs' puzzles.
    if not puzzle.secret then progress:setLastPuzzle(puzzle.id) end
end

--- Puts a fresh practice board in play; nothing about it is saved.
function Play:startPracticeGame(puzzle)
    self.game = Game.new{ puzzle = puzzle, practice = true }
end

function Play:saveGame()
    local game = self.game
    if not game or game.solved or game.practice then return end
    local progress, p = self:progress(), game.puzzle
    -- A solved puzzle opens on its picture, and Play again starts over: a board
    -- saved while replaying it could never be picked up again.
    if progress:isSolved(p.id) then return end
    progress:saveBoard(p.id, game.board.cells, p.w * p.h, game:elapsed(), game.board:isEmpty())
end

--- Saves and lets go of the game (leaving its screen).
function Play:stopGame()
    if not self.game then return end
    self.game:pause()
    self:saveGame()
    self.game = nil
    self:flush()
end

--[[
Saves and pauses the game in play and lets go of it, for a board opened over
it. Returns it (nil if there is none), to put back in self.game later.
]]
function Play:holdGame()
    local game = self.game
    if game then
        game:pause()
        self:flush()
    end
    self.game = nil
    return game
end

--- Clears the board in play and starts its time over.
function Play:clearGame()
    self.game:restart()
    self:saveGame()
    self:scheduleFlush()
end

--[[
"Show solution": records the puzzle as revealed (not solved) and lets go of
the game. Returns the data for its reveal screen.
]]
function Play:recordReveal()
    local game = self.game
    game:pause()
    local progress, p = self:progress(), game.puzzle
    -- Asked before recording, like the game screen did: the board's room for
    -- an unlock line has to match the picture's.
    local unlock_room = not p.secret and self:collection():wouldUnlock(p)
    progress:saveBoard(p.id, nil, 0, game:elapsed(), true)
    progress:markSolved(p.id, game:elapsed(), true)
    self.game = nil
    self:flush()
    return {
        mode = "solved",
        puzzle = p,
        revealed = true,
        next_pack = not p.secret and self:collection():nextPackAfter(p) or nil,
        unlocked = {},
        unlock_room = unlock_room,
    }
end

--- Records a solved game. Returns the data for its reveal screen.
function Play:recordSolve(game)
    local progress, p, collection = self:progress(), game.puzzle, self:collection()
    local locked_before = collection:lockedPacks()
    local unlock_room = not p.secret and collection:wouldUnlock(p)
    progress:saveBoard(p.id, nil, 0, game:elapsed(), true)
    local result = progress:markSolved(p.id, game:elapsed())
    local unlocked = collection:newlyUnlocked(locked_before)
    collection:recordUnlocks()
    self:flush()
    return {
        mode = "solved",
        puzzle = p,
        elapsed = game:elapsed(),
        best = progress:best(p.id),
        result = result,
        next_pack = not p.secret and collection:nextPackAfter(p) or nil,
        unlock_room = unlock_room,
        unlocked = unlocked,
    }
end

--- Forgets all puzzle progress (settings stay) and drops the game in play.
function Play:forgetProgress()
    self.game = nil
    self:progress():resetAll()
    self:flush()
end

function Play:scheduleFlush()
    if self.flush_pending then return end
    self.flush_pending = true
    UIManager:scheduleIn(self.FLUSH_DELAY, self.flush_task)
end

--- Writes progress now (also cancels a pending debounced write).
function Play:flush()
    if self.flush_pending then
        UIManager:unschedule(self.flush_task)
        self.flush_pending = false
    end
    self:saveGame()
    if self._progress then self._progress:flush() end
end

function Play:onMove()
    self:saveGame()
    self:scheduleFlush()
end

return Play
