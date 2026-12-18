local Multiplex = function()
    local nvim_socket = os.getenv("NVIM")
    if nvim_socket then
        -- Try to connect to the parent nvim instance
        local ok, parent_chan = pcall(vim.fn.sockconnect, "pipe", nvim_socket, { rpc = true })

        -- pcall returns status and result. sockconnect returns a channel id > 0 on success.
        if ok and parent_chan and parent_chan ~= 0 then
            -- If connection is successful, we are in a nested nvim.
            -- Send command to parent via RPC and wait for it to be processed.
            local req_ok = pcall(vim.fn.rpcrequest, parent_chan, "nvim_exec2", "terminal", {})
            vim.fn.chanclose(parent_chan)
            if req_ok then
                vim.cmd("q")
                return
            end
        end
    end
    -- If not a nested nvim, or if connection failed, open terminal in current instance.
    vim.cmd("terminal")
end

vim.api.nvim_create_user_command("Multiplex", Multiplex, {})

local Cvd = function()
    if vim.bo.buftype ~= "terminal" then
        return
    end
    local job_id = vim.b.terminal_job_id
    if not job_id then
        return
    end
    local ok, pid = pcall(vim.fn.jobpid, job_id)
    if not ok or not pid or pid <= 0 then
        return
    end
    local cwd = vim.uv.fs_realpath("/proc/" .. pid .. "/cwd")
    if cwd and cwd ~= "" then
        vim.api.nvim_set_current_dir(cwd)
        vim.notify("Changed cwd to " .. cwd)
    end
end

vim.api.nvim_create_user_command("Cvd", Cvd, {})
