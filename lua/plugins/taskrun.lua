local opts = {
  view = "hud", -- "hud" or "split"
}

return {
  {
    "stevearc/overseer.nvim",
    init = function()
      require("taskrun").setup(opts)
      vim.api.nvim_create_user_command("TaskRun", function(o)
        local tr = require("taskrun")
        local a = o.fargs
        if a[1] == "hud" or a[1] == "split" then
          tr.set_view(a[1])
        elseif a[1] == "log" then
          tr.open_log()
        elseif a[1] == "hide" then
          tr.hide()
        else
          tr.toggle()
        end
      end, {
        nargs = "?",
        complete = function() return { "toggle", "hud", "split", "log", "hide" } end,
        desc = "Task runner view",
      })
    end,
    keys = {
      { "<leader>ov", "<cmd>TaskRun toggle<cr>", desc = "Toggle task runner view" },
      { "<leader>oL", "<cmd>TaskRun log<cr>", desc = "Open current step log" },
      {
        "<leader>oV",
        function()
          local tr = require("taskrun")
          tr.set_view(tr.config.view == "hud" and "split" or "hud")
          vim.notify("Task view: " .. tr.config.view)
        end,
        desc = "Switch HUD / pipeline split",
      },
    },
  },
  {
    "nvim-lualine/lualine.nvim",
    optional = true,
    opts = function(_, o)
      table.insert(o.sections.lualine_x, 1, {
        function() return require("taskrun").statusline() end,
        cond = function() return package.loaded.taskrun ~= nil end,
      })
    end,
  },
}
