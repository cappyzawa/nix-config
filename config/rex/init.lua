local prefix = "ctrl+t"

local function bind(key, action, args)
	rex.bind(prefix .. ">" .. key, action, args)
end

bind(prefix, "pane.send_key", { key = prefix })

bind("\\", "pane.split", { direction = "right" })
bind("shift+\\", "pane.split", { direction = "left" })
bind("-", "pane.split", { direction = "down" })
bind("shift+-", "pane.split", { direction = "up" })
bind("=", "pane.balance")
bind("z", "pane.zoom")
bind("x", "pane.close")
bind("v", "pane.copy_mode.enter")

for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
	bind(key, "pane.focus", { direction = direction })
	bind("shift+" .. key, "pane.resize", { direction = direction })
end

bind("c", "client.tab.new")
bind("ctrl+l", "client.tab.next")
bind("ctrl+h", "client.tab.previous")
bind("]", "client.tab.move", { direction = "forward" })
bind("[", "client.tab.move", { direction = "backward" })
for index = 1, 9 do
	bind(tostring(index), "client.tab.goto", { index = index })
end

bind("w", "session.switch")

local app_settings = {
	["interface.appearance.scheme"] = "auto",
	["interface.appearance.style"] = "glass",
	["interface.toolbar.layout"] = "left",
	["interface.tabs.color"] = "always",
	["interface.tabs.shell_icon_theme"] = "theme_accent",
	["themes.dark.palette"] = "neon-arcade",
	["terminal.typography.font"] = "Moralerspace Argon",
	["terminal.typography.size"] = 18,
	["terminal.keyboard.option"] = "sends_alt",
	["terminal.cursor.style"] = "block",
	["terminal.cursor.blink"] = "off",
	["interface.pane_padding.horizontal"] = 5,
	["interface.pane_padding.vertical"] = 5,
}

-- `rex.set` does not cover app settings yet, so they are applied by running
-- this action once per machine and after each change.
rex.action({
	name = "apply_app_settings",
	title = "Apply App Settings from init.lua",
	run = function()
		for name, value in pairs(app_settings) do
			rex.client.queue("client.setting." .. name, { value = value })
		end
	end,
})

require("rex-workspaces").setup({
	-- Rex starts from launchd, whose PATH lacks the Nix profile.
	bin = "/etc/profiles/per-user/" .. os.getenv("USER") .. "/bin/rex-workspaces",
	repos = "ghq list --full-path",
})
bind("g", "workspaces_open_repo")
bind("n", "workspaces_open")
