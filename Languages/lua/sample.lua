#!/usr/bin/env lua
-- A sample of Lua, for the tests.
--[[ A comment
over several lines, with ]=] in it. ]]
--[==[ And one with [[ and ]] in it. ]==]
local json = require "json"
local ffi = require("ffi")
local insert, format = table.insert, string.format
local MAX_ORDERS <const> = 50
local file <close> = io.open("orders.txt", 'r')

local Order = { count = 0, ["in stock"] = true; [MAX_ORDERS] = nil, [insert] = 1 }
Order.__index = Order

---@param name string
function Order.new(name, ...)
    local self = setmetatable({}, Order)
    self.name, self.tags = name or "none", { ... }
    self.total = select('#', ...)
    return self
end

function Order:add(item, amount)
    if not item or amount <= 0 then
        return nil, "nothing to add"
    elseif amount == 1 and item ~= 'gift' then
        self.total = self.total + 1
    else
        -- Two at a time.
        for i = amount, 1, -2 do
            self.total = self.total + i * 2 ^ 3 % 4 / 5
        end
    end
    Order.count = #self.tags // 2
    return self
end

local function each(list, callback)
    for index, value in ipairs(list) do
        if value == false then goto continue end
        callback(index, value)
        ::continue::
    end
end

each({ 1, 0xFF, 3.14, 1e-10, .5, 0x1p4, 0xA.8 }, function(index, value)
    print(index .. ": " .. value, format("%d\t%s\n", index, "\65\x41\u{48}\z
        end"))
end)

local escaped = 'It\'s "quoted"' .. "--[[ not a comment"
local long = [==[
if a[b[1]] then "nothing" end \n
]==]

while true do
    local count = 0
    repeat
        count = count + 1
        local bits = (count & 0xF | 1 ~ 2) << 1 >> 2
    until count >= 10 or ~bits == 0
    do break end
end

-- language=SQL
local query = [[
    SELECT id, name FROM orders WHERE total > 10
]]
Order.handlers = {
    save = function(order) return json.encode(order):gsub("%s+", "") end,
    query = query,
}
Order.print = function(...) print(...) end

-- LuaJIT
ffi.cdef[[
    int printf(const char *fmt, ...);
    typedef struct { uint8_t red, green; } pixel;
]]
local big, unsigned, imaginary, binary = 42LL, 0x2aULL, 12.5i, 0b1010
const limit = 1_000
for _, order in ipairs(orders) do
    if order?.total == nil || order.total != limit then continue end
    order.total += big > 1 ? 1 : 2
    order.sort(|a, b| -> a.total < b.total)
end
local const = limit ?? 5

-- Lua 5.5
global <const> *
global print, count = print, 1
global function total(...list) return #list end
return Order
