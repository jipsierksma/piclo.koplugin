--[[
What screens with pages share: turning them with swipes and the page-turn keys,
and the page indicator. Extends screens/base; a screen extends this the same
way and provides:
  self.page, self.dimen, self.window
  layout(dimen)     lays out self.page, and calls layoutPager
  pageCount()       how many pages it has now
  remembers_page    (optional) true to have back return to the page it was on
]]

local T = require("ffi/util").template
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local Base = require("piclo/ui/screens/base")
local Theme = require("piclo/ui/theme")

local Paged = setmetatable({}, { __index = Base })

function Paged:changePage(delta)
    local page = self.page + delta
    if page < 1 or page > self:pageCount() then return end
    self.page = page
    if self.remembers_page then self.app:rememberPage(page) end
    self:layout(self.dimen)
    UIManager:setDirty(self.window, "ui")
end

function Paged:onSwipe(ges)
    if ges.direction == "west" then
        self:changePage(1)
    elseif ges.direction == "east" then
        self:changePage(-1)
    end
end

function Paged:onPageKey(forward)
    self:changePage(forward and 1 or -1)
end

--- Builds the page indicator in a row across a screen W wide at y; none for a single page.
function Paged:layoutPager(W, y)
    self.pager = nil
    local pages = self:pageCount()
    if pages <= 1 then return end
    self.pager = self:label{ text = T(_("%1 / %2"), self.page, pages), size = "caption", color = Theme.SECONDARY }
    self.pager_rect = { x = 0, y = y, w = W, h = Theme.touch }
end

function Paged:paintPager(bb)
    if self.pager then self.pager:paintIn(bb, self.pager_rect, "center") end
end

return Paged
