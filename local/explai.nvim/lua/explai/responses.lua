-- Adapt Explai's chat messages to Copilot models that only support /responses.
local M = {}

function M.request(body, stream)
  local input = {}
  local out = { model = body.model, input = input, store = false, stream = stream }
  if body.reasoning_effort then
    out.reasoning = { effort = body.reasoning_effort }
  end
  for _, message in ipairs(body.messages) do
    if message.role == "system" then
      out.instructions = message.content
    elseif message.role == "tool" then
      table.insert(input, { type = "function_call_output", call_id = message.tool_call_id, output = message.content })
    elseif message.items then
      vim.list_extend(input, message.items)
    else
      table.insert(input, { role = message.role, content = message.content })
    end
  end
  if body.tools then
    out.tools = {}
    for _, tool in ipairs(body.tools) do
      table.insert(out.tools, vim.tbl_extend("force", tool["function"], { type = "function", strict = false }))
    end
    local choice = body.tool_choice
    out.tool_choice = type(choice) == "table" and { type = "function", name = choice["function"].name } or choice
    out.include = { "reasoning.encrypted_content" }
  end
  return out
end

function M.message(output)
  local calls, texts = {}, {}
  for _, item in ipairs(output) do
    if item.type == "function_call" then
      table.insert(calls, {
        id = item.call_id,
        type = "function",
        ["function"] = { name = item.name, arguments = item.arguments },
      })
    elseif item.type == "message" then
      for _, part in ipairs(item.content or {}) do
        if part.type == "output_text" then
          table.insert(texts, part.text)
        end
      end
    end
  end
  return {
    role = "assistant",
    items = output,
    content = table.concat(texts, "\n"),
    tool_calls = #calls > 0 and calls or nil,
  }
end

return M
