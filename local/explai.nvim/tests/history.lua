-- From the config root: nvim --headless -u NONE -i NONE -l local/explai.nvim/tests/history.lua
vim.opt.runtimepath:prepend("local/explai.nvim")
local requests = {}
package.loaded["explai.copilot"] = {
  stream = function(opts, delta, done)
    table.insert(requests, { model = opts.model, delta = delta, done = done })
    return function() end
  end,
}
local plugin = require("explai")
plugin.setup()
plugin.config.model = "first"
local explain = require("explai.explain")
local ui = require("explai.ui")
vim.api.nvim_buf_set_lines(0, 0, -1, false, { "foo bar" })
local sel = explain.selection({ range = 0, line1 = 1, line2 = 1 })
local function ask(text)
  local selection = vim.deepcopy(sel)
  selection.text = text
  explain.run(selection, false)
end
local function finish(text)
  requests[#requests].delta(text)
  requests[#requests].done()
  ui.close()
end

ask("foo")
assert(vim.api.nvim_get_current_win() ~= sel.win, "popup should open focused")
ask("foo")
assert(#requests == 1, "duplicate stream")
vim.api.nvim_set_current_win(sel.win)
requests[1].delta("part one")
assert(vim.api.nvim_get_current_win() == sel.win, "streaming stole focus")
finish("first foo")
ask("bar")
assert(#requests == 2, "same length selection reused")
finish("first bar")
plugin.config.model = "second"
ask("bar")
assert(#requests == 3 and requests[3].model == "second", "old model reused")
finish("second bar")
ask("bar")
assert(#requests == 3, "cache miss")
ui.close()
ask("cancel")
ui.close()
finish("late response")
ask("fail")
requests[#requests].done("offline")
ui.close()
vim.ui.select = function(items, opts, choose)
  assert(#items == 3, "history should contain three distinct successes")
  assert(opts.format_item(items[1]):find("second bar"))
  choose(items[3])
end
vim.cmd("ExplaiHistory")
local chosen = ui.current_id()
assert(chosen and #requests == 5)
ui.close()
vim.cmd("ExplaiLast")
assert(ui.current_id() == chosen)
ui.close()
print("Explai history and cache tests passed")
