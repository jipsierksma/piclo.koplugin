--[[
Hit test for rects given as {x, y, w, h} tables. Pure Lua.
]]

local Rect = {}

--- True when (x, y) is inside; the right and bottom edges belong to what's next to it.
function Rect.contains(r, x, y)
    return x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h
end

return Rect
