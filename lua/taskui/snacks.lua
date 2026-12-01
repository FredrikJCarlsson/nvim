local core = require("taskui")

return function(items, search)
  for _, it in ipairs(items) do
    it.text = table.concat({ it.group.name, it.name, it.desc or "" }, " ")
    it.preview = { text = table.concat(core.details(it), "\n"), ft = "markdown" }
  end

  local function with_task(fn)
    return function(picker, it)
      local t = it and core.last_task(it.name)
      if not t then
        return vim.notify("Task has not run yet", vim.log.levels.INFO, { title = "Tasks" })
      end
      picker:close()
      fn(t)
    end
  end

  Snacks.picker({
    title = "Tasks",
    items = items,
    preview = "preview",
    layout = { preset = "default", preview = true },
    format = function(it)
      local st = core.status(it)
      local ret = {
        { st.icon, st.hl },
        { it.group.icon, it.group.hl },
        { ("%-7s"):format(it.group.name), it.group.hl },
        { " " },
        { it.name, "SnacksPickerFile" },
      }
      if st.task then
        table.insert(ret, { "  " .. core.ago(st.task.time_end or st.task.time_start), "Comment" })
      end
      return ret
    end,
    confirm = function(picker, it)
      picker:close()
      if it then
        core.run(it, search)
      end
    end,
    actions = {
      task_output = with_task(function(t)
        t:open_output("float")
      end),
      task_restart = with_task(core.restart),
      task_stop = with_task(function(t)
        t:stop()
      end),
    },
    win = {
      input = {
        keys = {
          ["<c-o>"] = { "task_output", mode = { "n", "i" }, desc = "Open output" },
          ["<c-r>"] = { "task_restart", mode = { "n", "i" }, desc = "Restart" },
          ["<c-x>"] = { "task_stop", mode = { "n", "i" }, desc = "Stop" },
        },
      },
    },
  })
end
