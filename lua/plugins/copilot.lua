-- Use the existing copilot.lua client for both inline text and next edits.
if vim.g.vscode then
  return {}
end

local function target()
  local edit = vim.b.nes_state
  if edit then
    return math.min(edit.range.start.line + 1, vim.api.nvim_buf_line_count(0))
  end
end

local function next_edit()
  local line = target()
  if not line then
    return false
  end
  local nes = require("copilot-lsp.nes")
  if line ~= vim.fn.line(".") then
    return nes.walk_cursor_start_edit()
  end
  if nes.apply_pending_nes() then
    nes.walk_cursor_end_edit()
    return true
  end
  return false
end

local function hint()
  local line = target()
  if not line then
    return ""
  end
  local here = vim.fn.line(".")
  if here == line then
    return "Tab  Apply edit"
  end
  local suggestion = package.loaded["copilot.suggestion"]
  if suggestion and suggestion.is_visible() then
    return ""
  end
  return ("Tab  %s Jump to %d"):format(line > here and "↓" or "↑", line)
end

return {
  {
    "zbirenbaum/copilot.lua",
    dependencies = { "copilotlsp-nvim/copilot-lsp" },
    opts = {
      nes = { enabled = true, keymap = { dismiss = "<Esc>" } },
    },
    keys = {
      {
        "<Tab>",
        function()
          if not next_edit() then
            return "<C-i>"
          end
          return ""
        end,
        mode = "n",
        expr = true,
        desc = "Copilot: Jump to or apply next edit",
      },
    },
  },
  {
    "saghen/blink.cmp",
    opts = function(_, opts)
      opts.keymap["<Tab>"] = {
        function()
          -- After a jump, keep the previewed edit ahead of new inline text.
          if target() == vim.fn.line(".") then
            return next_edit()
          end
          return LazyVim.cmp.map({ "ai_accept" })() or next_edit()
        end,
        LazyVim.cmp.map({ "snippet_forward" }),
        "fallback",
      }
    end,
  },
  {
    "nvim-lualine/lualine.nvim",
    optional = true,
    opts = function(_, opts)
      table.insert(opts.sections.lualine_x, 1, { hint, color = "DiagnosticInfo" })
    end,
  },
}
