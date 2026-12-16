local function gh(repo)
    return "https://github.com/" .. repo
end

vim.pack.add({ gh("vuki656/review.nvim") })

local autoclose = vim.env.REVIEW_AUTOCLOSE == "1"
local review_dir = vim.uv.os_tmpdir() .. "/nvim-review"
local opts = {
    keymaps = { toggle = "<leader>rv" },
    tmux = { target = vim.env.REVIEW_TMUX_TARGET or "!", auto_enter = true },
}

local function absolutize(content, root)
    local out = {}
    local in_fence = false
    local drop_blank = false
    for _, line in ipairs(vim.split(content, "\n", { plain = true })) do
        if line:match("^```") or line:match("^~~~") then
            in_fence = not in_fence
            drop_blank = false
            out[#out + 1] = line
        elseif not in_fence and line:match("^## .+$") then
            drop_blank = true
        elseif drop_blank and line == "" then
            drop_blank = false
        else
            drop_blank = false
            if not in_fence then
                local label, path, rest = line:match("^### (%[[%w_]+%] )(.-)(:%d+%-?%d*)$")
                if label then
                    local target = vim.uv.fs_stat(root .. "/" .. path) and (root .. "/" .. path) or path
                    line = "## " .. label .. target .. rest
                end
            end
            out[#out + 1] = line
        end
    end
    return table.concat(out, "\n")
end

if autoclose then
    local key = vim.fn.getcwd():gsub("[^%w]+", "_")
    opts.export = {
        on_export = function(content)
            vim.fn.mkdir(review_dir, "p")
            local root = require("review.core.git").get_root() or vim.fn.getcwd()
            local body = absolutize(content, root)
            local path = review_dir .. "/" .. key .. ".md"
            return vim.fn.writefile(vim.split(body, "\n", { plain = true }), path) == 0
        end,
    }
end

require("review").setup(opts)

if autoclose then
    vim.o.title = true
    vim.o.titlestring = "review: " .. vim.fn.fnamemodify(vim.fn.getcwd(), ":t")
    local function other_reviews_open()
        local out = vim.system({ "tmux", "list-windows", "-a", "-F", "#{pane_id} #{@nvim-review}" }):wait().stdout or ""
        for line in out:gmatch("[^\r\n]+") do
            local pane, flag = line:match("^(%S+)%s+(%S+)")
            if flag == "1" and pane ~= vim.env.TMUX_PANE then return true end
        end
        return false
    end
    local function deliver()
        local files = vim.fn.glob(review_dir .. "/*.md", false, true)
        table.sort(files)
        local chunks = {}
        for _, file in ipairs(files) do
            chunks[#chunks + 1] = table.concat(vim.fn.readfile(file), "\n")
        end
        local content = table.concat(chunks, "\n\n")
        if content ~= "" then
            local tmp = vim.fn.tempname()
            vim.fn.writefile(vim.split(content, "\n", { plain = true }), tmp)
            local target = vim.env.REVIEW_TMUX_TARGET or "!"
            vim.system({ "tmux", "load-buffer", "--", tmp }):wait()
            vim.system({ "tmux", "paste-buffer", "-p", "-t", target }):wait()
            vim.wait(200, function() return false end)
            vim.system({ "tmux", "send-keys", "-t", target, "Enter" }):wait()
            os.remove(tmp)
        end
        vim.fn.delete(review_dir, "rf")
    end
    vim.api.nvim_create_autocmd("TabClosed", {
        group = vim.api.nvim_create_augroup("review-autoclose", { clear = true }),
        callback = function()
            vim.defer_fn(function()
                local scratch = vim.api.nvim_buf_get_name(0) == "" and vim.bo.buftype == ""
                if not scratch or require("review").is_open() then return end
                if not other_reviews_open() then deliver() end
                vim.cmd("qa!")
            end, 300)
        end,
    })
end
