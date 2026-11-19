local function gh(repo)
    return "https://github.com/" .. repo
end

-- [[ LSP Configuration ]]
-- Brief aside: **What is LSP?**
--
-- LSP is an initialism you've probably heard, but might not understand what it is.
--
-- LSP stands for Language Server Protocol. It's a protocol that helps editors
-- and language tooling communicate in a standardized fashion.
--
-- In general, you have a "server" which is some tool built to understand a particular
-- language (such as `gopls`, `lua_ls`, `rust_analyzer`, etc.). These Language Servers
-- (sometimes called LSP servers, but that's kind of like ATM Machine) are standalone
-- processes that communicate with some "client" - in this case, Neovim!
--
-- LSP provides Neovim with features like:
--  - Go to definition
--  - Find references
--  - Autocompletion
--  - Symbol Search
--  - and more!
--
-- Thus, Language Servers are external tools that must be installed separately from
-- Neovim. This is where `mason` and related plugins come into play.
--
-- If you're wondering about lsp vs treesitter, you can check out the wonderfully
-- and elegantly composed help section, `:help lsp-vs-treesitter`

-- Useful status updates for LSP
vim.pack.add({ gh("j-hui/fidget.nvim") })
require("fidget").setup({})

--  This function gets run when an LSP attaches to a particular buffer.
--    That is to say, every time a new file is opened that is associated with
--    an lsp (for example, opening `main.rs` is associated with `rust_analyzer`) this
--    function will be executed to configure the current buffer
vim.api.nvim_create_autocmd("LspAttach", {
    group = vim.api.nvim_create_augroup("kickstart-lsp-attach", { clear = true }),
    callback = function(event)
        -- NOTE: Remember that Lua is a real programming language, and as such it is possible
        -- to define small helper and utility functions so you don't have to repeat yourself.
        --
        -- In this case, we create a function that lets us more easily define mappings specific
        -- for LSP related items. It sets the mode, buffer and description for us each time.
        local map = function(keys, func, desc, mode)
            mode = mode or "n"
            vim.keymap.set(mode, keys, func, { buffer = event.buf, desc = "LSP: " .. desc })
        end

        -- Rename the variable under your cursor.
        --  Most Language Servers support renaming across files, etc.
        map("<leader>ln", vim.lsp.buf.rename, "Re[n]ame")

        -- Execute a code action, usually your cursor needs to be on top of an error
        -- or a suggestion from your LSP for this to activate.
        map("<leader>la", vim.lsp.buf.code_action, "Code [A]ction", { "n", "x" })

        -- WARN: This is not Goto Definition, this is Goto Declaration.
        --  For example, in C this would take you to the header.
        map("<leader>le", vim.lsp.buf.declaration, "Goto d[E]claration")

        -- The following two autocommands are used to highlight references of the
        -- word under your cursor when your cursor rests there for a little while.
        --    See `:help CursorHold` for information about when this is executed
        --
        -- When you move your cursor, the highlights will be cleared (the second autocommand).
        local client = vim.lsp.get_client_by_id(event.data.client_id)

        -- Configure Ruff to play nice with BasedPyright
        if client and client.name == "ruff" then
            client.server_capabilities.hoverProvider = false
        end

        if client and client.name == "sonarlint.nvim" then
            client.server_capabilities.textDocumentSync.change = 0
            local changetracking = vim.lsp._changetracking
            changetracking.reset_buf(client, event.buf)
            changetracking.reset(client)
            changetracking.init(client, event.buf)
        end

        if client and client:supports_method("textDocument/documentHighlight", event.buf) then
            local highlight_augroup = vim.api.nvim_create_augroup("kickstart-lsp-highlight", { clear = false })
            vim.api.nvim_create_autocmd({ "CursorHold", "CursorHoldI" }, {
                buffer = event.buf,
                group = highlight_augroup,
                callback = vim.lsp.buf.document_highlight,
            })

            vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
                buffer = event.buf,
                group = highlight_augroup,
                callback = vim.lsp.buf.clear_references,
            })

            vim.api.nvim_create_autocmd("LspDetach", {
                group = vim.api.nvim_create_augroup("kickstart-lsp-detach", { clear = true }),
                callback = function(event2)
                    vim.lsp.buf.clear_references()
                    vim.api.nvim_clear_autocmds({ group = "kickstart-lsp-highlight", buffer = event2.buf })
                end,
            })
        end

        -- The following code creates a keymap to toggle inlay hints in your
        -- code, if the language server you are using supports them
        --
        -- This may be unwanted, since they displace some of your code
        if client and client:supports_method("textDocument/inlayHint", event.buf) then
            map("<leader>th", function()
                vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled({ bufnr = event.buf }))
            end, "[T]oggle Inlay [H]ints")
        end
    end,
})

-- Enable the following language servers
--  Feel free to add/remove any LSPs that you want here. They will automatically be installed.
--  See `:help lsp-config` for information about keys and how to configure
---@type table<string, vim.lsp.Config>
local servers = {
    basedpyright = {
        disableOrganizeImports = true,
        settings = {
            basedpyright = {
                analysis = {
                    autoSearchPaths = true,
                    useLibraryCodeForTypes = true,
                    diagnosticMode = "workspace",
                    autoImportCompletions = true,
                    diagnosticSeverityOverrides = {
                        reportAny = "none",
                        reportExplicitAny = "none",
                        reportMissingReturnType = "error",
                    },
                },
            },
        },
    },
    gopls = {
        settings = {
            gopls = {
                analyses = {
                    unusedparams = true,
                },
                staticcheck = true,
                gofumpt = true,
            },
        },
    },
    ts_ls = {},
    lua_ls = {
        on_init = function(client)
            client.server_capabilities.documentFormattingProvider = false -- Disable formatting (formatting is done by stylua)

            if client.workspace_folders then
                local path = client.workspace_folders[1].name
                if
                    path ~= vim.fn.stdpath("config")
                    and (vim.uv.fs_stat(path .. "/.luarc.json") or vim.uv.fs_stat(path .. "/.luarc.jsonc"))
                then
                    return
                end
            end
            client.config.settings.Lua = vim.tbl_deep_extend("force", client.config.settings.Lua, {
                runtime = {
                    version = "LuaJIT",
                    path = { "lua/?.lua", "lua/?/init.lua" },
                },
                workspace = {
                    checkThirdParty = false,
                    -- NOTE: this is a lot slower and will cause issues when working on your own configuration.
                    --  See https://github.com/neovim/nvim-lspconfig/issues/3189
                    library = vim.api.nvim_get_runtime_file("", true),
                },
            })
        end,
        ---@type lspconfig.settings.lua_ls
        settings = {
            Lua = {
                format = { enable = false }, -- Disable formatting (formatting is done by stylua)
            },
        },
    },
}

vim.pack.add({
    gh("neovim/nvim-lspconfig"),
    gh("mason-org/mason.nvim"),
    gh("mason-org/mason-lspconfig.nvim"),
    gh("WhoIsSethDaniel/mason-tool-installer.nvim"),
    { src = "https://gitlab.com/schrieveslaach/sonarlint.nvim", name = "sonarlint.nvim" },
})

-- Automatically install LSPs and related tools to stdpath for Neovim
require("mason").setup({})

-- Translates between nvim-lspconfig server names and mason.nvim package names (e.g. lua_ls <-> lua-language-server)
require("mason-lspconfig").setup({
    automatic_enable = false, -- Change to true to auto-enable servers installed manually via :Mason
})

-- Define the list of tools to be installed
local ensure_installed = vim.tbl_keys(servers or {})
vim.list_extend(ensure_installed, {
    -- linters
    "jsonlint",
    "pylint",
    "mypy",
    "codespell",
    "markdownlint",
    "sonarlint-language-server",
    "golangci-lint",
    -- formatters
    "stylua",
    "prettier",
    "ruff",
    "mdformat",
    "goimports",
    "gofumpt",
})

require("mason-tool-installer").setup({ ensure_installed = ensure_installed })

-- Setup native vim.lsp configs
for name, server in pairs(servers) do
    vim.lsp.config(name, server)
    vim.lsp.enable(name)
end

-- Sonarlint specific setup
require("sonarlint").setup({
    server = {
        cmd = {
            "sonarlint-language-server",
            "-stdio",
            "-analyzers",
            vim.fn.expand("$MASON/share/sonarlint-analyzers/sonarpython.jar"),
            vim.fn.expand("$MASON/share/sonarlint-analyzers/sonarjs.jar"),
        },
    },
    filetypes = { "python", "javascript", "typescript" },
})

vim.api.nvim_create_autocmd("BufWritePost", {
    group = vim.api.nvim_create_augroup("sonarlint-on-save", { clear = true }),
    callback = function(event)
        for _, client in ipairs(vim.lsp.get_clients({ bufnr = event.buf, name = "sonarlint.nvim" })) do
            client:notify("textDocument/didChange", {
                textDocument = {
                    uri = vim.uri_from_bufnr(event.buf),
                    version = vim.lsp.util.buf_versions[event.buf] or 0,
                },
                contentChanges = { { text = vim.lsp._buf_get_full_text(event.buf) } },
            }, event.buf)
        end
    end,
})

-- Mdformat plugin
local registry = require("mason-registry")
registry:on("package:install:success", function(pkg)
    if pkg.name == "mdformat" then
        vim.schedule(function()
            vim.notify("Installing mdformat plugins (GFM, Frontmatter)...", vim.log.levels.INFO)
            local install_path = pkg:get_install_path()
            local venv_pip = install_path .. "/venv/bin/pip"
            vim.fn.jobstart({ venv_pip, "install", "mdformat-gfm", "mdformat-frontmatter" }, {
                on_exit = function(_, code)
                    if code == 0 then
                        vim.notify("mdformat plugins installed successfully!", vim.log.levels.INFO)
                    else
                        vim.notify("Failed to install mdformat plugins.", vim.log.levels.ERROR)
                    end
                end,
            })
        end)
    end
end)

-- vim: ts=2 sts=2 sw=2 et
