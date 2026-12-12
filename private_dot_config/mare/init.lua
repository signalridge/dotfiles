-- Managed by chezmoi. Credentials stay in mare's auth.json; model choices made
-- with /model stay in state.json so changing models does not require dot apply.
mare.setup({})

-- Binary updates are managed by aqua rather than mare's update notifier.
mare.plugin("update-check", { enabled = false })
