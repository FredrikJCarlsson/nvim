local M = {}

M.styles = { "snacks", "dashboard", "menu" }

M.groups = {
  { name = "Build", key = "b", icon = " ", hl = "DiagnosticOk", match = { "^build", "^rebuild", "^clean", "^compile" }, tag = "BUILD" },
  { name = "Test", key = "t", icon = "󰙨 ", hl = "DiagnosticWarn", match = { "test" }, tag = "TEST" },
  { name = "Deploy", key = "d", icon = " ", hl = "DiagnosticInfo", match = { "deploy", "flash", "upload", "sync" } },
  { name = "Debug", key = "g", icon = " ", hl = "DiagnosticError", match = { "gdb", "debug server", "attach" } },
  { name = "Other", key = "o", icon = " ", hl = "Comment", match = {} },
}

for i, g in ipairs(M.groups) do
  g.idx = i
end

local status_icons = {
  RUNNING = { "󰑮 ", "DiagnosticWarn" },
  SUCCESS = { " ", "DiagnosticOk" },
  FAILURE = { " ", "DiagnosticError" },
  CANCELED = { " ", "Comment" },
  PENDING = { " ", "Comment" },
}

local state_file = vim.fn.stdpath("data") .. "/taskui_style"

function M.style()
  if vim.g.taskui_style then
    return vim.g.taskui_style
  end
  local ok, lines = pcall(vim.fn.readfile, state_file)
  vim.g.taskui_style = ok and lines[1] and vim.tbl_contains(M.styles, lines[1]) and lines[1] or "snacks"
  return vim.g.taskui_style
end

function M.set_style(style)
  vim.g.taskui_style = style
  pcall(vim.fn.writefile, { style }, state_file)
end

local function group_of(tmpl)
  local name = tmpl.name:lower()
  for _, g in ipairs(M.groups) do
    for _, pat in ipairs(g.match) do
      if name:find(pat) then
        return g
      end
    end
  end
  for _, g in ipairs(M.groups) do
    if g.tag and vim.tbl_contains(tmpl.tags or {}, g.tag) then
      return g
    end
  end
  return M.groups[#M.groups]
end

local function search_params()
  local dir = vim.fn.getcwd()
  if vim.bo.buftype == "" and vim.api.nvim_buf_get_name(0) ~= "" then
    dir = vim.fn.expand("%:p:h")
  end
  return { dir = dir, filetype = vim.bo.filetype }
end

function M.list(cb)
  local search = search_params()
  require("overseer.template").list(search, function(tmpls)
    local items = {}
    for i, t in ipairs(tmpls) do
      if not t.hide then
        local action, variant = t.name:match("^(.-)%s*%((.+)%)$")
        local g = group_of(t)
        table.insert(items, {
          name = t.name,
          desc = t.desc,
          tmpl = t,
          group = g,
          action = action or t.name,
          variant = variant,
          order = g.idx * 1000 + i,
        })
      end
    end
    table.sort(items, function(a, b)
      return a.order < b.order
    end)
    vim.schedule(function()
      cb(items, search)
    end)
  end)
end

function M.last_task(name)
  local best
  for _, t in ipairs(require("overseer").list_tasks({})) do
    if t.name == name and (not best or t.id > best.id) then
      best = t
    end
  end
  return best
end

function M.status(item)
  local t = M.last_task(item.name)
  local s = t and status_icons[t.status] or { "  ", "Comment" }
  return { icon = s[1], hl = s[2], task = t }
end

local function ago(ts)
  if not ts then
    return ""
  end
  local d = os.time() - ts
  if d < 60 then
    return d .. "s ago"
  elseif d < 3600 then
    return math.floor(d / 60) .. "m ago"
  end
  return math.floor(d / 3600) .. "h ago"
end
M.ago = ago

function M.spec(item)
  if item._spec ~= nil then
    return item._spec
  end
  local schema = item.tmpl.params or {}
  if type(schema) == "function" then
    schema = schema()
  end
  local params = {}
  for k, v in pairs(schema) do
    params[k] = v.default
  end
  local ok, defn = pcall(item.tmpl.builder, params)
  item._spec = ok and type(defn) == "table" and defn or false
  return item._spec
end

function M.command(item)
  local d = M.spec(item)
  if not d or not d.cmd then
    return nil
  end
  local cmd = type(d.cmd) == "table" and table.concat(d.cmd, " ") or d.cmd
  if d.args then
    cmd = cmd .. " " .. table.concat(d.args, " ")
  end
  return cmd
end

function M.deps(item)
  local d = M.spec(item)
  for _, c in ipairs(d and d.components or {}) do
    if type(c) == "table" and c[1] == "dependencies" then
      return vim.iter(c.tasks or {}):flatten():map(function(t)
        return type(t) == "table" and (t.name or t[1]) or t
      end):totable()
    end
  end
  return {}
end

function M.output_tail(task, n)
  local buf = task and task:get_bufnr()
  if not buf then
    return {}
  end
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  while #lines > 0 and lines[#lines]:match("^%s*$") do
    table.remove(lines)
  end
  return vim.list_slice(lines, math.max(1, #lines - n + 1), #lines)
end

function M.details(item, tail)
  local lines = { "# " .. item.name, "" }
  if item.desc then
    vim.list_extend(lines, { item.desc, "" })
  end
  local cmd = M.command(item)
  if cmd then
    vim.list_extend(lines, { "```sh", cmd, "```", "" })
  end
  local deps = M.deps(item)
  if #deps > 0 then
    vim.list_extend(lines, { "**Runs after:** " .. table.concat(deps, " → "), "" })
  end
  local st = M.status(item)
  if st.task then
    table.insert(lines, ("**Last run:** %s %s"):format(st.task.status, ago(st.task.time_end or st.task.time_start)))
    local out = M.output_tail(st.task, tail or 20)
    if #out > 0 then
      vim.list_extend(lines, { "", "```", unpack(out) })
      table.insert(lines, "```")
    end
  end
  return lines
end

function M.run(item, search)
  M.last = item.name
  local ov = require("overseer")
  local run = ov.run_task or ov.run_template
  run({ name = item.name, search_params = search }, function(_, err)
    if err then
      vim.notify(err, vim.log.levels.ERROR, { title = "Tasks" })
    end
  end)
end

function M.restart(task)
  require("overseer").run_action(task, "restart")
end

function M.open_output(item)
  local t = M.last_task(item.name)
  if t then
    t:open_output("float")
  else
    vim.notify("No output yet for " .. item.name, vim.log.levels.INFO, { title = "Tasks" })
  end
end

function M.rerun()
  local t = M.last and M.last_task(M.last)
  if t then
    M.restart(t)
  else
    M.open()
  end
end

function M.open(style)
  style = style or M.style()
  M.list(function(items, search)
    if #items == 0 then
      return vim.notify("No tasks found", vim.log.levels.WARN, { title = "Tasks" })
    end
    require("taskui." .. style)(items, search)
  end)
end

function M.pick_style()
  vim.ui.select(M.styles, {
    prompt = "Task UI style (current: " .. M.style() .. ")",
  }, function(choice)
    if choice then
      M.set_style(choice)
      M.open(choice)
    end
  end)
end

return M
