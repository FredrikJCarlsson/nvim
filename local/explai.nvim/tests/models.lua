-- nvim --headless -u NONE -i NONE -l local/explai.nvim/tests/models.lua
vim.opt.runtimepath:prepend("local/explai.nvim")
vim.env.XDG_DATA_HOME = vim.fn.tempname()
vim.fn.mkdir(vim.fn.stdpath("data"), "p")
local copilot = require("explai.copilot")
local models = {
  {
    id = "chat",
    name = "Chat",
    endpoints = { "/chat/completions" },
    supports = { reasoning_effort = { "low", "high" } },
  },
  { id = "response", name = "Response", endpoints = { "/responses" }, supports = { reasoning_effort = { "medium" } } },
}
copilot.models = function(cb)
  cb(nil, models)
end
copilot.token = function(cb)
  cb(nil, { api = "https://example.invalid", token = "fake" })
end
local requests = {}
vim.system = function(cmd, opts, exit)
  local body = vim.json.decode(table.concat(vim.fn.readfile(cmd[#cmd]:sub(2)), ""))
  table.insert(requests, body)
  local responses = cmd[#cmd - 2]:match("/responses$")
  assert(not body.responses)
  if opts.stdout then
    local payload = responses and { type = "response.output_text.delta", delta = "ok" }
      or { choices = { { delta = { content = "ok" } } } }
    opts.stdout(nil, "data: " .. vim.json.encode(payload) .. "\n")
    exit({ code = 0 })
  else
    exit({
      code = 0,
      stdout = vim.json.encode({
        output = {
          { type = "function_call", call_id = "one", name = "finish", arguments = "{}" },
        },
      }),
    })
  end
  return {}
end
local plugin = require("explai")
plugin.setup()
vim.ui.select = function(items, _, cb)
  if items == models or items[1] == models[1] then
    return cb(items[1])
  end
  assert(vim.deep_equal(items, { "default", "low", "high" }))
  cb("high")
end
local ui = require("explai.ui")
local function run()
  vim.cmd("Explai")
  assert(vim.wait(1000, function()
    return not ui.is_loading()
  end))
  ui.focus()
  assert(vim.api.nvim_get_current_line() == "ok")
  ui.close()
end
vim.cmd("ExplaiModel")
run()
assert(requests[1].reasoning_effort == "high")
vim.cmd("ExplaiEffort default")
run()
assert(requests[2] and not requests[2].reasoning_effort)
vim.ui.select = function(_, _, cb)
  cb(nil)
end
vim.cmd("ExplaiModel")
assert(plugin.config.model == "chat")
vim.cmd("ExplaiModel response medium")
package.loaded.explai = nil
plugin = require("explai")
plugin.setup()
assert(plugin.config.responses and plugin.config.effort == "medium")
run()
assert(requests[3].reasoning.effort == "medium" and requests[3].input[1].role == "user")
local done
copilot.complete({
  model = "response",
  responses = true,
  reasoning_effort = "medium",
  messages = {},
  tools = { { ["function"] = { name = "finish" } } },
  tool_choice = { ["function"] = { name = "finish" } },
}, function(err, msg)
  assert(not err and msg.tool_calls[1].id == "one")
  done = true
end)
assert(vim.wait(1000, function()
  return done
end))
assert(requests[4].tools[1].name == "finish" and requests[4].tool_choice.name == "finish")
print("Explai model and effort tests passed")
