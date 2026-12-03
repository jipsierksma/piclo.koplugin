local Rect = require("piclo/ui/rect")

describe("Rect.contains", function()
    local r = { x = 10, y = 20, w = 5, h = 3 }

    it("includes the left and top edges", function()
        assert.is_true(Rect.contains(r, 10, 20))
    end)

    it("includes the last pixel", function()
        assert.is_true(Rect.contains(r, 14, 22))
    end)

    it("leaves out the right and bottom edges", function()
        assert.is_false(Rect.contains(r, 15, 21))
        assert.is_false(Rect.contains(r, 12, 23))
    end)

    it("leaves out what's before it", function()
        assert.is_false(Rect.contains(r, 9, 21))
        assert.is_false(Rect.contains(r, 12, 19))
    end)

    it("is empty at no size", function()
        assert.is_false(Rect.contains({ x = 0, y = 0, w = 0, h = 0 }, 0, 0))
    end)
end)
