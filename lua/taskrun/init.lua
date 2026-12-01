local M = {}
local uv = vim.uv or vim.loop

M.config = {
  view = "hud",
  auto_open = true,
  hud = { width = 60, hide_after = 4000, error_lines = 6 },
  split = { width = 0.4, close_on_success = false },
}

M.visible = false
local times = {}
local timer
local spinner = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }
local icons = {
  SUCCESS = { "✓", "TaskRunSuccess" },
  FAILURE = { "✗", "TaskRunFailure" },
  CANCELED = { "⊘", "TaskRunFailure" },
  PENDING = { "○", "TaskRunDim" },
}

for name, link in pairs({
  TaskRunSuccess = "DiagnosticOk",
  TaskRunFailure = "DiagnosticError",
  TaskRunRunning = "DiagnosticWarn",
  TaskRunDim = "Comment",
  TaskRunTitle = "Title",
  TaskRunSel = "CursorLine",
}) do
  vim.api.nvim_set_hl(0, name, { link = link, default = true })
end

function M.icon(t)
  if t.status == "RUNNING" then
    return spinner[math.floor(uv.now() / 100) % #spinner + 1], "TaskRunRunning"
  end
  local i = icons[t.status] or icons.PENDING
  return i[1], i[2]
end

local function track(t)
  local r = times[t.id] or {}
  times[t.id] = r
  if t.status == "RUNNING" and not r.s then
    r.s = uv.now()
  elseif t:is_complete() and r.s and not r.e then
    r.e = uv.now()
  end
end

function M.ms(t)
  local r = times[t.id]
  return r and r.s and ((r.e or uv.now()) - r.s) or nil
end

function M.elapsed(t)
  local ms = M.ms(t)
  return ms and ("%.1fs"):format(ms / 1000) or ""
end

function M.total(steps)
  local sum = 0
  for _, t in ipairs(steps) do
    sum = sum + (M.ms(t) or 0)
  end
  return ("%.1fs"):format(sum / 1000)
end

local function all()
  return require("overseer").list_tasks({ include_ephemeral = true })
end

function M.chain(root)
  local steps = {}
  for _, t in ipairs(all()) do
    if t.id == root.id or t.parent_id == root.id then
      table.insert(steps, t)
    end
  end
  table.sort(steps, function(a, b)
    if a.id == root.id or b.id == root.id then
      return b.id == root.id and a.id ~= root.id
    end
    local sa, sb = times[a.id] and times[a.id].s, times[b.id] and times[b.id].s
    if sa and sb then
      return sa < sb
    elseif sa or sb then
      return sa ~= nil
    end
    return a.id > b.id
  end)
  return steps
end

function M.state(steps)
  for _, t in ipairs(steps) do
    if t.status == "FAILURE" or t.status == "CANCELED" then
      return "FAILURE", t
    end
  end
  if steps[#steps].status == "SUCCESS" then
    return "SUCCESS", steps[#steps]
  end
  for _, t in ipairs(steps) do
    if t.status == "RUNNING" then
      return "RUNNING", t
    end
  end
  return "PENDING", steps[1]
end

function M.bar(steps, width)
  local done = 0
  for _, t in ipairs(steps) do
    done = done + (t.status == "SUCCESS" and 1 or t.status == "RUNNING" and 0.5 or 0)
  end
  local n = math.floor(done / #steps * width + 0.5)
  return string.rep("━", n) .. string.rep("─", width - n)
end

function M.cmd(t)
  local c = t.cmd
  return type(c) == "table" and table.concat(c, " ") or c or ""
end

function M.tail(t, n)
  local buf = t and t:get_bufnr()
  if not buf then
    return {}
  end
  local lines = vim.api.nvim_buf_get_lines(buf, math.max(0, vim.api.nvim_buf_line_count(buf) - n - 50), -1, false)
  while #lines > 0 and lines[#lines]:match("^%s*$") do
    table.remove(lines)
  end
  return vim.list_slice(lines, math.max(1, #lines - n + 1), #lines)
end

function M.trunc(s, w)
  s = s or ""
  return vim.fn.strdisplaywidth(s) > w and vim.fn.strcharpart(s, 0, w - 1) .. "…" or s
end

function M.pad(s, w)
  s = M.trunc(s, w)
  return s .. string.rep(" ", w - vim.fn.strdisplaywidth(s))
end

local function view()
  return require("taskrun." .. M.config.view)
end

function M.refresh()
  local latest
  for _, t in ipairs(all()) do
    track(t)
    if t.status == "RUNNING" and (not latest or times[t.id].s > times[latest.id].s) then
      latest = t
    end
  end
  if latest then
    local root = latest.parent_id and require("overseer.task_list").get(latest.parent_id) or latest
    if not M.root or root.id ~= M.root.id then
      M.root = root
      M.visible = M.visible or M.config.auto_open
    end
  end
  if not M.root or M.root:is_disposed() then
    M.root = nil
    return view().close()
  end
  local steps = M.chain(M.root)
  local state, cur = M.state(steps)
  M.last = { steps = steps, state = state, cur = cur }
  if M.visible then
    view().update(steps, state, cur)
  else
    view().close()
  end
  if state == "RUNNING" or state == "PENDING" then
    if not timer then
      timer = uv.new_timer()
      timer:start(120, 120, vim.schedule_wrap(M.refresh))
    end
  elseif timer then
    timer:stop()
    timer:close()
    timer = nil
  end
end

function M.toggle()
  M.visible = not M.visible
  M.refresh()
end

function M.hide()
  M.visible = false
  M.refresh()
end

function M.set_view(name)
  view().close()
  M.config.view = name
  M.refresh()
end

function M.open_log()
  local t = M.last and M.last.cur
  if t then
    t:open_output("float")
  end
end

function M.statusline()
  local l = M.last
  if not l then
    return ""
  end
  local icon = M.icon(l.cur)
  if l.state == "FAILURE" then
    return icon .. " " .. l.cur.name
  elseif l.state == "RUNNING" then
    local i = 1
    while l.steps[i] and l.steps[i] ~= l.cur do
      i = i + 1
    end
    return ("%s %s %d/%d"):format(icon, l.cur.name, i, #l.steps)
  end
  return ""
end

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})
  vim.api.nvim_create_autocmd("User", {
    pattern = "OverseerListUpdate",
    group = vim.api.nvim_create_augroup("taskrun", { clear = true }),
    callback = vim.schedule_wrap(M.refresh),
  })
end

return M
