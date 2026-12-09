-- Backdrop escuro atrás de janelas flutuantes de plugins que não têm um próprio.
local M = {}

-- Opacidade: 0 = preto sólido, 100 = invisível.
M.BLEND = 30

local function size()
	return { relative = "editor", row = 0, col = 0, width = vim.o.columns, height = vim.o.lines }
end

-- Abre uma janela preta translúcida abaixo de `target` e a fecha junto com ela.
local function open(target)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.bo[buf].bufhidden = "wipe"
	local win = vim.api.nvim_open_win(
		buf,
		false,
		vim.tbl_extend("force", size(), {
			style = "minimal",
			border = "none",
			focusable = false,
			-- folga para as bordas e o preview, que são janelas separadas
			zindex = (vim.api.nvim_win_get_config(target).zindex or 50) - 5,
			noautocmd = true,
		})
	)
	vim.api.nvim_set_hl(0, "Backdrop", { bg = "#000000" })
	vim.wo[win].winhighlight = "Normal:Backdrop"
	vim.wo[win].winblend = M.BLEND

	local group = vim.api.nvim_create_augroup("Backdrop" .. target, { clear = true })
	vim.api.nvim_create_autocmd("VimResized", {
		group = group,
		callback = function()
			if vim.api.nvim_win_is_valid(win) then
				vim.api.nvim_win_set_config(win, size())
			end
		end,
	})
	vim.api.nvim_create_autocmd("WinClosed", {
		group = group,
		pattern = tostring(target),
		callback = function()
			vim.api.nvim_del_augroup_by_id(group)
			vim.schedule(function()
				if vim.api.nvim_win_is_valid(win) then
					vim.api.nvim_win_close(win, true)
				end
			end)
		end,
	})
end

-- Liga o backdrop para toda janela flutuante cujo buffer tenha o filetype dado.
function M.attach(filetype)
	vim.api.nvim_create_autocmd("FileType", {
		pattern = filetype,
		callback = function(args)
			local win = vim.fn.bufwinid(args.buf)
			if win ~= -1 and vim.api.nvim_win_get_config(win).relative ~= "" then
				open(win)
			end
		end,
	})
end

return M
