--[[
The screen stack: a list of routes, each { name = "home" | "help" | "packs" |
"pack" | "game" | "reveal" | "settings", ... } with what its screen needs.
Back pops one, so it returns to wherever the screen was opened from: a
collection opened from Packs goes back to Packs, one reached from the home
card goes back home.

A side board is a route opened over the game in play: a practice board or the
secret puzzle. It keeps that game (nil if there was none) in route.held until
it leaves the stack, when the game is back in play. Replacing a route stays on
the same side board: the next practice, or the secret puzzle's reveal.

Pure Lua. Only the stack lives here; piclo/app/routes.lua does the rest.
]]

local Navigator = {}
Navigator.__index = Navigator

function Navigator.new()
    return setmetatable({ routes = {} }, Navigator)
end

--- The route on screen, or nil when the stack is empty.
function Navigator:top()
    return self.routes[#self.routes]
end

function Navigator:depth()
    return #self.routes
end

--- Starts over with these routes (none by default); any held games are let go.
function Navigator:reset(routes)
    self.routes = routes or {}
end

function Navigator:push(route)
    self.routes[#self.routes + 1] = route
end

--- Pushes a side board over `held`, the game put aside for it (or nil).
function Navigator:pushSide(route, held)
    route.side, route.held = true, held
    self:push(route)
end

--- Puts a route in the top one's place, on the same side board if it was one.
function Navigator:replaceTop(route)
    local top = self:top()
    if top then route.side, route.held = top.side, top.held end
    self.routes[math.max(1, #self.routes)] = route
end

--- Takes the top route off and returns it (nil when the stack is empty).
function Navigator:pop()
    return table.remove(self.routes)
end

--[[
Pops down to the topmost route that matches(route), and returns it. Leaves the
stack as it is and returns nil when none does.
]]
function Navigator:popTo(matches)
    for k = #self.routes, 1, -1 do
        if matches(self.routes[k]) then
            for j = #self.routes, k + 1, -1 do self.routes[j] = nil end
            return self.routes[k]
        end
    end
    return nil
end

--- True when a side board is anywhere on the stack.
function Navigator:hasSide()
    for __, route in ipairs(self.routes) do
        if route.side then return true end
    end
    return false
end

return Navigator
