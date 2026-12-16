-- Explain the selection (or current line), or answer a question about it, streamed
-- into the floating window next to the code.
local copilot = require("explai.copilot")
local ui = require("explai.ui")
local util = require("explai.util")

local M = {}
local api = vim.api

--- Finished answers, so explaining the same unchanged code again is instant.
local cache = {} ---@type table<string, table>
local cache_order = {} ---@type string[]
local CACHE_SIZE = 30

local SYSTEM = "You are Explai, a code explanation assistant inside Neovim. The reader is an experienced "
  .. "developer who is new to this codebase. Be concise, concrete and accurate; never invent behaviour "
  .. "that is not visible in the code you are given."

local function cfg()
  return require("explai").config
end

--- The code to explain, from a command's range (visual selection) or the current line.
---@param opts {range: integer, line1: integer, line2: integer}
function M.selection(opts)
  local buf = api.nvim_get_current_buf()
  local first, last = opts.line1 - 1, opts.line2 - 1
  local text
  if opts.range == 0 then
    first = api.nvim_win_get_cursor(0)[1] - 1
    last = first
    text = util.trim(api.nvim_buf_get_lines(buf, first, first + 1, false)[1] or "")
  else
    local s, e = api.nvim_buf_get_mark(buf, "<"), api.nvim_buf_get_mark(buf, ">")
    if first == last and vim.fn.visualmode() == "v" and s[1] == opts.line1 and e[1] == opts.line2 then
      -- Characterwise selection on one line: just the selected part.
      local line = api.nvim_buf_get_lines(buf, first, first + 1, false)[1] or ""
      text = line:sub(s[2] + 1, math.min(e[2] + 1, #line))
    else
      text = table.concat(api.nvim_buf_get_lines(buf, first, last + 1, false), "\n")
    end
  end
  local name = vim.fn.fnamemodify(api.nvim_buf_get_name(buf), ":t")
  return {
    buf = buf,
    win = api.nvim_get_current_win(),
    first = first,
    last = last,
    text = text,
    where = ("%s:%s"):format(
      name ~= "" and name or "[No Name]",
      first == last and first + 1 or ("%d–%d"):format(first + 1, last + 1)
    ),
  }
end

local functions = {}
for _, name in ipairs({
  "function_declaration",
  "function_definition",
  "function_item",
  "function_expression",
  "method_declaration",
  "method_definition",
  "constructor_declaration",
  "local_function_statement",
  "arrow_function",
  "lambda_expression",
  "closure_expression",
  "func_literal",
  "function",
  "generator_function_declaration",
  "method",
  "singleton_method",
  "anonymous_function",
}) do
  functions[name] = true
end

function M.enclosing(detailed)
  local ok, node = pcall(function()
    vim.treesitter.get_parser():parse()
    return vim.treesitter.get_node()
  end)
  if ok then
    while node do
      if functions[node:type()] then
        local first, _, last, col = node:range()
        local sel = M.selection({ range = 1, line1 = first + 1, line2 = last + (col > 0 and 1 or 0) })
        sel.text = vim.treesitter.get_node_text(node, sel.buf)
        -- Keep a long function's popup next to the cursor, even when its end is offscreen.
        sel.row = api.nvim_win_get_cursor(0)[1] - 1
        return M.run(sel, detailed)
      end
      node = node:parent()
    end
  end
  vim.notify("Explai: no enclosing function found. Select the code and press <leader>ae.", vim.log.levels.INFO)
end

local function key_for(sel, detailed, question)
  return vim.json.encode({
    sel.buf,
    api.nvim_buf_get_changedtick(sel.buf),
    cfg().model,
    cfg().effort,
    sel.first,
    sel.last,
    sel.text,
    detailed and 1 or 0,
    question or "",
  })
end

local function remember(key, view)
  if not cache[key] then
    table.insert(cache_order, key)
    if #cache_order > CACHE_SIZE then
      cache[table.remove(cache_order, 1)] = nil
    end
  end
  cache[key] = view
end

local function build_prompt(sel, detailed, question)
  local buf = sel.buf
  local lang = vim.bo[buf].filetype ~= "" and vim.bo[buf].filetype or "text"
  local root = util.root(buf)
  local file = util.rel(api.nvim_buf_get_name(buf), root)
  local n = cfg().context_lines
  local before = api.nvim_buf_get_lines(buf, math.max(0, sel.first - n), sel.first, false)
  local after = api.nvim_buf_get_lines(buf, sel.last + 1, sel.last + 1 + n, false)
  local bullets = detailed and "3-7" or (question and "1-4" or "2-3")
  local words = detailed and 250 or (question and 100 or cfg().word_count)

  local task, first_line, section
  if question then
    task = (
      'Answer this question about the %s code below from %s: "%s". If the code shown is not '
      .. "enough to answer with certainty, say so and say what you would need to check."
    ):format(lang, file, question)
    first_line = "**<the direct answer, one or two sentences>**"
    section = "**Why**"
  else
    task = ("Explain what the %s code below from %s does and why."):format(lang, file)
    first_line = "**<one sentence: what the code does>**"
    section = "**How it works**"
  end

  return table.concat({
    task,
    ("Use about %d words in total. Format the answer as Markdown exactly like this:"):format(words),
    "",
    first_line,
    "",
    section,
    ("- <%s short bullets>"):format(bullets),
    "",
    "Wrap identifiers in `backticks`. No other headings, no warnings or caveats, no preamble, no closing remarks, do not restate the code.",
    "",
    "Code:",
    "```" .. lang,
    sel.text,
    "```",
    "",
    "Surrounding code, for context only:",
    "```" .. lang,
    table.concat(before, "\n"),
    "/* ...the code above... */",
    table.concat(after, "\n"),
    "```",
  }, "\n")
end

local function stream(view, pinned)
  local key, settings = view.id, require("explai").settings()
  local chunks = {}
  local started = vim.uv.hrtime()
  local cancel
  local cancelled = false
  view.on_cancel = function()
    cancelled = true
    if cancel then
      cancel()
    end
  end
  ui.show(view, pinned)

  cancel = copilot.stream({
    model = settings.model,
    reasoning_effort = settings.effort,
    responses = settings.responses,
    messages = view.messages,
  }, function(delta)
    if cancelled then
      return
    end
    table.insert(chunks, delta)
    if ui.current_id() == key then
      view.lines = vim.split(table.concat(chunks), "\n")
      ui.show(view)
    end
  end, function(err)
    if cancelled then
      return
    end
    view.on_cancel = nil
    view.loading = false
    local secs = (vim.uv.hrtime() - started) / 1e9
    if err then
      view.failed = true
      view.lines = { "**Request failed**", "", err }
      view.hints = "q close"
    else
      local text = util.trim(table.concat(chunks))
      view.lines = vim.split(text ~= "" and text or "_No response._", "\n")
      view.plain = text
      view.hints = (view.keys and view.keys.m and "m more · " or "") .. "y copy · o open · q close"
      view.meta = ("%s · %.1fs"):format(settings.label, secs)
      if not view.followup then
        remember(key, view)
      end
    end
    if ui.current_id() == key then
      ui.show(view)
    elseif not err then
      ui.remember(view)
    end
  end)
end

function M.followup(previous, question, pinned)
  local prior = previous.messages
    or {
      { role = "system", content = SYSTEM },
      {
        role = "user",
        content = "Discuss this " .. (previous.kind or "code") .. " result from " .. (previous.where or "Neovim"),
      },
    }
  -- Preserve the initial code snapshot and at most three recent exchanges.
  local messages = { prior[1], prior[2] }
  for i = math.max(3, #prior - 3), #prior do
    table.insert(messages, prior[i])
  end
  table.insert(messages, { role = "assistant", content = previous.plain or table.concat(previous.lines, "\n") })
  table.insert(messages, { role = "user", content = question })
  stream({
    id = "followup:" .. vim.uv.hrtime(),
    followup = true,
    messages = messages,
    kind = "↳ " .. question,
    where = previous.where,
    anchor = vim.deepcopy(previous.anchor),
    loading = true,
    lines = { "_Asking " .. cfg().model .. "…_" },
    hints = "q cancel",
  }, pinned)
end

--- Explain `sel` (from M.selection), or answer `question` about it.
function M.run(sel, detailed, question)
  local key = key_for(sel, detailed, question)

  -- Same request while its popup is open: jump into the popup (like pressing K twice).
  if ui.current_id() == key and (ui.is_loading() or cache[key]) then
    return ui.focus()
  end
  local cached = cache[key]
  if cached then
    if sel.row and cached.anchor.row ~= sel.row then
      cached.anchor.row, cached.anchor.mark = sel.row, nil
    end
    cached.anchor.win = sel.win
    return ui.show(cached)
  end

  local model = cfg().model
  local tick = api.nvim_buf_get_changedtick(sel.buf)
  local kind = question and ("“" .. vim.fn.strcharpart(question, 0, 50) .. "”") or (detailed and "Detailed" or nil)
  local view = {
    id = key,
    kind = kind,
    where = sel.where,
    anchor = { buf = sel.buf, win = sel.win, row = sel.row or sel.last },
    highlight = { buf = sel.buf, first = sel.first, last = sel.last },
    loading = true,
    lines = { "_Asking " .. model .. "…_" },
    hints = "q cancel",
    keys = {
      m = function(win)
        if detailed then
          return
        end
        if api.nvim_buf_get_changedtick(sel.buf) ~= tick then
          return vim.notify("Explai: code changed. Select it again for a detailed explanation.", vim.log.levels.INFO)
        end
        ui.close()
        sel.win = win
        api.nvim_set_current_win(win)
        M.run(sel, true, question)
      end,
    },
  }

  if detailed then
    view.keys.m = nil
  end
  view.messages = {
    { role = "system", content = SYSTEM },
    { role = "user", content = build_prompt(sel, detailed, question) },
  }
  stream(view)
end

return M
