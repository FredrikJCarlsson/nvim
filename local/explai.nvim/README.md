# explai.nvim

Understand code without leaving Neovim: explain it, ask about it, trace who calls it and
find where things are implemented. Answers stream into a floating window attached to the
code, using GitHub Copilot (the sign-in from `copilot.lua`; no extra setup).
Neovim counterpart of the Explai VS Code extension.

| Keys | Command | |
|---|---|---|
| `<leader>ae` | `:Explai` | Explain the selection (visual) or current line |
| `<leader>aE` | `:Explai!` | Same, in more detail |
| `<leader>ao` | `:ExplaiFunction` | Explain the innermost function or method around the cursor |
| `<leader>aQ` | `:ExplaiAsk {question}` | Ask about the selection; `<Up>` recalls earlier questions |
| `<leader>ak` | `:ExplaiCallers [focus]` | How is the function at the cursor reached? |
| `<leader>ai` | `:ExplaiFind {query}` | Find where something is implemented and jump there |
| `<leader>al` | `:ExplaiLast` | Bring back the last popup (opens its file if needed) |
| `<leader>ah` | `:ExplaiHistory` | Browse recent results and return to their source |
| `<leader>am` | `:ExplaiModel [id] [effort]` | Pick a Copilot model and its reasoning effort |
| `<leader>aM` | `:ExplaiEffort [level]` | Change effort for the current model |
| | `:ExplaiClose` | Close the popup |

## Copilot settings

The model picker uses your GitHub Copilot account. Choosing a Claude model here still
uses Copilot. The second picker lists the effort levels that Copilot advertises for
the chosen model. Choose **Copilot default** to omit the effort parameter. Cancelling
either picker keeps the previous settings.

Explai remembers the pair across restarts. The choice applies to explanations, follow-ups,
implementation searches and caller traces. Use `:ExplaiEffort default` to reset only
the effort. For a model that supports it, `:ExplaiEffort high` selects high effort directly.

## The popup

- Stays open until you close it: `q`/`<Esc>` inside it, `<Esc>` in the code, or entering
  insert mode. It is attached to the line, so it scrolls with the code.
- The popup opens focused. Use `<C-w>p` to return to your code and `<leader>al` to refocus the answer.
- Inside: `y` copy · `o` open as a Markdown split · `m` more detail · `<CR>` jump to the step
  under the cursor (callers) · `e` explain the match (find) · `q` close.
- Explai reuses answers for the same selection, question, detail level, model and effort while the buffer is unchanged.

## Follow-ups and pins

Once the answer finishes, press `a` to ask a follow-up. Explai sends
the original explanation prompt and up to three recent exchanges to Copilot. Follow-ups
on callers and search matches start from the displayed result. Editing the source does
not update this snapshot. Start a new explanation to use the latest code.

Press `p` to pin the popup in the top-right corner and return to editing. The answer
stays visible across scrolling, insert mode and buffer changes in the same tab.
Use `<leader>al` to focus it again, then `p` to reattach it or `q` to close it.
A new result replaces the current popup. Unloading the source closes it.

## Explain a function

Place the cursor inside a method and press `<leader>ao`. Explai uses Tree-sitter to
select the nearest supported function, including its signature and body. A nested
function takes precedence over its parent. Use `:ExplaiFunction!` for more detail.
If your language has no parser or the function is unrecognized, select it and use
`<leader>ae`.

## History

Press `<leader>ah` to choose from the 30 most recent distinct results, including caller traces
and implementation matches. Reopening an answer moves it to the top without calling Copilot.
Answers are snapshots and can become outdated after edits. History stays in memory for this
Neovim session. Wiping a source buffer removes its entries from the picker.

## Trace callers

Builds the incoming call tree from the language server (Roslyn, clangd, …), then the model
fills in what LSP misses (interfaces, events/delegates, DI) using read-only tools and checks
the call sites. Shows 1–3 paths from entry point to target. All steps also go to the
quickfix list (`]q`/`[q`). Without a language server it falls back to text search.

## Find implementation

The model searches with read-only tools (LSP workspace symbols, ripgrep, file listing,
file reading, references, call hierarchy), then jumps to the best match and highlights it.
With several matches you get a picker; all matches go to the quickfix list.

## Requirements

Neovim 0.11+, `curl`, `rg`, and a GitHub Copilot sign-in (`:Copilot auth`).
Copilot tokens are passed to curl on stdin, never on the command line.
