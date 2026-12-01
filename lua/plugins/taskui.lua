return {
  "stevearc/overseer.nvim",
  init = function()
    vim.api.nvim_create_user_command("TaskUI", function(o)
      if o.args == "" then
        require("taskui").pick_style()
      else
        require("taskui").set_style(o.args)
        require("taskui").open(o.args)
      end
    end, { nargs = "?", complete = function() return require("taskui").styles end, desc = "Open task UI / pick style" })
  end,
  keys = {
    { "<leader>oo", function() require("taskui").open() end, desc = "Run task" },
    { "<leader>ol", function() require("taskui").rerun() end, desc = "Rerun last task" },
    { "<leader>oU", function() require("taskui").pick_style() end, desc = "Task UI style" },
    { "<leader>o1", function() require("taskui").open("snacks") end, desc = "Tasks: picker" },
    { "<leader>o2", function() require("taskui").open("dashboard") end, desc = "Tasks: dashboard" },
    { "<leader>o3", function() require("taskui").open("menu") end, desc = "Tasks: menu" },
  },
}
