--[[
SimpleUI (a home-screen plugin) lets other plugins add quick actions, which
it offers next to its own for the home screen, its bottom bar and Quick
Settings. When it's installed, Piclo adds one that opens the app, with an
icon in SimpleUI's line style (piclo/icons/simpleui.svg).

It has to be registered before SimpleUI builds its bars: SimpleUI drops the
actions it doesn't know at that point. KOReader starts plugins in folder
order, piclo before simpleui, so registering from Piclo:init is in time.
Fails soft: without SimpleUI, or if its interface changes, nothing happens.
]]

local logger = require("logger")

local SimpleUI = {}

-- Stable: SimpleUI saves the places it was put by this id.
SimpleUI.ACTION_ID = "piclo"
SimpleUI.MODULE = "features/sui_quickactions"

-- The Piclo of the file manager or of the open book, whichever is live.
local function livePiclo()
    local ReaderUI = package.loaded["apps/reader/readerui"]
    local FileManager = package.loaded["apps/filemanager/filemanager"]
    local ui = (ReaderUI and ReaderUI.instance) or (FileManager and FileManager.instance)
    return ui and ui.piclo
end

--- Adds the quick action if SimpleUI is installed; true when it was added.
function SimpleUI.register(path)
    local QA = package.loaded[SimpleUI.MODULE]
    if not QA then
        local ok, mod = pcall(require, SimpleUI.MODULE)
        if not ok then return false end
        QA = mod
    end
    if type(QA) ~= "table" or type(QA.register) ~= "function" then return false end
    local ok, err = pcall(QA.register, {
        id = SimpleUI.ACTION_ID,
        -- The name, as in the app's own screens; SimpleUI lets people rename it.
        label = "Piclo",
        icon = path .. "/piclo/icons/simpleui.svg",
        is_in_place = false,
        execute = function()
            local piclo = livePiclo()
            if piclo then piclo:onPicloOpen() end
        end,
    })
    if not ok then
        logger.warn("piclo: SimpleUI quick action not added:", err)
        return false
    end
    return true
end

return SimpleUI
