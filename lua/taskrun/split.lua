local core = require("taskrun")
local M = {}
local ns = vim.api.nvim_create_namespace("taskrun_split")
local pbuf, ebuf, pwin, lwin
local sel, follow, steps_ref = 1, true, {}
local step_rows = {}

local function valid(w)
  return w and vim.api.nvim_win_is_valid(w)
end

function M.close()
  for _, w in ipairs({ pwin, lwin }) do
    if valid(w) and #vim.api.nvim_tabpage_list_wins(0) > 1 then
      pcall(vim.api.nvim_win_close, w, true)
    end
  end
  pwin, lwin = nil, nil
end

local function scratch()
  local b = vim.api.nvim_create_buf(false, true)
  vim.bo[b].bufhidden = "hide"
  return b
end

local function win_opts(w)
  for k, v in pairs({ number = false, relativenumber = false, signcolumn = "no", foldcolumn = "0", wrap = false, spell = false, list = false }) do
    vim.wo[w][k] = v
  end
end

local function move(d)
  sel = math.max(1, math.min(#steps_ref, sel + d))
  follow = false
  core.refresh()
end

local function on_sel(fn)
  return function()
    local t = steps_ref[sel]
    if t then
      fn(t)
    end
  end
end

local function ensure()
  if valid(pwin) and valid(lwin) then
    return
  end
  M.close()
  if not (pbuf and vim.api.nvim_buf_is_valid(pbuf)) then
    pbuf = scratch()
    vim.bo[pbuf].filetype = "taskrun"
    local map = function(lhs, fn, desc)
      vim.keymap.set("n", lhs, fn, { buffer = pbuf, nowait = true, desc = desc })
    end
    map("j", function() move(1) end, "Next step")
    map("k", function() move(-1) end, "Previous step")
    map("f", function() follow = true core.refresh() end, "Follow running step")
    map("<CR>", function() if valid(lwin) then vim.api.nvim_set_current_win(lwin) end end, "Focus log")
    map("o", on_sel(function(t) t:open_output("float") end), "Open log in float")
    map("x", on_sel(function(t) t:stop() end), "Stop step")
    map("r", function() if core.root then require("overseer").run_action(core.root, "restart") end end, "Restart chain")
    map("q", core.hide, "Hide")
  end
  ebuf = ebuf and vim.api.nvim_buf_is_valid(ebuf) and ebuf or scratch()
  local prev = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_get_config(prev).relative ~= "" then
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.api.nvim_win_get_config(w).relative == "" then
        vim.api.nvim_set_current_win(w)
        break
      end
    end
  end
  vim.cmd("botright vsplit")
  pwin = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(pwin, pbuf)
  vim.api.nvim_win_set_width(pwin, math.floor(vim.o.columns * core.config.split.width))
  win_opts(pwin)
  vim.wo[pwin].winfixwidth = true
  vim.wo[pwin].winfixheight = true
  vim.wo[pwin].cursorline = false
  vim.cmd("belowright split")
  lwin = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(lwin, ebuf)
  win_opts(lwin)
  vim.api.nvim_create_autocmd("WinClosed", {
    pattern = { tostring(pwin), tostring(lwin) },
    once = true,
    callback = vim.schedule_wrap(function()
      if core.config.view == "split" and core.visible then
        core.hide()
      end
    end),
  })
  if valid(prev) then
    vim.api.nvim_set_current_win(prev)
  end
end

local function history(root)
  local ret = {}
  for _, t in ipairs(require("overseer").list_tasks({ unique = true })) do
    if t.id ~= root.id and not t.parent_id and t:is_complete() and #ret < 4 then
      table.insert(ret, t)
    end
  end
  return ret
end

local function ago(ts)
  local d = os.time() - (ts or os.time())
  return d < 60 and d .. "s" or d < 3600 and math.floor(d / 60) .. "m" or math.floor(d / 3600) .. "h"
end

function M.update(steps, state, cur)
  if state == "SUCCESS" and core.config.split.close_on_success then
    return core.hide()
  end
  ensure()
  steps_ref = steps
  if follow then
    for i, t in ipairs(steps) do
      if t == cur then
        sel = i
      end
    end
  end
  sel = math.min(sel, #steps)

  local w = vim.api.nvim_win_get_width(pwin) - 1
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
  local icon, ihl = core.icon(state == "SUCCESS" and root or cur)
  local total = core.total(steps)
  add({ { " " .. icon .. " ", ihl }, { core.pad(root.name, w - 4 - #total), "TaskRunTitle" }, { total, "TaskRunDim" } })
  add({ { " " .. core.bar(steps, w - 2), state == "FAILURE" and "TaskRunFailure" or "TaskRunRunning" } })
  step_rows = {}
  for i, t in ipairs(steps) do
    local si, shl = core.icon(t)
    local el = core.elapsed(t)
    add({ { " " .. si .. " ", shl }, { core.pad(t.name, w - 4 - #el), t.status == "PENDING" and "TaskRunDim" or "Normal" }, { el, "TaskRunDim" } })
    step_rows[i] = #lines
    add({ { "   " .. core.trunc(core.cmd(t), w - 4), "TaskRunDim" } })
  end
  local hist = history(root)
  if #hist > 0 then
    add({ { "", "Normal" } })
    add({ { " History", "TaskRunDim" } })
    for _, t in ipairs(hist) do
      local hi, hhl = core.icon(t)
      local a = ago(t.time_end)
      add({ { "  " .. hi .. " ", hhl }, { core.pad(t.name, w - 5 - #a), "TaskRunDim" }, { a, "TaskRunDim" } })
    end
  end
  add({ { " j/k step · f follow · o float · r restart · x stop · q hide", "TaskRunDim" } })

  vim.bo[pbuf].modifiable = true
  vim.api.nvim_buf_set_lines(pbuf, 0, -1, false, lines)
  vim.bo[pbuf].modifiable = false
  vim.api.nvim_buf_clear_namespace(pbuf, ns, 0, -1)
  for _, h in ipairs(hls) do
    vim.api.nvim_buf_set_extmark(pbuf, ns, h[1], h[2], { end_col = h[3], hl_group = h[4] })
  end
  local row = step_rows[sel]
  if row then
    for r = row - 1, row do
      vim.api.nvim_buf_set_extmark(pbuf, ns, r, 0, { line_hl_group = "TaskRunSel" })
    end
  end
  vim.api.nvim_win_set_height(pwin, #lines)

  local t = steps[sel]
  local b = t and t:get_bufnr() or ebuf
  if vim.api.nvim_win_get_buf(lwin) ~= b then
    vim.api.nvim_win_set_buf(lwin, b)
    win_opts(lwin)
  end
  if vim.api.nvim_get_current_win() ~= lwin then
    vim.api.nvim_win_set_cursor(lwin, { vim.api.nvim_buf_line_count(b), 0 })
  end
end

return M
