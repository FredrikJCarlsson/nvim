-- nvim --headless -u NONE -i NONE -l local/explai.nvim/tests/popup.lua
vim.opt.runtimepath:prepend("local/explai.nvim")
local api = vim.api
local requests = {}
package.loaded["explai.copilot"] = {
  stream = function(opts, delta, done)
    table.insert(requests, opts.messages)
    delta("**Answer " .. #requests .. "**")
    done()
    return function() end
  end,
}
require("explai").setup()
local ui = require("explai.ui")
vim.o.hidden = true
vim.bo.filetype = "lua"
local source = api.nvim_get_current_buf()
api.nvim_buf_set_lines(0, 0, -1, false, {
  "local function outer()",
  "  local function inner(x)",
  "    return x + 1",
  "  end",
  "end",
})
api.nvim_win_set_cursor(0, { 3, 5 })
vim.cmd("ExplaiFunction")
local code = requests[1][2].content:match("Code:\n```lua\n(.-)\n```")
assert(code == "local function inner(x)\n    return x + 1\n  end", code)
local function press(key)
  local fn = vim.fn.maparg(key, "n", false, true).callback
  assert(fn, key)
  fn()
end
local function check(relative)
  local c = api.nvim_win_get_config(0)
  assert(c.relative == relative, vim.inspect(c))
  for _, chunks in ipairs({ c.title, c.footer }) do
    local text = ""
    for _, chunk in ipairs(chunks) do
      text = text .. chunk[1]
    end
    print(c.width, text)
    assert(vim.fn.strdisplaywidth(text) <= c.width)
  end
end
check("win")
press("p")
assert(api.nvim_get_current_buf() == source)
vim.cmd("ExplaiLast")
check("editor")
press("p")
check("win")
press("p")
vim.cmd("enew")
assert(ui.is_open())
vim.cmd("ExplaiLast")
vim.ui.input = function(_, cb)
  cb("What if x is nil?")
end
press("a")
check("editor")
assert(requests[2][2].content == requests[1][2].content)
assert(requests[2][3].content == "**Answer 1**")
assert(requests[2][4].content == "What if x is nil?")
for _ = 1, 5 do
  press("a")
end
assert(#requests[7] == 8)
press("p")
assert(api.nvim_win_get_buf(api.nvim_win_get_config(0).win) == source)
check("win")
press("q")
assert(not ui.is_open())
print("Explai popup tests passed")
