--[[
What screens that build labels share: they are kept in self.labels, to be freed
together when the layout is redone or the screen goes. A screen extends this
with setmetatable({}, { __index = Base }) and starts with labels = {}.
]]

local Label = require("piclo/ui/components/label")

local Base = {}

--- Builds a label (see Label.new) that lasts until freeLabels.
function Base:label(opts)
    local l = Label.new(opts)
    self.labels[#self.labels + 1] = l
    return l
end

function Base:freeLabels()
    Label.freeAll(self.labels)
    self.labels = {}
end

return Base
