-- Explai: explain code, ask about it, trace its callers and find implementations,
-- in a floating window next to the code, using GitHub Copilot.
local M = {}

M.config = {
  model = "claude-sonnet-5.5", -- any id from :ExplaiModel
  effort = "default",
  word_count = 60, -- length of the short explanation
  context_lines = 20, -- surrounding lines sent along as context
  max_width = 90,
  max_height = 25,
  border = "rounded",
}

local state_file = vim.fn.stdpath("data") .. "/explai.json"

local function load_state()
  local ok, lines = pcall(vim.fn.readfile, state_file)
  local data = ok and require("explai.util").decode(table.concat(lines, "\n")) or nil
  return type(data) == "table" and data or {}
end

local function save_state(data)
  pcall(vim.fn.writefile, { vim.json.encode(data) }, state_file)
end

function M.settings()
  local c = M.config
  local effort = c.effort ~= "default" and c.effort or nil
  return {
    model = c.model,
    effort = effort,
    responses = c.responses,
    label = c.model .. (effort and (" · " .. effort) or ""),
  }
end

local function choose(model, requested)
  local levels = { "default" }
  local supported = (model.supports or {}).reasoning_effort
  if type(supported) == "table" then
    vim.list_extend(levels, supported)
  end
  local function apply(level)
    if not level then
      return
    end
    if not vim.tbl_contains(levels, level) then
      return vim.notify(
        "Explai: supported effort levels for " .. model.id .. " are " .. table.concat(levels, ", "),
        vim.log.levels.WARN
      )
    end
    local endpoints = model.endpoints or {}
    local responses = vim.tbl_contains(endpoints, "/responses") and not vim.tbl_contains(endpoints, "/chat/completions")
    M.config.model, M.config.effort, M.config.responses = model.id, level, responses
    save_state({ model = model.id, effort = level, responses = responses })
    vim.notify("Explai · Copilot · " .. model.id .. " · " .. level)
  end
  if requested or #levels == 1 then
    return apply(requested or "default")
  end
  local current = model.id == M.config.model and M.config.effort or "default"
  vim.ui.select(levels, {
    prompt = model.name .. " · reasoning effort",
    format_item = function(level)
      return (level == current and "● " or "  ") .. (level == "default" and "Copilot default" or level)
    end,
  }, apply)
end

local function picker(id, effort)
  require("explai.copilot").models(function(err, models)
    if err then
      return vim.notify("Explai: " .. err, vim.log.levels.ERROR)
    end
    local available = {}
    for _, model in ipairs(models) do
      local paths = model.endpoints or {}
      if #paths == 0 or vim.tbl_contains(paths, "/chat/completions") or vim.tbl_contains(paths, "/responses") then
        if id == model.id then
          return choose(model, effort)
        end
        table.insert(available, model)
      end
    end
    if id or #available == 0 then
      return vim.notify("Explai: Copilot model unavailable. Use :ExplaiModel to choose another.", vim.log.levels.WARN)
    end
    vim.ui.select(available, {
      prompt = "GitHub Copilot · " .. M.settings().label,
      format_item = function(m)
        return (m.id == M.config.model and "● " or "  ") .. m.name .. "  (" .. m.id .. ")"
      end,
    }, function(choice)
      if choice then
        choose(choice)
      end
    end)
  end)
end

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})
  local saved = load_state()
  if saved.model then
    M.config.model = saved.model
    M.config.effort = saved.effort or "default"
    M.config.responses = saved.responses == true
  end

  local ui = require("explai.ui")
  ui.setup_highlights()
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("explai_hl", { clear = true }),
    callback = ui.setup_highlights,
  })

  local cmd = vim.api.nvim_create_user_command

  cmd("Explai", function(o)
    local explain = require("explai.explain")
    explain.run(explain.selection(o), o.bang)
  end, { range = true, bang = true, desc = "Explai: explain the selection or current line (! = detailed)" })

  cmd("ExplaiFunction", function(o)
    require("explai.explain").enclosing(o.bang)
  end, { bang = true, desc = "Explai: explain the enclosing function" })

  cmd("ExplaiAsk", function(o)
    local explain = require("explai.explain")
    local sel = explain.selection(o)
    local function go(q)
      if q and vim.trim(q) ~= "" then
        explain.run(sel, o.bang, vim.trim(q))
      end
    end
    if o.args ~= "" then
      go(o.args)
    else
      vim.ui.input({ prompt = "Ask Explai: " }, go)
    end
  end, { range = true, bang = true, nargs = "*", desc = "Explai: ask a question about the selection" })

  cmd("ExplaiFind", function(o)
    require("explai.find").run(o.args)
  end, { nargs = "*", desc = "Explai: find where something is implemented" })

  cmd("ExplaiCallers", function(o)
    require("explai.callers").run(o.args)
  end, { nargs = "*", desc = "Explai: trace how the function at the cursor is reached" })

  cmd("ExplaiLast", function()
    ui.reopen()
  end, { desc = "Explai: show the last result again" })

  cmd("ExplaiHistory", function()
    ui.history()
  end, { desc = "Explai: browse recent results" })

  cmd("ExplaiClose", function()
    ui.close()
  end, { desc = "Explai: close the popup" })

  cmd("ExplaiModel", function(o)
    picker(o.fargs[1], o.fargs[1] and (o.fargs[2] or "default"))
  end, { nargs = "*", desc = "Explai: choose Copilot model and effort" })

  cmd("ExplaiEffort", function(o)
    picker(M.config.model, o.fargs[1])
  end, { nargs = "?", desc = "Explai: change reasoning effort" })
end

return M
