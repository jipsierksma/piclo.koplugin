-- The quick action for SimpleUI's home screen: added when SimpleUI is
-- installed, opening the live Piclo, and failing soft otherwise.
local SimpleUI = require("piclo/simpleui")
local logger = require("logger")

local MODULES = { SimpleUI.MODULE, "apps/filemanager/filemanager", "apps/reader/readerui" }

-- Runs fn with the given modules in package.loaded, then puts back what was there.
local function with(loaded, fn)
    local saved = {}
    for _, name in ipairs(MODULES) do
        saved[name] = package.loaded[name]
        package.loaded[name] = loaded[name]
    end
    local ok, err = pcall(fn)
    for _, name in ipairs(MODULES) do package.loaded[name] = saved[name] end
    if not ok then error(err, 0) end
end

local function fakeQA()
    local qa = { actions = {} }
    function qa.register(desc) qa.actions[desc.id] = desc end
    return qa
end

local function fakePiclo()
    local p = { opened = 0 }
    function p:onPicloOpen() self.opened = self.opened + 1 end
    return p
end

describe("SimpleUI quick action", function()
    it("is added when SimpleUI is installed, with an icon in the plugin", function()
        local qa = fakeQA()
        with({ [SimpleUI.MODULE] = qa }, function()
            assert.is_true(SimpleUI.register("."))
        end)
        local desc = qa.actions.piclo
        assert.is_not_nil(desc)
        assert.are.equal("Piclo", desc.label)
        assert.is_false(desc.is_in_place)
        local f = io.open(desc.icon)
        assert.is_not_nil(f)
        if f then f:close() end
    end)

    it("opens the Piclo of the open book, or else of the file manager", function()
        local qa = fakeQA()
        local in_fm, in_book = fakePiclo(), fakePiclo()
        local fm = { instance = { piclo = in_fm } }
        local reader = { instance = nil }
        with({ [SimpleUI.MODULE] = qa, ["apps/filemanager/filemanager"] = fm,
               ["apps/reader/readerui"] = reader }, function()
            SimpleUI.register(".")
            qa.actions.piclo.execute({})
            assert.are.equal(1, in_fm.opened)
            reader.instance = { piclo = in_book }
            fm.instance = nil
            qa.actions.piclo.execute({})
            assert.are.equal(1, in_book.opened)
            -- Nothing live: nothing to open, and no error.
            reader.instance = nil
            qa.actions.piclo.execute({})
        end)
    end)

    it("does nothing without SimpleUI", function()
        with({}, function()
            assert.is_false(SimpleUI.register("."))
        end)
    end)

    it("fails soft when SimpleUI's interface changed", function()
        local warned = 0
        local warn = logger.warn
        logger.warn = function() warned = warned + 1 end
        with({ [SimpleUI.MODULE] = { register = function() error("changed") end } }, function()
            assert.is_false(SimpleUI.register("."))
        end)
        with({ [SimpleUI.MODULE] = {} }, function()
            assert.is_false(SimpleUI.register("."))
        end)
        logger.warn = warn
        assert.are.equal(1, warned)
    end)
end)
