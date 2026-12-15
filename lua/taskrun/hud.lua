local core = require("taskrun")
local M = {}
local ns = vim.api.nvim_create_namespace("taskrun_hud")
local buf, win, hide_at

function M.close()
  if win and vim.api.nvim_win_is_valid(win) then
    vim.api.nvim_win_close(win, true)
  end
  win = nil
end

function M.update(steps, state, cur)
  local cfg = core.config.hud
  local w = cfg.width
  local lines, hls = {}, {}
  local function add(chunks)
    local line = ""
    for _, c in ipairs(chunks) do
      table.insert(hls, { #lines, #line, #line + #c[1], c[2] })
      line = line .. c[1]
    end
    table.insert(lines, line)
  end

  local root = steps[#steps]
  local title = state == "FAILURE" and { "✗ " .. cur.name .. " failed", "TaskRunFailure" }
    or state == "SUCCESS" and { "✓ " .. root.name, "TaskRunSuccess" }
    or { "⟳ " .. root.name, "TaskRunRunning" }
  local total = core.total(steps)
  add({ { core.pad(" " .. title[1], w - #total - 1), title[2] }, { total, "TaskRunDim" } })
  for _, t in ipairs(steps) do
    local icon, hl = core.icon(t)
    local el = core.elapsed(t)
    add({
      { " " .. icon .. " ", hl },
      { core.pad(t.name, w - 4 - #el), t.status == "PENDING" and "TaskRunDim" or "Normal" },
      { el, "TaskRunDim" },
    })
  end
  add({ { " " .. core.bar(steps, w - 2), state == "FAILURE" and "TaskRunFailure" or "TaskRunRunning" } })
  if state == "FAILURE" then
    for _, l in ipairs(core.tail(cur, cfg.error_lines)) do
      add({ { " " .. core.trunc(l, w - 2), "TaskRunFailure" } })
    end
    add({ { " :TaskRun log  ·  :TaskRun hide", "TaskRunDim" } })
  elseif state ~= "SUCCESS" then
    add({ { " " .. core.trunc(core.tail(cur, 1)[1] or "starting…", w - 2), "TaskRunDim" } })
  end

  if state == "SUCCESS" then
    hide_at = hide_at or vim.uv.now() + cfg.hide_after
    if vim.uv.now() >= hide_at then
      hide_at = nil
      return core.hide()
    end
    vim.defer_fn(core.refresh, cfg.hide_after + 50)
  else
    hide_at = nil
  end

  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    buf = vim.api.nvim_create_buf(false, true)
  end
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, h in ipairs(hls) do
    vim.api.nvim_buf_set_extmark(buf, ns, h[1], h[2], { end_col = h[3], hl_group = h[4] })
  end
  local cfg_win = {
    relative = "editor",
    anchor = "NE",
    row = 1,
    col = vim.o.columns - 1,
    width = w,
    height = #lines,
    style = "minimal",
    border = "rounded",
    focusable = false,
    zindex = 60,
  }
  if win and vim.api.nvim_win_is_valid(win) then
    vim.api.nvim_win_set_config(win, cfg_win)
  else
    cfg_win.noautocmd = true
    win = vim.api.nvim_open_win(buf, false, cfg_win)
  end
  vim.wo[win].winhighlight = state == "FAILURE" and "FloatBorder:TaskRunFailure,NormalFloat:Normal"
    or "NormalFloat:Normal"
end

return M
