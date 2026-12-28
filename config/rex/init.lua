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
