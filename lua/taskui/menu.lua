local core = require("taskui")
local ns = vim.api.nvim_create_namespace("taskui_menu")

local function assign_keys(entries, reserved)
  local used = vim.deepcopy(reserved or {})
  local function try(c)
    if c and c:match("%w") and not used[c] then
      used[c] = true
      return c
    end
  end
  for _, e in ipairs(entries) do
    if e.key then
      used[e.key] = true
    end
  end
  for _, e in ipairs(entries) do
    if not e.key then
      local words = vim.split(e.label:gsub("[^%w%s]", ""), "%s+", { trimempty = true })
      local cands = {}
      for _, w in ipairs(words) do
        table.insert(cands, w:sub(1, 1):lower())
      end
      for _, w in ipairs(words) do
        table.insert(cands, w:sub(1, 1):upper())
      end
      for c in e.label:lower():gmatch("%w") do
        table.insert(cands, c)
      end
      for c in ("123456789"):gmatch(".") do
        table.insert(cands, c)
      end
      for _, c in ipairs(cands) do
        e.key = try(c)
        if e.key then
          break
        end
      end
    end
  end
  return entries
end

local function build_tree(items)
  local root, by_group = {}, {}
  for _, it in ipairs(items) do
    local g = by_group[it.group]
    if not g then
      g = { label = it.group.name, key = it.group.key, icon = it.group.icon, hl = it.group.hl, children = {}, actions = {} }
      by_group[it.group] = g
      table.insert(root, g)
    end
    local a = g.actions[it.action]
    if it.variant and not a then
      a = { label = it.action, children = {} }
      g.actions[it.action] = a
      table.insert(g.children, a)
    end
    local leaf = { label = it.variant or it.name, item = it }
    table.insert(a and a.children or g.children, leaf)
  end
  for _, g in ipairs(root) do
    for i = #g.children, 1, -1 do
      local c = g.children[i]
      local a = c.item and g.actions[c.item.name]
      if a then
        table.insert(a.children, 1, table.remove(g.children, i))
      end
    end
    for i, c in ipairs(g.children) do
      if c.children and #c.children == 1 then
        g.children[i] = { label = c.children[1].item.name, item = c.children[1].item }
      end
    end
  end
  return assign_keys(root, { ["."] = true })
end

return function(items, search)
  local stack = { { label = "Tasks", children = build_tree(items) } }
  if core.last then
    table.insert(stack[1].children, 1, { key = ".", label = "Rerun " .. core.last, rerun = true })
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  local win

  local function render()
    local node = stack[#stack]
    if not node.keyed then
      assign_keys(node.children)
      node.keyed = true
    end
    local cells = {}
    for _, c in ipairs(node.children) do
      local icon, hl = c.icon or (c.children and "+" or ""), c.hl or (c.children and "WhichKeyGroup" or "WhichKeyDesc")
      if c.item then
        local st = core.status(c.item)
        icon, hl = st.icon, st.hl
      end
      table.insert(cells, { key = c.key, icon = icon, hl = hl, text = c.label .. (c.children and " …" or "") })
    end
    local colw = 4
    for _, c in ipairs(cells) do
      colw = math.max(colw, vim.fn.strdisplaywidth(c.icon .. c.text) + 8)
    end
    local width = vim.o.columns - 2
    local ncol = math.max(1, math.floor(width / colw))
    local nrow = math.ceil(#cells / ncol)
    local lines, marks = {}, {}
    for r = 1, nrow do
      local line = ""
      for col = 0, ncol - 1 do
        local c = cells[col * nrow + r]
        if c then
          local start = #line
          local s = (" %s ➜ %s%s"):format(c.key, c.icon, c.text)
          table.insert(marks, { r - 1, start + 1, start + 1 + #c.key, "WhichKey" })
          table.insert(marks, { r - 1, start + 6 + #c.key, start + #s, c.hl })
          line = line .. s .. string.rep(" ", colw - vim.fn.strdisplaywidth(s))
        end
      end
      table.insert(lines, line)
    end
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for _, m in ipairs(marks) do
      pcall(vim.api.nvim_buf_set_extmark, buf, ns, m[1], m[2], { end_col = m[3], hl_group = m[4] })
    end
    local crumbs = vim.tbl_map(function(n)
      return n.label
    end, stack)
    local cfg = {
      relative = "editor",
      width = width,
      height = math.max(1, nrow),
      row = vim.o.lines - nrow - 4,
      col = 0,
      border = "rounded",
      title = " " .. table.concat(crumbs, " › ") .. " ",
      title_pos = "left",
      footer = " <BS> back · <Esc> close ",
      footer_pos = "right",
      style = "minimal",
    }
    if win and vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_set_config(win, cfg)
    else
      cfg.focusable = false
      cfg.zindex = 250
      win = vim.api.nvim_open_win(buf, false, cfg)
    end
    vim.cmd.redraw()
  end

  local ok = pcall(function()
    while true do
      render()
      local key = vim.fn.getcharstr()
      if key == "\27" then
        break
      elseif key == "\8" or key == vim.keycode("<BS>") then
        if #stack == 1 then
          break
        end
        table.remove(stack)
      else
        local hit
        for _, c in ipairs(stack[#stack].children) do
          if c.key == key then
            hit = c
          end
        end
        if hit and hit.children then
          table.insert(stack, hit)
        elseif hit then
          vim.api.nvim_win_close(win, true)
          if hit.rerun then
            core.rerun()
          else
            core.run(hit.item, search)
          end
          return
        end
      end
    end
  end)
  if win and vim.api.nvim_win_is_valid(win) then
    vim.api.nvim_win_close(win, true)
  end
  if not ok then
    vim.cmd.redraw()
  end
end
