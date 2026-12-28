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

-- Rex starts from launchd, whose PATH has neither ghq nor the git it calls.
local profile_bin = "/etc/profiles/per-user/" .. os.getenv("USER") .. "/bin"

local function ghq(args)
	local result, err = rex.exec({ profile_bin .. "/ghq", unpack(args) }, {
		env = { PATH = profile_bin .. ":/usr/bin:/bin" },
	})
	if err ~= nil then
		error(err, 0)
	end
	if not result.ok then
		error(result.stderr, 0)
	end
	return result.stdout
end

local function call(method, args)
	local result, err = rex.call(method, args)
	if err ~= nil then
		error(err, 0)
	end
	return result
end

local function open_sessions()
	local ids = {}
	for _, session in ipairs(call("session.list", {}).sessions) do
		ids[session.label] = session.session_id
	end
	return ids
end

local function new_session(label, cwd)
	return call("session.create", {
		label = label,
		initial_windows = {
			{
				layout = rex.layout.block({
					flavor = "com.superlogical.terminal.shell",
					options = { cwd = cwd },
				}),
			},
		},
	}).session_id
end

rex.action({
	name = "open_repository",
	title = "Open Repository…",
	description = "Go to the session of a ghq repository, creating it if needed.",
	run = function()
		local open = open_sessions()
		local items = {}
		for path in ghq({ "list" }):gmatch("[^\n]+") do
			local label = path:match("^[^/]+/(.+)$")
			items[#items + 1] = {
				id = path,
				title = label,
				icon = "folder",
				detail = open[label] and "open" or nil,
			}
		end

		local path = rex.ui.pick({ title = "Open repository", placeholder = "Filter repositories", items = items })
		if path == nil then
			return
		end

		local label = path:match("^[^/]+/(.+)$")
		local root = ghq({ "root" }):gsub("%s+$", "")
		local id = open[label] or new_session(label, root .. "/" .. path)
		rex.client.queue("session.select", { session_id = id })
	end,
})
bind("g", "open_repository")
