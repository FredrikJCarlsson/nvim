-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua
-- Add any additional options here
local opt = vim.opt

vim.g.snacks_animate = false

-- Let copilot.lua draw inline suggestions while Blink handles ordinary completions.
vim.g.ai_cmp = false
