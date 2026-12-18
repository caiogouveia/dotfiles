vim.opt.guicursor = "n-v-c:block,i-ci-ve:ver25,r-cr:hor20,o:hor50"

vim.opt.nu = true
vim.opt.relativenumber = true

vim.opt.tabstop = 4
vim.opt.softtabstop = 4
vim.opt.shiftwidth = 4
vim.opt.expandtab = true

vim.opt.smartindent = true
vim.opt.autoindent = true
vim.opt.cindent = false

vim.opt.wrap = false

vim.opt.swapfile = false
vim.opt.backup = false
vim.opt.undodir = os.getenv("HOME") .. "/.vim/undodir"
vim.opt.undofile = true

vim.opt.hlsearch = false
vim.opt.incsearch = true

vim.opt.termguicolors = true

vim.opt.scrolloff = 8
vim.opt.signcolumn = "yes"
vim.opt.isfname:append("@-@")

vim.opt.updatetime = 50

vim.opt.colorcolumn = "80"
vim.opt.cursorline = true
vim.opt.cursorcolumn = false

-- Clipboard: só o yank (y) vai para o clipboard do sistema; d/x/c ficam só no
-- nvim, para não apagar o que está lá (ex.: uma captura de tela a colar no
-- Claude Code). Ao voltar para o nvim, o texto do clipboard vira o registro
-- padrão, então o p continua colando o que foi copiado fora.
vim.opt.clipboard = ""

local clip_group = vim.api.nvim_create_augroup("ClipboardSync", { clear = true })
local last_clip = nil -- último texto trocado com o clipboard do sistema

vim.api.nvim_create_autocmd("TextYankPost", {
    group = clip_group,
    callback = function()
        local ev = vim.v.event
        if ev.operator == "y" and ev.regname == "" then
            vim.fn.setreg("+", ev.regcontents, ev.regtype)
            last_clip = table.concat(ev.regcontents, "\n")
        end
    end,
})

vim.api.nvim_create_autocmd("FocusGained", {
    group = clip_group,
    callback = function()
        if vim.fn.executable("wl-paste") == 0 then return end
        -- só texto: se o clipboard tiver uma imagem, não mexe em nada
        vim.system({ "wl-paste", "--list-types" }, { text = true }, function(types)
            if types.code ~= 0 or not types.stdout:find("text/plain", 1, true) then return end
            vim.system({ "wl-paste", "--no-newline", "--type", "text/plain" }, { text = true }, function(r)
                if r.code ~= 0 or r.stdout == "" or r.stdout == last_clip then return end
                vim.schedule(function()
                    last_clip = r.stdout
                    vim.fn.setreg('"', r.stdout)
                end)
            end)
        end)
    end,
})

vim.opt.showmode = true
vim.opt.cmdheight = 1

-- MDX filetype detection
vim.filetype.add({
    extension = {
        mdx = "mdx",
    },
})
