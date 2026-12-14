-- Drop-in Neovim 0.11+ LSP configuration for Asmvel (live `anvil check` squiggles, hover & completion)
-- Place in ~/.config/nvim/after/ftplugin/asm.lua or source from init.lua
local this_dir = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h")
local bundled_lsp = vim.fn.fnamemodify(this_dir .. "/../lsp/asmvel-lsp.js", ":p")

vim.api.nvim_create_autocmd("FileType", {
  pattern = { "asm", "gas", "s" },
  callback = function(ev)
    local root = vim.fs.root(ev.buf, { "asmvel.packages", ".git" }) or vim.fn.getcwd()
    local lsp_bin = root .. "/ide/lsp/asmvel-lsp.js"
    if vim.fn.filereadable(lsp_bin) == 0 then
      lsp_bin = bundled_lsp
    end
    if vim.fn.filereadable(lsp_bin) == 0 then return end
    vim.lsp.start({
      name = "asmvel-lsp",
      cmd = { "node", lsp_bin },
      root_dir = root,
    })
  end,
})
