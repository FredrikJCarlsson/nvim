local core = require("taskui")
local ns = vim.api.nvim_create_namespace("taskui_dashboard")
local hotkeys = "123456789asdfghlwetyuipzcvbnm"

return function(items, search)
  local width = math.min(100, vim.o.columns - 6)
  local height = math.min(vim.o.lines - 6, 40)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = math.floor((vim.o.lines - height) / 2) - 1,
    col = math.floor((vim.o.columns - width) / 2),
    border = "rounded",
    title = " 󰑮 Tasks · " .. vim.fn.fnamemodify(search.dir, ":~") .. " ",
    title_pos = "center",
    footer = " <CR>/key run · o output · r restart · x stop · <Tab> next group · q close ",
    footer_pos = "center",
    style = "minimal",
  })
  vim.wo[win].cursorline = true
  vim.wo[win].wrap = false

  local rows, list_end = {}, 0
  for i, it in ipairs(items) do
    it.key = hotkeys:sub(i, i)
  end

  local function render()
    if not vim.api.nvim_buf_is_valid(buf) then
      return
    end
    local lines, marks, group = {}, {}, nil
    rows = {}
    for _, it in ipairs(items) do
      if it.group ~= group then
        group = it.group
        if #lines > 0 then
          table.insert(lines, "")
        end
        table.insert(lines, "  " .. group.icon .. group.name)
        table.insert(marks, { #lines - 1, 0, -1, group.hl })
      end
      local st = core.status(it)
      local when = st.task and core.ago(st.task.time_end or st.task.time_start) or ""
      local left = ("    [%s] %s%s"):format(it.key ~= "" and it.key or " ", st.icon, it.name)
      table.insert(lines, left .. string.rep(" ", math.max(1, width - vim.fn.strdisplaywidth(left) - #when - 2)) .. when)
      rows[#lines] = it
      table.insert(marks, { #lines - 1, 4, 7, "Special" })
      table.insert(marks, { #lines - 1, 8, 8 + #st.icon, st.hl })
      table.insert(marks, { #lines - 1, #lines[#lines] - #when, -1, "Comment" })
    end
    list_end = #lines
    table.insert(lines, string.rep("─", width))
    table.insert(marks, { #lines - 1, 0, -1, "FloatBorder" })

    local cur = rows[vim.api.nvim_win_get_cursor(win)[1]]
    if cur then
      local cmd = core.command(cur)
      if cmd then
        table.insert(lines, "  $ " .. cmd)
        table.insert(marks, { #lines - 1, 0, -1, "String" })
      end
      if cur.desc then
        table.insert(lines, "  " .. cur.desc)
        table.insert(marks, { #lines - 1, 0, -1, "Comment" })
      end
      local deps = core.deps(cur)
      if #deps > 0 then
        table.insert(lines, "  ↳ after " .. table.concat(deps, " → "))
        table.insert(marks, { #lines - 1, 0, -1, "DiagnosticInfo" })
      end
      local t = core.last_task(cur.name)
      if t then
        table.insert(lines, "")
        for _, l in ipairs(core.output_tail(t, math.max(3, height - #lines - 1))) do
          table.insert(lines, "  " .. l)
          table.insert(marks, { #lines - 1, 0, -1, "NonText" })
        end
      end
    end

    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for _, m in ipairs(marks) do
      local len = #lines[m[1] + 1]
      pcall(vim.api.nvim_buf_set_extmark, buf, ns, m[1], math.min(m[2], len), {
        end_col = m[3] == -1 and len or math.min(m[3], len),
        hl_group = m[4],
      })
    end
  end

  local function current()
    return rows[vim.api.nvim_win_get_cursor(win)[1]]
  end

  local function move(dir)
    local r = vim.api.nvim_win_get_cursor(win)[1] + dir
    while r >= 1 and r <= list_end and not rows[r] do
      r = r + dir
    end
    if rows[r] then
      vim.api.nvim_win_set_cursor(win, { r, 4 })
    end
  end

  local function next_group()
    local cur = current()
    local r = vim.api.nvim_win_get_cursor(win)[1]
    for i = r + 1, list_end do
      if rows[i] and rows[i].group ~= (cur and cur.group) then
        return vim.api.nvim_win_set_cursor(win, { i, 4 })
      end
    end
    for i = 1, list_end do
      if rows[i] then
        return vim.api.nvim_win_set_cursor(win, { i, 4 })
      end
    end
  end

  local timer = vim.uv.new_timer()
  local function close()
    if timer and not timer:is_closing() then
      timer:stop()
      timer:close()
    end
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
  end

  local function run(it)
    if it then
      close()
      core.run(it, search)
    end
  end

  local function task_action(fn)
    return function()
      local it = current()
      local t = it and core.last_task(it.name)
      if t then
        fn(t)
      end
    end
  end

  local map = function(lhs, fn)
    vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true })
  end
  map("q", close)
  map("<Esc>", close)
  map("j", function() move(1) end)
  map("k", function() move(-1) end)
  map("<Down>", function() move(1) end)
  map("<Up>", function() move(-1) end)
  map("<Tab>", next_group)
  map("<CR>", function() run(current()) end)
  map("o", task_action(function(t)
    close()
    t:open_output("float")
  end))
  map("r", task_action(core.restart))
  map("x", task_action(function(t) t:stop() end))
  for _, it in ipairs(items) do
    if it.key ~= "" then
      map(it.key, function() run(it) end)
    end
  end

  vim.api.nvim_create_autocmd("CursorMoved", { buffer = buf, callback = vim.schedule_wrap(render) })
  vim.api.nvim_create_autocmd("WinLeave", { buffer = buf, once = true, callback = close })

  render()
  move(1)
  timer:start(500, 500, vim.schedule_wrap(render))
end
