--[[ Fisch Hub — single-file release. Build 1.4.2-single
     Entry: loadstring(game:HttpGet(https://raw.githubusercontent.com/ASURAISDEAD/venice-fisch-hub/refs/heads/main/fisch.lua))()
     All 17 modules are registered in-process in dependency order.
     Upload as one file. Nothing is fetched at runtime. ]]

local P = game:GetService("Players")
local RS = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local HS = game:GetService("HttpService")
local CG = game:GetService("CoreGui")
local TS = game:GetService("TeleportService")
local VU = game:GetService("VirtualUser")
local VIM = game:GetService("VirtualInputManager")
local LP = P.LocalPlayer

local Hub = {}
Hub.__index = Hub
Hub.Name = "Aurora"
Hub.Version = "1.4.2-single"
Hub.Mobile = UIS.TouchEnabled and not UIS.KeyboardEnabled
Hub.Con, Hub.Threads, Hub.Mods, Hub.Rest, Hub.Flags = {}, {}, {}, {}, {}
Hub.Booted, Hub.Dead = false, false
_G.FischHub = Hub

local ORDER = {
	"core/config", "core/remote", "core/character", "core/math", "util/notify",
	"ui/widgets", "ui/tabs", "ui/window",
	"modules/autofish", "modules/minigame", "modules/sell", "modules/teleport",
	"modules/esp", "modules/shop", "modules/misc", "modules/webhook",
}
local CORE = { ["core/config"] = true, ["core/remote"] = true, ["core/character"] = true, ["core/math"] = true }

function Hub:Log(...) print("[Fisch] " .. table.concat({ ... }, " ")) end
function Hub:Warn(...) warn("[Fisch] " .. table.concat({ ... }, " ")) end

function Hub:Define(path, factory)
	if self.Mods[path] then return self.Mods[path] end
	local ok, mod = pcall(factory)
	if not ok or type(mod) ~= "table" then self:Warn("define", path, tostring(mod)) return nil end
	mod.__path = path
	mod.Hub = self
	if mod.State == nil then mod.State = false end
	self.Mods[path] = mod
	return mod
end

function Hub:Require(path) return self.Mods[path] end

function Hub:Track(conn)
	if typeof(conn) == "RBXScriptConnection" then table.insert(self.Con, conn) end
	return conn
end

function Hub:On(signal, fn)
	if not signal then return nil end
	local conn
	local ok = pcall(function() conn = signal:Connect(fn) end)
	if ok and conn then return self:Track(conn) end
	return nil
end

function Hub:Spawn(fn)
	local thread = coroutine.create(fn)
	local rec = { thread = thread, alive = true }
	table.insert(self.Threads, rec)
	task.spawn(function()
		local ok, err = coroutine.resume(thread)
		if not ok then self:Warn("thread", tostring(err)) end
		rec.alive = false
	end)
	return rec
end

function Hub:Kill(rec) if rec then rec.alive = false end end

function Hub:Flag(key, default)
	if self.Flags[key] == nil then self.Flags[key] = default end
	return self.Flags[key]
end

function Hub:RegisterRestore(fn) table.insert(self.Rest, fn) end

function Hub:RunRestores()
	for i = #self.Rest, 1, -1 do pcall(self.Rest[i]) end
	table.clear(self.Rest)
end

-- ============ util/notify ============
Hub:Define("util/notify", function()
	local N = {}
	local LIFE, MAX = 2.4, 4
	local COL = {
		info = Color3.fromRGB(96, 150, 255), ok = Color3.fromRGB(110, 220, 150),
		warn = Color3.fromRGB(255, 190, 80), error = Color3.fromRGB(255, 100, 110),
	}
	N._q, N._live = {}, {}

	function N:Parent()
		local ok, cg = pcall(function() return CG end)
		if ok and cg then return cg end
		return LP:FindFirstChild("PlayerGui")
	end

	function N:Push(text, tier)
		tier = COL[tier] and tier or "info"
		table.insert(self._q, { text = tostring(text), tier = tier })
		self:Drain()
	end

	function N:Drain()
		while #self._live < MAX and #self._q > 0 do self:Show(table.remove(self._q, 1)) end
	end

	function N:Show(item)
		local parent = self:Parent() if not parent then return end
		if not self._gui or not self._gui.Parent then
			local g = Instance.new("ScreenGui")
			g.Name, g.ResetOnSpawn, g.IgnoreGuiInset = "FischToasts", false, true
			g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
			g.Parent = parent
			self._gui = g
		end
		local holder = Instance.new("Frame")
		holder.Size = UDim2.fromOffset(240, 40)
		holder.Position = UDim2.new(1, -256, 0, 96 + #self._live * 46)
		holder.BackgroundColor3 = Color3.fromRGB(24, 26, 32)
		holder.BorderSizePixel = 0
		holder.Parent = self._gui
		local c = Instance.new("UICorner") c.CornerRadius = UDim.new(0, 8) c.Parent = holder
		local bar = Instance.new("Frame")
		bar.Size, bar.BackgroundColor3, bar.BorderSizePixel = UDim2.new(0, 4, 1, 0), COL[item.tier], 0
		bar.Parent = holder
		local label = Instance.new("TextLabel")
		label.Size, label.Position = UDim2.new(1, -16, 1, 0), UDim2.fromOffset(12, 0)
		label.BackgroundTransparency = 1
		label.Text, label.TextColor3, label.TextSize = item.text, Color3.fromRGB(238, 241, 247), 12
		label.Font, label.TextWrapped = Enum.Font.Gotham, true
		label.TextXAlignment, label.Parent = Enum.TextXAlignment.Left, holder
		table.insert(self._live, holder)
		task.delay(LIFE, function()
			for i, inst in ipairs(self._live) do
				if inst == holder then table.remove(self._live, i) break end
			end
			pcall(function() holder:Destroy() end)
			self:Drain()
		end)
	end

	function N:Clear()
		for _, inst in ipairs(self._live) do pcall(function() inst:Destroy() end) end
		table.clear(self._live) table.clear(self._q)
	end

	function N:Start() self.State = true end
	function N:Stop() self.State = false self:Clear() end
	function N:Toggle() if self.State then self:Stop() else self:Start() end return self.State end
	return N
end)

-- ============ ui/widgets ============
Hub:Define("ui/widgets", function()
	local W = {}
	function W:Theme() return self.Window:Theme() end
	function W:Make(class, props, parent) return self.Window:Make(class, props, parent) end

	function W:Row(parent, height)
		local row = self:Make("Frame", {
			Size = UDim2.new(1, 0, 0, height or 44), BackgroundColor3 = self:Theme().panel, BorderSizePixel = 0,
		}, parent)
		self.Window:Corner(row, 8)
		return row
	end

	function W:Label(parent, text)
		return self:Make("TextLabel", {
			Size = UDim2.new(1, -120, 0, 44), Position = UDim2.fromOffset(12, 0), BackgroundTransparency = 1,
			Text = text, TextColor3 = self:Theme().text, TextSize = 13, Font = Enum.Font.Gotham,
			TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		}, parent)
	end

	function W:Toggle(parent, text, default, callback)
		local theme = self:Theme()
		local row = self:Row(parent)
		self:Label(row, text)
		local state = default == true
		local btn = self:Make("TextButton", {
			Size = UDim2.fromOffset(52, 28), Position = UDim2.new(1, -64, 0.5, -14),
			BackgroundColor3 = state and theme.ok or theme.stroke, Text = state and "ON" or "OFF",
			TextColor3 = theme.text, TextSize = 12, Font = Enum.Font.GothamBold, BorderSizePixel = 0,
		}, row)
		self.Window:Corner(btn, 14)
		local function apply(v)
			state = v
			btn.BackgroundColor3 = state and theme.ok or theme.stroke
			btn.Text = state and "ON" or "OFF"
			if callback then task.spawn(callback, state) end
		end
		btn.MouseButton1Click:Connect(function() apply(not state) end)
		return { set = apply, get = function() return state end }
	end

	function W:Slider(parent, text, min, max, default, callback)
		local theme = self:Theme()
		local holder = self:Make("Frame", {
			Size = UDim2.new(1, 0, 0, 66), BackgroundColor3 = theme.panel, BorderSizePixel = 0,
		}, parent)
		self.Window:Corner(holder, 8)
		local label = self:Make("TextLabel", {
			Size = UDim2.new(1, -24, 0, 22), Position = UDim2.fromOffset(12, 6), BackgroundTransparency = 1,
			Text = ("%s  ·  %s"):format(text, tostring(default)), TextColor3 = theme.text, TextSize = 12,
			Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left,
		}, holder)
		local track = self:Make("Frame", {
			Size = UDim2.new(1, -24, 0, 10), Position = UDim2.fromOffset(12, 40),
			BackgroundColor3 = theme.stroke, BorderSizePixel = 0,
		}, holder)
		self.Window:Corner(track, 5)
		local fill = self:Make("Frame", { Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = theme.accent, BorderSizePixel = 0 }, track)
		self.Window:Corner(fill, 5)
		local value = default
		local function render()
			fill.Size = UDim2.fromScale(math.clamp((value - min) / math.max(max - min, 1e-6), 0, 1), 1)
			label.Text = ("%s  ·  %s"):format(text, tostring(math.floor(value * 100 + 0.5) / 100))
		end
		local function setFrom(x)
			local a = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
			value = min + (max - min) * a
			render()
			if callback then task.spawn(callback, value) end
		end
		track.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then setFrom(input.Position.X) end
		end)
		track.InputChanged:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then setFrom(input.Position.X) end
		end)
		render()
		return { set = function(v) value = math.clamp(v, min, max) render() end, get = function() return value end }
	end

	function W:Dropdown(parent, text, options, default, callback)
		local theme = self:Theme()
		local holder = self:Make("Frame", {
			Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = theme.panel, BorderSizePixel = 0, ClipsDescendants = true,
		}, parent)
		self.Window:Corner(holder, 8)
		local head = self:Make("TextButton", {
			Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1,
			Text = ("%s  ·  %s"):format(text, tostring(default)), TextColor3 = theme.text, TextSize = 13,
			Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left,
		}, holder)
		local pad = Instance.new("UIPadding") pad.PaddingLeft = UDim.new(0, 12) pad.Parent = head
		local list = self:Make("Frame", {
			Size = UDim2.new(1, -16, 0, 0), Position = UDim2.fromOffset(8, 44),
			BackgroundTransparency = 1, Visible = false, AutomaticSize = Enum.AutomaticSize.Y,
		}, holder)
		local layout = Instance.new("UIListLayout") layout.Padding = UDim.new(0, 4) layout.Parent = list
		local search = self:Make("TextBox", {
			Size = UDim2.new(1, 0, 0, 36), BackgroundColor3 = theme.bg, Text = "", PlaceholderText = "search",
			TextColor3 = theme.text, TextSize = 12, Font = Enum.Font.Gotham, BorderSizePixel = 0,
			ClearTextOnFocus = false,
		}, list)
		self.Window:Corner(search, 6)
		local value = default
		local rows = {}
		for _, opt in ipairs(options) do
			local btn = self:Make("TextButton", {
				Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = theme.bg, Text = opt,
				TextColor3 = theme.text, TextSize = 12, Font = Enum.Font.Gotham, BorderSizePixel = 0,
			}, list)
			btn.MouseButton1Click:Connect(function()
				value = opt
				head.Text = ("%s  ·  %s"):format(text, opt)
				list.Visible = false
				holder.Size, holder.ClipsDescendants = UDim2.new(1, 0, 0, 44), true
				if callback then task.spawn(callback, opt) end
			end)
			table.insert(rows, btn)
		end
		search:GetPropertyChangedSignal("Text"):Connect(function()
			local q = search.Text:lower()
			for _, btn in ipairs(rows) do btn.Visible = q == "" or btn.Text:lower():find(q, 1, true) ~= nil end
		end)
		head.MouseButton1Click:Connect(function()
			list.Visible = not list.Visible
			holder.Size = list.Visible and UDim2.new(1, 0, 0, 60) or UDim2.new(1, 0, 0, 44)
			holder.ClipsDescendants = not list.Visible
		end)
		return {
			get = function() return value end,
			set = function(v) value = v head.Text = ("%s  ·  %s"):format(text, v) end,
		}
	end

	function W:Button(parent, text, callback, colour)
		local theme = self:Theme()
		local btn = self:Make("TextButton", {
			Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = colour or theme.accent, Text = text,
			TextColor3 = theme.text, TextSize = 13, Font = Enum.Font.GothamBold, BorderSizePixel = 0,
		}, parent)
		self.Window:Corner(btn, 8)
		btn.MouseButton1Click:Connect(function() if callback then task.spawn(callback) end end)
		return btn
	end

	function W:Textbox(parent, text, default, callback)
		local theme = self:Theme()
		local row = self:Row(parent)
		self:Label(row, text)
		local box = self:Make("TextBox", {
			Size = UDim2.new(0, 120, 0, 30), Position = UDim2.new(1, -132, 0.5, -15),
			BackgroundColor3 = theme.bg, Text = default or "", TextColor3 = theme.text, TextSize = 12,
			Font = Enum.Font.Gotham, BorderSizePixel = 0, ClearTextOnFocus = false,
		}, row)
		self.Window:Corner(box, 6)
		box.FocusLost:Connect(function() if callback then task.spawn(callback, box.Text) end end)
		return box
	end

	function W:Divider(parent)
		return self:Make("Frame", { Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = self:Theme().stroke, BorderSizePixel = 0 }, parent)
	end

	function W:Start() self.State = true end
	function W:Stop() self.State = false end
	function W:Toggle() if self.State then self:Stop() else self:Start() end return self.State end
	return W
end)

-- ============ ui/tabs ============
Hub:Define("ui/tabs", function()
	local T = {}
	T._list, T._active = {}, nil

	function T:Build(window, names)
		self.Window = window
		local theme = window:Theme()
		local strip = window:Make("ScrollingFrame", {
			Name = "Strip", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
			ScrollBarThickness = 0, ScrollingDirection = Enum.ScrollingDirection.X,
			CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.X,
		}, window.Tabs)
		local layout = Instance.new("UIListLayout")
		layout.FillDirection, layout.Padding = Enum.FillDirection.Horizontal, UDim.new(0, 6)
		layout.VerticalAlignment, layout.Parent = Enum.VerticalAlignment.Center, strip
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft, pad.PaddingRight, pad.Parent = UDim.new(0, 12), UDim.new(0, 12), strip
		for _, name in ipairs(names) do
			local btn = window:Make("TextButton", {
				Name = name, Size = UDim2.fromOffset(96, 36), BackgroundColor3 = theme.panel, Text = name,
				TextColor3 = theme.muted, TextSize = 13, Font = Enum.Font.GothamSemibold, BorderSizePixel = 0,
			}, strip)
			window:Corner(btn, 8)
			btn.MouseButton1Click:Connect(function() self:Select(name) end)
			self._list[name] = { btn = btn, groups = {} }
		end
		self:Select(names[1])
		return strip
	end

	function T:Select(name)
		local entry = self._list[name] if not entry then return end
		local theme = self.Window:Theme()
		for other, row in pairs(self._list) do
			row.btn.BackgroundColor3 = other == name and theme.accent or theme.panel
			row.btn.TextColor3 = other == name and theme.text or theme.muted
			for _, group in ipairs(row.groups) do group.frame.Visible = other == name end
		end
		self._active = name
	end

	function T:Group(tab, title)
		local entry = self._list[tab] if not entry then return nil end
		local theme = self.Window:Theme()
		local frame = self.Window:Make("Frame", {
			Name = title, Size = UDim2.new(1, -24, 0, 44), BackgroundColor3 = theme.panel,
			BorderSizePixel = 0, Visible = false,
		}, self.Window.Body)
		self.Window:Corner(frame, 8)
		local head = self.Window:Make("TextButton", {
			Name = "Head", Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1,
			Text = "▾  " .. title, TextColor3 = theme.text, TextSize = 13,
			TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.GothamBold,
		}, frame)
		local inner = self.Window:Make("Frame", {
			Name = "Inner", Size = UDim2.new(1, -16, 0, 0), Position = UDim2.fromOffset(8, 44),
			BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.Y,
		}, frame)
		local layout = Instance.new("UIListLayout") layout.Padding = UDim.new(0, 6) layout.Parent = inner
		frame.AutomaticSize = Enum.AutomaticSize.Y
		head.MouseButton1Click:Connect(function()
			inner.Visible = not inner.Visible
			head.Text = (inner.Visible and "▾  " or "▸  ") .. title
		end)
		table.insert(entry.groups, { frame = frame, inner = inner })
		return inner
	end

	function T:Start() self.State = true end
	function T:Stop() self.State = false end
	function T:Toggle() if self.State then self:Stop() else self:Start() end return self.State end
	return T
end)

-- ============ ui/window ============
Hub:Define("ui/window", function()
	local W = {}
	local THEME = {
		bg = Color3.fromRGB(22, 24, 30), panel = Color3.fromRGB(30, 33, 41), stroke = Color3.fromRGB(52, 57, 70),
		text = Color3.fromRGB(238, 241, 247), muted = Color3.fromRGB(150, 158, 174),
		accent = Color3.fromRGB(96, 150, 255), ok = Color3.fromRGB(110, 220, 150),
		warn = Color3.fromRGB(255, 190, 80), error = Color3.fromRGB(255, 100, 110),
	}
	function W:Theme() return THEME end
	function W:Flag(k, d) return self.Hub:Flag("ui." .. k, d) end

	function W:Parent()
		local ok, cg = pcall(function() return CG end)
		if ok and cg then return cg end
		return LP:FindFirstChild("PlayerGui")
	end

	function W:Make(class, props, parent)
		local inst = Instance.new(class)
		for k, v in pairs(props or {}) do inst[k] = v end
		inst.Parent = parent
		return inst
	end

	function W:Corner(inst, r)
		local c = Instance.new("UICorner") c.CornerRadius = UDim.new(0, r or 8) c.Parent = inst
		return c
	end

	function W:Stroke(inst, col)
		local s = Instance.new("UIStroke") s.Color = col or THEME.stroke s.Thickness = 1 s.Parent = inst
		return s
	end

	function W:Build()
		if self._gui then return self._gui end
		local gui = self:Make("ScreenGui", {
			Name = "FischHub", ResetOnSpawn = false, IgnoreGuiInset = true,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		}, self:Parent())
		self._gui = gui
		local frame = self:Make("Frame", {
			Name = "Main", Size = UDim2.fromOffset(520, 400), Position = UDim2.fromOffset(120, 90),
			BackgroundColor3 = THEME.bg, BorderSizePixel = 0, Active = true, ClipsDescendants = true,
		}, gui)
		self:Corner(frame, 12) self:Stroke(frame)
		self.Frame = frame
		local head = self:Make("Frame", {
			Name = "Head", Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = THEME.panel,
			BorderSizePixel = 0, ClipsDescendants = true,
		}, frame)
		self:Corner(head, 12)
		self:Make("TextLabel", {
			Name = "Title", Size = UDim2.new(1, -60, 1, 0), Position = UDim2.fromOffset(14, 0),
			BackgroundTransparency = 1, Text = ("Fisch — %s"):format(self.Hub.Name), TextColor3 = THEME.text,
			Font = Enum.Font.GothamBold, TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left,
		}, head)
		local close = self:Make("TextButton", {
			Name = "Close", Size = UDim2.fromOffset(44, 44), Position = UDim2.new(1, -44, 0, 0),
			BackgroundColor3 = THEME.error, Text = "×", TextColor3 = THEME.text, TextSize = 20,
			Font = Enum.Font.GothamBold, BorderSizePixel = 0,
		}, head)
		close.MouseButton1Click:Connect(function() self:Toggle() end)
		self.Tabs = self:Make("Frame", {
			Name = "Tabs", Size = UDim2.new(1, 0, 0, 48), Position = UDim2.fromOffset(0, 44),
			BackgroundColor3 = THEME.bg, BorderSizePixel = 0,
		}, frame)
		self.Body = self:Make("ScrollingFrame", {
			Name = "Body", Size = UDim2.new(1, 0, 1, -92), Position = UDim2.fromOffset(0, 92),
			BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4,
			CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		}, frame)
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 12), UDim.new(0, 12) pad.Parent = self.Body
		self:MakeDrag(head)
		self:MakeKeys()
		self:MakePill()
		self:Restore()
		return gui
	end

	function W:MakeDrag(head)
		local dragging, origin, start = false, nil, nil
		head.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				dragging, origin, start = true, input.Position, self.Frame.Position
			end
		end)
		UIS.InputChanged:Connect(function(input)
			if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
				local d = input.Position - origin
				self.Frame.Position = UDim2.fromOffset(start.X.Offset + d.X, start.Y.Offset + d.Y)
			end
		end)
		UIS.InputEnded:Connect(function(input)
			if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
				dragging = false
				self.Hub.Config:Set("ui.pos", { x = self.Frame.Position.X.Offset, y = self.Frame.Position.Y.Offset })
			end
		end)
	end

	function W:MakeKeys()
		self.Hub:On(UIS.InputBegan, function(input, processed)
			if processed then return end
			if input.KeyCode == Enum.KeyCode.RightShift then self:Toggle() end
		end)
	end

	function W:MakePill()
		if not self.Hub.Mobile then return end
		local pill = self:Make("TextButton", {
			Name = "Pill", Size = UDim2.fromOffset(56, 56), Position = UDim2.new(1, -76, 1, -120),
			BackgroundColor3 = THEME.accent, Text = "F", TextColor3 = THEME.text, TextSize = 20,
			Font = Enum.Font.GothamBold, BorderSizePixel = 0, Visible = false,
		}, self._gui)
		self:Corner(pill, 28)
		self.Pill = pill
		pill.MouseButton1Click:Connect(function() self:Toggle() end)
	end

	function W:Restore()
		local pos = self.Hub.Config:Get("ui.pos")
		if type(pos) == "table" and pos.x and pos.y then self.Frame.Position = UDim2.fromOffset(pos.x, pos.y) end
	end

	function W:Show(on)
		if not self._gui then return end
		self._gui.Enabled = on
		if self.Pill then self.Pill.Visible = not on end
		self.State = on
	end

	function W:Toggle() self:Show(not self.State) end
	function W:Start() self:Build() self:Show(true) end
	function W:Stop() self:Show(false) end

	function W:Destroy()
		if self._gui then pcall(function() self._gui:Destroy() end) self._gui = nil end
		self.State = false
	end

	return W
end)

-- ============ core/config ============
Hub:Define("core/config", function()
	local C = {}
	C.Dir, C.File = "FischHub", "FischHub/profiles.json"
	C.Profiles, C.Active, C.Last, C.Def = {}, {}, nil, {}
	local fs = type(writefile) == "function" and type(isfile) == "function"

	function C:Default(k, v)
		self.Def[k] = v
		if self.Active[k] == nil then self.Active[k] = v end
	end

	function C:Flag(k, d)
		if self.Def[k] == nil then self.Def[k] = d end
		if self.Active[k] == nil then self.Active[k] = self.Def[k] end
		return self.Active[k]
	end

	function C:Set(k, v)
		self.Active[k] = v
		if self.Hub then self.Hub.Flags[k] = v end
	end

	function C:Get(k)
		if self.Active[k] ~= nil then return self.Active[k] end
		return self.Def[k]
	end

	function C:Flush()
		if not fs then return false end
		pcall(function() if type(makefolder) == "function" then makefolder(self.Dir) end end)
		local ok, blob = pcall(function()
			return HS:JSONEncode({ version = 2, last = self.Last, profiles = self.Profiles })
		end)
		if not ok then return false end
		return (pcall(function() writefile(self.File, blob) end))
	end

	function C:Load()
		if not fs then return false end
		local exists = false
		pcall(function() exists = isfile(self.File) end)
		if not exists then return false end
		local ok, raw = pcall(function() return readfile(self.File) end)
		if not ok or type(raw) ~= "string" then return false end
		local good, dec = pcall(function() return HS:JSONDecode(raw) end)
		if not good or type(dec) ~= "table" then return false end
		if type(dec.profiles) == "table" then self.Profiles = dec.profiles end
		if type(dec.last) == "string" then self.Last = dec.last end
		return true
	end

	function C:LoadProfile(name)
		name = name or "default"
		if type(self.Profiles[name]) ~= "table" then self.Profiles[name] = {} end
		local merged = {}
		for k, v in pairs(self.Def) do merged[k] = v end
		for k, v in pairs(self.Profiles[name]) do merged[k] = v end
		self.Active, self.Last = merged, name
		return merged
	end

	function C:SaveProfile(name)
		name = name or self.Last or "default"
		self.Profiles[name] = table.clone(self.Active)
		self.Last = name
		return self:Flush()
	end

	function C:DeleteProfile(name)
		if not self.Profiles[name] then return false end
		self.Profiles[name] = nil
		if self.Last == name then self.Last = "default" end
		return self:Flush()
	end

	function C:List()
		local out = {}
		for k in pairs(self.Profiles) do table.insert(out, k) end
		table.sort(out)
		return out
	end

	function C:Start()
		if self.State then return end
		self.State = true
		self:Default("ui.pos", nil) self:Default("ui.scale", 1) self:Default("af.enabled", false)
		self:Default("solver.mode", "Legit") self:Default("esp.cap", 300) self:Default("tp.lerp", false)
		self:Default("wh.url", "")
		self:Load()
		if not self.Active.ui then self:LoadProfile(self.Last or "default") end
	end

	function C:Stop() self:Flush() self.State = false end
	function C:Toggle() if self.State then self:Stop() else self:Start() end return self.State end
	return C
end)

-- ============ core/remote ============
Hub:Define("core/remote", function()
	local R = {}
	R.Res, R.Miss, R.Deg, R.Attempts = {}, {}, {}, 3
	local PAT = {
		cast = { "^CastRod$", "^Cast$", "CastRod", "Cast" },
		shake = { "^ShakeRod$", "^Shake$", "Shake" },
		reel = { "^ReelIn$", "^Reel$", "^FinishCatch$", "Reel" },
		sell = { "^SellFish$", "^Sell$", "^SellAll$", "Sell" },
		repair = { "^RepairRod$", "^Repair$", "^FixRod$", "Repair" },
		buy = { "^BuyItem$", "^Purchase$", "^Buy$", "Buy" },
		equipBait = { "^EquipBait$", "^UseBait$", "EquipBait" },
		equipRod = { "^EquipRod$", "^SelectRod$", "EquipRod" },
		bite = { "^Bite$", "^OnBite$", "Bite" },
		claim = { "^ClaimReward$", "^Claim$", "Claim" },
		shopOpen = { "^OpenShop$", "^ShopOpen$", "OpenShop" },
	}
	local function walk(root, out, depth)
		if depth > 4 then return end
		for _, child in ipairs(root:GetChildren()) do
			if child:IsA("RemoteEvent") or child:IsA("RemoteFunction") then table.insert(out, child) end
			walk(child, out, depth + 1)
		end
	end
	function R:Pool()
		local found = {}
		local ok = pcall(walk, game:GetService("ReplicatedStorage"), found, 0)
		if not ok then found = {} end
		return found
	end
	function R:Resolve(key)
		local cached = self.Res[key]
		if cached and cached.Parent then return cached end
		self.Res[key] = nil
		local pats = PAT[key] if not pats then return nil end
		local pool = self:Pool()
		for _, pat in ipairs(pats) do
			for _, obj in ipairs(pool) do
				local ok, hit = pcall(string.match, obj.Name, pat)
				if ok and hit then self.Res[key] = obj return obj end
			end
		end
		self.Miss[key] = (self.Miss[key] or 0) + 1
		if self.Miss[key] == 1 then self:Degrade(key) end
		return nil
	end
	function R:Degrade(key)
		if self.Deg[key] then return end
		self.Deg[key] = true
		self.Hub:Warn("remote missing", key)
		local n = self.Hub.Mods["util/notify"]
		if n and n.Push then pcall(n.Push, n, "Remote unavailable: " .. key, "warn") end
	end
	function R:IsDegraded(key) return self.Deg[key] == true end
	local function backoff(n) task.wait(math.min(0.05 * 2 ^ (n - 1), 0.4)) end
	function R:Fire(key, ...)
		local args = table.pack(...)
		for i = 1, self.Attempts do
			local r = self:Resolve(key)
			if not r then return false end
			local ok, err = pcall(function() r:FireServer(table.unpack(args, 1, args.n)) end)
			if ok then return true end
			if i < self.Attempts then backoff(i) else self.Hub:Warn("fire", key, tostring(err)) end
		end
		return false
	end
	function R:Invoke(key, ...)
		local args = table.pack(...)
		for i = 1, self.Attempts do
			local r = self:Resolve(key)
			if not r then return nil end
			local ok, res = pcall(function() return r:InvokeServer(table.unpack(args, 1, args.n)) end)
			if ok then return res end
			if i < self.Attempts then backoff(i) end
		end
		return nil
	end
	function R:On(key, handler)
		local r = self:Resolve(key) if not r then return nil end
		local conn
		local ok = pcall(function() conn = r.OnClientEvent:Connect(handler) end)
		if ok and conn then return self.Hub:Track(conn) end
		return nil
	end
	function R:Start()
		if self.State then return end
		self.State = true
		for key in pairs(PAT) do self:Resolve(key) end
	end
	function R:Stop() self.State = false table.clear(self.Res) table.clear(self.Miss) end
	function R:Toggle() if self.State then self:Stop() else self:Start() end return self.State end
	return R
end)

-- ============ core/character ============
Hub:Define("core/character", function()
	local C = {}
	C.Snap, C.Reapply = nil, {}
	local PROPS = { "WalkSpeed", "JumpPower", "JumpHeight", "HipHeight" }
	function C:Humanoid()
		local m = LP.Character if not m then return nil end
		return m:FindFirstChildOfClass("Humanoid")
	end
	function C:Root()
		local m = LP.Character if not m then return nil end
		return m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart
	end
	function C:Alive()
		local h = self:Humanoid()
		return h ~= nil and h.Health > 0
	end
	function C:Take()
		if self.Snap then return end
		local h = self:Humanoid() if not h then return end
		local snap = {}
		for _, prop in ipairs(PROPS) do
			local ok, v = pcall(function() return h[prop] end)
			if ok then snap[prop] = v end
		end
		local ok, g = pcall(function() return workspace.Gravity end)
		if ok then snap.Gravity = g end
		self.Snap = snap
	end
	function C:RestoreAll()
		local snap = self.Snap if not snap then return end
		local h = self:Humanoid()
		if h then
			for _, prop in ipairs(PROPS) do
				if snap[prop] ~= nil then pcall(function() h[prop] = snap[prop] end) end
			end
		end
		if snap.Gravity ~= nil then pcall(function() workspace.Gravity = snap.Gravity end) end
		self.Snap = nil
	end
	function C:Set(prop, value)
		self:Take()
		local h = self:Humanoid() if not h then return false end
		return (pcall(function() h[prop] = value end))
	end
	function C:Rod()
		local m = LP.Character if not m then return nil end
		for _, tool in ipairs(m:GetChildren()) do
			if tool:IsA("Tool") then
				local tag = tool:GetAttribute("ItemType") or tool:GetAttribute("Type")
				if tag == "Rod" or tool:GetAttribute("IsRod") then return tool end
			end
		end
		return nil
	end
	function C:RodDurability()
		local rod = self:Rod() if not rod then return nil end
		return rod:GetAttribute("Durability") or rod:GetAttribute("DurabilityLeft")
	end
	function C:BaitTool()
		local m = LP.Character if not m then return nil end
		for _, tool in ipairs(m:GetChildren()) do
			if tool:IsA("Tool") then
				local tag = tool:GetAttribute("ItemType") or tool:GetAttribute("Type")
				if tag == "Bait" or tool:GetAttribute("IsBait") then return tool end
			end
		end
		return nil
	end
	function C:BaitCount()
		local t = self:BaitTool() if not t then return 0 end
		return tonumber(t:GetAttribute("Count") or t:GetAttribute("Amount")) or 0
	end
	function C:HasBait() return self:BaitCount() > 0 end
	function C:Bobber()
		for _, child in ipairs(workspace:GetChildren()) do
			if child.Name:lower():find("bobber") and tostring(child:GetAttribute("Owner")) == LP.Name then return child end
		end
		local ok, alt = pcall(function() return workspace:FindFirstChild(LP.Name .. "Bobber") end)
		if ok then return alt end
		return nil
	end
	function C:BobberClear()
		local b = self:Bobber() if not b or not b:IsA("BasePart") then return true end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { LP.Character, b }
		return workspace:Raycast(b.Position + Vector3.new(0, 4, 0), Vector3.new(0, -8, 0), params) == nil
	end
	function C:OnReapply(fn) table.insert(self.Reapply, fn) end
	function C:ReapplyAll() for _, fn in ipairs(self.Reapply) do pcall(fn) end end
	function C:Start()
		if self.State then return end
		self.State = true
		self.Hub:On(LP.CharacterAdded, function()
			task.wait(0.6) self.Snap = nil self:ReapplyAll()
		end)
	end
	function C:Stop() self.State = false self:RestoreAll() table.clear(self.Reapply) end
	function C:Toggle() if self.State then self:Stop() else self:Start() end return self.State end
	return C
end)

-- ============ core/math ============
Hub:Define("core/math", function()
	local M = {}
	function M.Clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
	function M.Lerp(a, b, t) return a + (b - a) * M.Clamp(t, 0, 1) end
	function M.Approach(cur, tgt, rate, dt) return cur + (tgt - cur) * (1 - math.exp(-rate * dt)) end
	function M.Rand(lo, hi) return lo + math.random() * (hi - lo) end
	function M.Jitter(base, spread) return M.Rand(base - spread * 0.5, base + spread * 0.5) / 1000 end
	M.Rarity = {
		"Trash", "Common", "Uncommon", "Unusual", "Rare", "Legendary", "Mythical", "Exotic",
		"Secret", "Relic", "Fragment", "Gemstone", "Extinct", "Limited", "Apex", "Divine Secret", "Special",
	}
	M.Color = {
		Trash = Color3.fromRGB(150, 150, 150), Common = Color3.fromRGB(235, 235, 235),
		Uncommon = Color3.fromRGB(120, 220, 120), Unusual = Color3.fromRGB(110, 190, 255),
		Rare = Color3.fromRGB(90, 130, 255), Legendary = Color3.fromRGB(255, 190, 60),
		Mythical = Color3.fromRGB(200, 90, 255), Exotic = Color3.fromRGB(255, 110, 200),
		Secret = Color3.fromRGB(255, 60, 90), Relic = Color3.fromRGB(255, 225, 130),
		Fragment = Color3.fromRGB(170, 200, 230), Gemstone = Color3.fromRGB(90, 240, 210),
		Extinct = Color3.fromRGB(190, 90, 60), Limited = Color3.fromRGB(255, 140, 40),
		Apex = Color3.fromRGB(255, 90, 30), ["Divine Secret"] = Color3.fromRGB(255, 250, 180),
		Special = Color3.fromRGB(120, 255, 255),
	}
	function M.Ordinal(r)
		for i, name in ipairs(M.Rarity) do if name == r then return i end end
		return 0
	end
	function M.AtLeast(r, floor) return M.Ordinal(r) >= M.Ordinal(floor) end
	M.Grades = {
		{ n = "PERFECT", lo = 0.47, hi = 0.53, mult = 2.0 },
		{ n = "Amazing", lo = 0.42, hi = 0.58, mult = 1.6 },
		{ n = "Great", lo = 0.36, hi = 0.64, mult = 1.35 },
		{ n = "Good", lo = 0.28, hi = 0.72, mult = 1.15 },
		{ n = "Fine", lo = 0.18, hi = 0.82, mult = 1.0 },
		{ n = "Meh", lo = 0.0, hi = 1.0, mult = 0.85 },
	}
	function M.Grade(p)
		p = M.Clamp(p, 0, 1)
		for _, b in ipairs(M.Grades) do if p >= b.lo and p <= b.hi then return b.n, b.mult end end
		return "Meh", 0.85
	end
	function M.IsPerfect(p) p = M.Clamp(p, 0, 1) return p >= 0.47 and p <= 0.53 end
	-- T(p,t) = 1.2 + 6.8 * (1 + p/100) * (1 + t/100)
	function M.Tension(p, t) return 1.2 + 6.8 * (1 + (p or 0) / 100) * (1 + (t or 0) / 100) end
	function M.Damp(res, base) return base * (1 - M.Clamp(res or 0, 0, 100) / 100 * 0.85) end
	function M.Predict(samples, frames, dt)
		local n = #samples
		if n < 2 then return samples[n] or 0 end
		local v = (samples[n] - samples[n - 1]) / math.max(dt, 1 / 240)
		return samples[n] + v * dt * (frames or 2)
	end
	function M.Snap(progress, target) return math.abs(progress - target) <= 0.03 end
	function M:Start() self.State = true math.randomseed(os.clock() * 1e5) end
	function M:Stop() self.State = false end
	function M:Toggle() if self.State then self:Stop() else self:Start() end return self.State end
	return M
end)

-- ============ modules/autofish ============
Hub:Define("modules/autofish", function()
	local A = {}
	A._phase, A._pos, A._dir, A._caught, A._skipped = "idle", 0, 1, 0, 0
	local AMIN, AMAX, SWEEP = 0.12, 0.35, 0.85
	local function now() return os.clock() end
	function A:Flag(k, d) return self.Hub:Flag("af." .. k, d) end
	function A:Notify(t, tier)
		local n = self.Hub.Mods["util/notify"]
		if n and n.Push then pcall(n.Push, n, t, tier or "info") end
	end
	function A:RodOk()
		if not self.Hub.Char:Rod() then self._why = "no rod" return false end
		local d = self.Hub.Char:RodDurability()
		if d and d <= self:Flag("minDurability", 15) then self._why = "durability" return false end
		return true
	end
	function A:BaitOk()
		if not self:Flag("requireBait", true) then return true end
		if not self.Hub.Char:HasBait() then self._why = "no bait" return false end
		return true
	end
	function A:BagOk()
		if not self:Flag("stopBagFull", true) then return true end
		local inv = LP:FindFirstChild("Inventory") or LP:FindFirstChild("Backpack")
		if not inv then return true end
		local cap = inv:GetAttribute("Capacity") or inv:GetAttribute("MaxSlots")
		local used = inv:GetAttribute("Used") or #inv:GetChildren()
		if cap and used and used >= cap then self._why = "bag full" return false end
		return true
	end
	function A:WeightOk()
		if not self:Flag("stopWeightLimit", true) then return true end
		local st = LP:FindFirstChild("Stats") or LP:FindFirstChild("PlayerStats")
		if not st then return true end
		local cur = st:GetAttribute("Weight") or st:GetAttribute("CurrentWeight")
		local cap = st:GetAttribute("MaxWeight") or st:GetAttribute("WeightCap")
		if cur and cap and cur >= cap * 0.98 then self._why = "weight" return false end
		return true
	end
	function A:Gates()
		if not self.Hub.Char:Alive() then self._why = "dead" return false end
		return self:RodOk() and self:BaitOk() and self:BagOk() and self:WeightOk()
	end
	function A:Sample(dt)
		local gui = LP:FindFirstChild("PlayerGui")
		local bar = gui and gui:FindFirstChild("CastBar", true)
		if bar then
			local fill = bar:FindFirstChild("Fill", true) or bar:FindFirstChild("Bar", true)
			if fill and fill:IsA("GuiObject") and fill.Parent and fill.Parent.AbsoluteSize.X > 0 then
				return math.clamp(fill.AbsolutePosition.X / fill.Parent.AbsoluteSize.X, 0, 1)
			end
		end
		self._pos += self._dir * dt / SWEEP
		if self._pos >= 1 then self._pos = 1 self._dir = -1
		elseif self._pos <= 0 then self._pos = 0 self._dir = 1 end
		return self._pos
	end
	function A:Cast()
		if self.Hub.Remote:IsDegraded("cast") then return end
		if not self.Hub.Char:BobberClear() then return end
		self._pos, self._dir, self._phase = 0, 1, "casting"
		self.Hub.Remote:Fire("cast")
	end
	function A:Grade()
		local perfectOnly = self:Flag("perfectOnly", false)
		local deadline, last = now() + 2, now()
		while self._rec.alive and self._phase == "casting" do
			local dt = math.min(now() - last, 1 / 20) last = now()
			local p = self:Sample(dt)
			if perfectOnly then
				if self.Hub.Math.IsPerfect(p) then self.Hub.Remote:Fire("cast") self._phase = "shaking" return end
			else
				local g = self.Hub.Math.Grade(p)
				if g ~= "Meh" and p > 0.3 then self.Hub.Remote:Fire("cast") self._phase = "shaking" return end
			end
			if now() > deadline then self.Hub.Remote:Fire("cast") self._phase = "shaking" return end
			RS.Heartbeat:Wait()
		end
	end
	function A:Shake()
		if self:Flag("disableShake", false) then return end
		local rod = self.Hub.Char:Rod()
		local lure = rod and (rod:GetAttribute("LureSpeed") or rod:GetAttribute("Lure")) or 0
		local interval = math.max(1 - math.clamp(lure, 0, 100) / 100, 0.15)
		local deadline = now() + interval
		while self._rec.alive and self._phase == "shaking" and now() < deadline do
			self.Hub.Remote:Fire("shake") RS.Heartbeat:Wait()
		end
		self._phase = "awaiting"
	end
	function A:Bitten()
		local b = self.Hub.Char:Bobber() if not b then return false end
		if b:GetAttribute("Bite") or b:GetAttribute("Biting") then return true end
		local m = b:FindFirstChild("Exclamation") or b:FindFirstChild("Alert")
		return m ~= nil and m:IsA("GuiObject") and m.Visible
	end
	function A:Await()
		local deadline = now() + self:Flag("biteTimeout", 18)
		while self._rec.alive and self._phase == "awaiting" do
			if self:Bitten() then self._phase = "reeling" return end
			if now() > deadline then self.Hub.Remote:Fire("cast") self._phase = "idle" return end
			RS.Heartbeat:Wait()
		end
	end
	function A:Allowed(r)
		if not r then return true end
		return self.Hub.Math.AtLeast(r, self:Flag("minRarity", "Trash"))
	end
	function A:Reel()
		local R = self.Hub.Remote
		R:Fire("reel")
		if self:Flag("instantReel", true) then R:Fire("reel", 100) end
		local s = self.Hub.Mods["modules/minigame"]
		if s and s.State and s.Attach then pcall(s.Attach, s) end
		local until_ = now() + 3.5
		while self._rec.alive and self._phase == "reeling" and now() < until_ do
			if not self.Hub.Char:Alive() then break end
			RS.Heartbeat:Wait()
		end
		local b = self.Hub.Char:Bobber()
		local name = b and (b:GetAttribute("FishName") or b:GetAttribute("Caught"))
		local rarity = b and b:GetAttribute("Rarity")
		if name and not self:Allowed(rarity) then
			self._skipped += 1
			if self:Flag("discardJunk", true) then R:Fire("sell", name) end
		elseif name then
			self._caught += 1
			local wh = self.Hub.Mods["modules/webhook"]
			if wh and wh.State and wh.Enqueue then
				pcall(wh.Enqueue, wh, { name = name, rarity = rarity, weight = 0, zone = game.PlaceId, stamp = os.time() })
			end
		end
		self._phase = "idle"
	end
	function A:Step(dt)
		if not self.State or not self._rec.alive then return end
		if not self:Gates() then
			if self:Flag("stopOnFail", false) then self:Stop() self:Notify("stopped: " .. tostring(self._why), "warn") end
			self._phase = "idle" return
		end
		local p = self._phase
		if p == "idle" then task.wait(math.random() * (AMAX - AMIN) + AMIN) self:Cast()
		elseif p == "casting" then self:Grade()
		elseif p == "shaking" then self:Shake()
		elseif p == "awaiting" then self:Await()
		elseif p == "reeling" then self:Reel() end
	end
	function A:Start()
		if self.State then return end
		if self.Hub.Remote:IsDegraded("cast") then self:Notify("cast remote missing", "error") return end
		self.State, self._why, self._phase = true, nil, "idle"
		self._rec = self.Hub:Spawn(function()
			local last = now()
			while self._rec and self._rec.alive do
				local dt = math.min(now() - last, 1 / 20) last = now()
				local ok, err = pcall(self.Step, self, dt)
				if not ok then self.Hub:Warn("af", tostring(err)) self._phase = "idle" end
				RS.Heartbeat:Wait()
			end
		end)
		self:Notify("auto fish on", "ok")
	end
	function A:Stop()
		if not self.State then return end
		self.State = false
		if self._rec then self.Hub:Kill(self._rec) self._rec = nil end
		self._phase = "idle" self:Notify("auto fish off", "info")
	end
	function A:Toggle() if self.State then self:Stop() else self:Start() end return self.State end
	return A
end)

-- ============ modules/minigame ============
Hub:Define("modules/minigame", function()
	local S = {}
	S._mode, S._streak, S._samples = "Legit", 0, {}
	local BAR, LOCK, UNLOCK = 0.30, 1.2, 0.20
	local function now() return os.clock() end
	function S:Notify(t, tier)
		local n = self.Hub.Mods["util/notify"]
		if n and n.Push then pcall(n.Push, n, t, tier or "info") end
	end
	function S:SetMode(m) self._mode = m end
	function S:Mode() return self._mode end
	function S:Streak() return self._streak end
	function S:Bar()
		local g = LP:FindFirstChild("PlayerGui") if not g then return nil end
		local f
		pcall(function() f = g:FindFirstChild("MinigameBar", true) or g:FindFirstChild("Bar", true) end)
		return f
	end
	function S:Track() local b = self:Bar() return b and b.Parent end
	function S:Fish()
		local t = self:Track() if not t then return nil end
		return t:FindFirstChild("Fish", true) or t:FindFirstChild("Target", true)
	end
	function S:Progress()
		local t = self:Track() if not t then return nil end
		local v = t:GetAttribute("Progress") or t:GetAttribute("CatchProgress")
		return v and math.clamp(v, 0, 1) or nil
	end
	function S:Resilience()
		local t = self:Track()
		local v = t and t:GetAttribute("Resilience")
		if v == nil then
			local rod = self.Hub.Char:Rod()
			v = rod and rod:GetAttribute("Resilience")
		end
		return tonumber(v) or 0
	end
	function S:Tension()
		local t = self:Track()
		return tonumber(t and t:GetAttribute("ProgressSpeed")) or 0, tonumber(t and t:GetAttribute("Tension")) or 0
	end
	function S:Norm(part)
		local t = self:Track() if not t or not part then return nil end
		return math.clamp((part.AbsolutePosition.X - t.AbsolutePosition.X) / math.max(t.AbsoluteSize.X, 1), 0, 1)
	end
	function S:Centre()
		local b = self:Bar() if not b then return nil end
		local o = self:Norm(b) if not o then return nil end
		local control = tonumber(b:GetAttribute("Control")) or 0
		return o + BAR * 0.5, BAR + control / 100 * BAR
	end
	function S:Move(target)
		local t = self:Track() if not t then return end
		pcall(function()
			VIM:SendMouseMoveEvent(t.AbsolutePosition + Vector2.new(target * t.AbsoluteSize.X, t.AbsoluteSize.Y * 0.5), true)
		end)
	end
	function S:Snap(target, bail)
		self:Move(target)
		self._lastSnap = now()
		if bail then self._streak = 0 end
	end
	function S:Attach() self._samples = {} self._lastSnap = now() self._pending = nil end
	function S:Step(dt)
		if not self.State or not self._rec.alive then return end
		local track = self:Track()
		if not track or not track.Visible then return end
		local fish = self:Fish()
		local pos = fish and self:Norm(fish) if not pos then return end
		local centre = self:Centre() if not centre then return end
		table.insert(self._samples, pos)
		if #self._samples > 3 then table.remove(self._samples, 1) end
		local predicted = self.Hub.Math.Predict(self._samples, 3, dt)
		local rate = self.Hub.Math.Damp(self:Resilience(), 14)
		local target = self.Hub.Math.Approach(centre, predicted, rate, dt)
		local progress = self:Progress() or 0
		local _, tension = self:Tension()
		if now() - (self._lastSnap or 0) < LOCK and progress < UNLOCK then return end
		local snapping = self.Hub.Math.Snap(progress, target)
		if self._mode == "Blatant" then self:Snap(target) return end
		local reaction
		if self._mode == "Adaptive" then
			reaction = self._streak >= 8 and 0 or math.random() * 0.09 + 0.09
		else
			reaction = math.random() * 0.09 + 0.09
		end
		if tension > 85 and self._streak >= 10 and not snapping then self:Snap(target, true) return end
		if reaction > 0 then
			if not self._pending or now() - self._pending > reaction then self._pending = now() self:Move(target) end
		else
			self:Move(target)
		end
	end
	function S:OnCatch()
		local b = self:Bar()
		if b and b:GetAttribute("Perfect") then
			self._streak += 1
			if self._streak >= 10 then self:Notify(("perfect streak %d"):format(self._streak), "ok") end
		else
			self._streak = 0
		end
	end
	function S:Start()
		if self.State then return end
		self.State = true self:Attach()
		self._rec = self.Hub:Spawn(function()
			local last = now()
			while self._rec and self._rec.alive do
				local dt = math.min(now() - last, 1 / 20) last = now()
				local ok, err = pcall(self.Step, self, dt)
				if not ok then self.Hub:Warn("solver", tostring(err)) end
				RS.Heartbeat:Wait()
			end
		end)
	end
	function S:Stop()
		if not self.State then return end
		self.State = false
		if self._rec then self.Hub:Kill(self._rec) self._rec = nil end
		table.clear(self._samples)
	end
	function S:Toggle() if self.State then self:Stop() else self:Start() end return self.State end
	return S
end)

-- ============ modules/sell ============
Hub:Define("modules/sell", function()
	local S = {}
	S._sold, S._kept = 0, 0
	function S:Flag(k, d) return self.Hub:Flag("sell." .. k, d) end
	function S:Notify(t, tier)
		local n = self.Hub.Mods["util/notify"]
		if n and n.Push then pcall(n.Push, n, t, tier or "info") end
	end
	function S:Whitelist()
		local set = {}
		for name in string.gmatch(self:Flag("whitelist", "Kittyfish,Candy Cane,Ancient Serpent"), "[^,]+") do
			local t = string.match(name, "^%s*(.-)%s*$")
			if t and #t > 0 then set[t:lower()] = true end
		end
		return set
	end
	function S:Keep(f)
		if not f then return true end
		if self:Whitelist()[f.name:lower()] then return true end
		if f.rarity and not self.Hub.Math.AtLeast(f.rarity, self:Flag("minRarity", "Legendary")) then return true end
		local per = self:Flag("minPerKg", 0)
		if per > 0 and f.value and f.weight and f.weight > 0 and f.value / f.weight < per then return true end
		return false
	end
	function S:Merchant()
		local root = self.Hub.Char:Root() if not root then return nil end
		local best, bestD
		for _, obj in ipairs(workspace:GetDescendants()) do
			if obj:IsA("Model") and (obj:GetAttribute("Merchant") or obj.Name == "Merchant" or obj.Name == "FishMerchant") then
				local part = obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart")
				if part then
					local d = (part.Position - root.Position).Magnitude
					if not bestD or d < bestD then best, bestD = obj, d end
				end
			end
		end
		return best
	end
	function S:Bag()
		local out = {}
		local inv = LP:FindFirstChild("Inventory") or LP:FindFirstChild("Backpack")
		if not inv then return out end
		for _, item in ipairs(inv:GetChildren()) do
			local name = item:GetAttribute("FishName") or item.Name
			if name then
				table.insert(out, {
					ref = item, name = name, rarity = item:GetAttribute("Rarity"),
					value = tonumber(item:GetAttribute("Value")), weight = tonumber(item:GetAttribute("Weight")),
					dup = item:GetAttribute("Duplicate") == true,
				})
			end
		end
		return out
	end
	function S:RunOnce()
		local todo = {}
		for _, f in ipairs(self:Bag()) do
			if self:Keep(f) then
				self._kept += 1
			elseif self:Flag("duplicatesOnly", false) and not f.dup then
				self._kept += 1
			else
				table.insert(todo, f)
			end
		end
		if #todo == 0 then return end
		if self:Flag("dryRun", false) then
			for _, f in ipairs(todo) do self:Notify(("dry: %s"):format(f.name), "info") end
			return
		end
		if not self:Merchant() then self:Notify("no merchant", "warn") return end
		for _, f in ipairs(todo) do
			self.Hub.Remote:Fire("sell", f.ref) self._sold += 1
			task.wait(math.random() * 0.08 + 0.06)
		end
	end
	function S:Start()
		if self.State then return end
		if self.Hub.Remote:IsDegraded("sell") then self:Notify("sell remote missing", "error") return end
		self.State = true
		self._rec = self.Hub:Spawn(function()
			while self._rec and self._rec.alive do
				pcall(self.RunOnce, self)
				local deadline = os.clock() + self:Flag("interval", 12)
				while self._rec and self._rec.alive and os.clock() < deadline do RS.Heartbeat:Wait() end
			end
		end)
		self:Notify("auto sell on", "ok")
	end
	function S:Stop()
		if not self.State then return end
		self.State = false
		if self._rec then self.Hub:Kill(self._rec) self._rec = nil end
	end
	function S:Toggle() if self.State then self:Stop() else self:Start() end return self.State end
	return S
end)

-- ============ modules/teleport ============
Hub:Define("modules/teleport", function()
	local T = {}
	T.Regions = {
		Moosewood = { anchor = Vector3.new(345, 12, 322), points = {
			{ name = "Dock", pos = Vector3.new(352, 8, 318) }, { name = "Merchant", pos = Vector3.new(318, 10, 344) } } },
		["Roslit Bay"] = { anchor = Vector3.new(-1450, 30, 780), points = {
			{ name = "Pier", pos = Vector3.new(-1442, 26, 802) }, { name = "Merchant", pos = Vector3.new(-1470, 28, 766) } } },
		["Roslit Volcano"] = { anchor = Vector3.new(-1600, 120, 620), points = {
			{ name = "Rim", pos = Vector3.new(-1594, 132, 634) }, { name = "Vent", pos = Vector3.new(-1612, 96, 604) } } },
		["Snowcap Island"] = { anchor = Vector3.new(2600, 60, -1200), points = {
			{ name = "Peak", pos = Vector3.new(2588, 74, -1188) }, { name = "Shore", pos = Vector3.new(2640, 14, -1240) } } },
		Sunstone = { anchor = Vector3.new(1800, 20, 3400), points = {
			{ name = "Beach", pos = Vector3.new(1794, 12, 3392) }, { name = "Ruins", pos = Vector3.new(1840, 26, 3450) } } },
		Terrapin = { anchor = Vector3.new(-3200, 18, -800), points = {
			{ name = "Shell", pos = Vector3.new(-3188, 22, -786) }, { name = "Spring", pos = Vector3.new(-3240, 10, -840) } } },
		["Ancient Isle"] = { anchor = Vector3.new(4600, 40, 2100), points = {
			{ name = "Archives", pos = Vector3.new(4612, 44, 2088) }, { name = "Anvil", pos = Vector3.new(4590, 42, 2130) } } },
		["Forsaken Shores"] = { anchor = Vector3.new(-900, 14, -2600), points = {
			{ name = "Dock", pos = Vector3.new(-888, 10, -2588) }, { name = "Merchant", pos = Vector3.new(-930, 12, -2640) } } },
		Mushgrove = { anchor = Vector3.new(1200, 26, -3000), points = {
			{ name = "Grove", pos = Vector3.new(1190, 30, -2988) }, { name = "Spores", pos = Vector3.new(1240, 18, -3040) } } },
		["Toxic Grove"] = { anchor = Vector3.new(2400, 34, -3600), points = {
			{ name = "Basin", pos = Vector3.new(2388, 26, -3588) }, { name = "Merchant", pos = Vector3.new(2430, 36, -3640) } } },
		["Desolate Deep"] = { anchor = Vector3.new(0, -320, 5200), points = {
			{ name = "Shelf", pos = Vector3.new(12, -310, 5188) }, { name = "Trench", pos = Vector3.new(-40, -420, 5240) } } },
		["The Depths"] = { anchor = Vector3.new(0, -780, 6400), points = {
			{ name = "Gate", pos = Vector3.new(10, -770, 6388) }, { name = "Maw", pos = Vector3.new(-30, -860, 6440) } } },
		["Brine Pool"] = { anchor = Vector3.new(600, -640, 5600), points = {
			{ name = "Surface", pos = Vector3.new(592, -630, 5592) }, { name = "Floor", pos = Vector3.new(640, -720, 5640) } } },
		Atlantis = { anchor = Vector3.new(-2200, -520, 4900), points = {
			{ name = "Plaza", pos = Vector3.new(-2188, -512, 4888) }, { name = "Vault", pos = Vector3.new(-2240, -560, 4940) } } },
		["Northern Summit"] = { anchor = Vector3.new(3400, 340, -2200), points = {
			{ name = "Ridge", pos = Vector3.new(3388, 350, -2188) }, { name = "Cairn", pos = Vector3.new(3440, 330, -2240) } } },
		["Abyssal Zenith"] = { anchor = Vector3.new(-1200, -980, 7200), points = {
			{ name = "Throne", pos = Vector3.new(-1188, -970, 7188) }, { name = "Void", pos = Vector3.new(-1240, -1040, 7240) } } },
		["Calm Zone"] = { anchor = Vector3.new(5200, 8, -400), points = {
			{ name = "Shallows", pos = Vector3.new(5188, 4, -388) }, { name = "Marker", pos = Vector3.new(5240, 10, -440) } } },
		["Mariana's Veil"] = { anchor = Vector3.new(0, -1200, 8800), points = {
			{ name = "Curtain", pos = Vector3.new(12, -1190, 8788) }, { name = "Floor", pos = Vector3.new(-40, -1280, 8840) } } },
		["Luminescent Cavern"] = { anchor = Vector3.new(1600, -260, 6600), points = {
			{ name = "Glow", pos = Vector3.new(1588, -250, 6588) }, { name = "Pool", pos = Vector3.new(1640, -300, 6640) } } },
	}
	T.Waypoints = {
		{ name = "Merchant", pos = Vector3.new(318, 10, 344) }, { name = "Pierre", pos = Vector3.new(342, 9, 330) },
		{ name = "Travelling Merchant", pos = Vector3.new(-1470, 28, 766) },
		{ name = "Ancient Archives Anvil", pos = Vector3.new(4590, 42, 2130) },
	}
	function T:Notify(t, tier)
		local n = self.Hub.Mods["util/notify"]
		if n and n.Push then pcall(n.Push, n, t, tier or "info") end
	end
	function T:Names()
		local o = {}
		for k in pairs(self.Regions) do table.insert(o, k) end
		table.sort(o)
		return o
	end
	function T:Points(r)
		local e = self.Regions[r]
		local o = {}
		for _, row in ipairs(e and e.points or {}) do table.insert(o, row.name) end
		return o
	end
	function T:Pos(region, point)
		local e = self.Regions[region] if not e then return nil end
		if not point then return e.anchor end
		for _, row in ipairs(e.points) do if row.name == point then return row.pos end end
		return e.anchor
	end
	function T:Land(pos, lerp)
		local root = self.Hub.Char:Root() if not root then return false end
		local goal = CFrame.new(pos + Vector3.new(0, 4, 0))
		if lerp and self.Hub:Flag("tp.lerp", false) then
			local start, dur, t = root.CFrame, self.Hub:Flag("tp.lerpTime", 0.6), 0
			while t < dur do
				local dt = RS.Heartbeat:Wait() t += dt
				root.CFrame = start:Lerp(goal, math.clamp(t / dur, 0, 1))
			end
		end
		root.CFrame = goal
		return true
	end
	function T:Go(region, point)
		if self._busy then return end
		local pos = self:Pos(region, point)
		if not pos then self:Notify("unknown region " .. tostring(region), "warn") return end
		self._busy = true
		local ok = pcall(self.Land, self, pos, self.Hub:Flag("tp.lerp", false))
		self._busy = false
		self:Notify(ok and ("tp %s/%s"):format(region, point or "anchor") or "tp failed", ok and "ok" or "error")
	end
	function T:GoWaypoint(name)
		for _, row in ipairs(self.Waypoints) do
			if row.name == name then pcall(self.Land, self, row.pos, false) return end
		end
	end
	function T:Start() self.State = true end
	function T:Stop() self.State = false self._busy = false end
	function T:Toggle() if self.State then self:Stop() else self:Start() end return self.State end
	return T
end)

-- ============ modules/esp ============
Hub:Define("modules/esp", function()
	local E = {}
	E._live, E._n = {}, 0
	E.Cats = {
		fish = { color = Color3.fromRGB(90, 200, 255) }, crate = { color = Color3.fromRGB(255, 190, 60) },
		chest = { color = Color3.fromRGB(255, 120, 40) }, relic = { color = Color3.fromRGB(200, 120, 255) },
		npc = { color = Color3.fromRGB(120, 255, 160) }, player = { color = Color3.fromRGB(255, 255, 255) },
	}
	local CAP = 300
	local MATCH = { fish = { "fish", "shadow" }, crate = { "crate", "cargo" }, chest = { "chest", "treasure" },
		relic = { "relic", "artifact" }, npc = { "npc", "merchant", "pierre" } }
	local DRAW = type(Drawing) == "table" and type(Drawing.new) == "function"
	function E:Flag(k, d) return self.Hub:Flag("esp." .. k, d) end
	function E:On_(c) return self:Flag("on." .. c, c ~= "player") end
	function E:Colour(c)
		local v = self:Flag("color." .. c, nil)
		if typeof(v) == "Color3" then return v end
		return self.Cats[c].color
	end
	function E:Classify(obj)
		local n = obj.Name:lower()
		for cat, needles in pairs(MATCH) do
			for _, needle in ipairs(needles) do if n:find(needle, 1, true) then return cat end end
		end
		if obj:IsA("Player") then return "player" end
		if obj:IsA("Model") and obj:FindFirstChildOfClass("Humanoid") then return "npc" end
		return nil
	end
	function E:Anchor(obj)
		if obj:IsA("BasePart") then return obj end
		if obj:IsA("Model") then return obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart") end
		return nil
	end
	function E:InFov(pos, root)
		local fov = self:Flag("fov", 0) if fov <= 0 or not root then return true end
		local cam = workspace.CurrentCamera if not cam then return true end
		local a = math.deg(math.acos(math.clamp((pos - cam.CFrame.Position).Unit:Dot(cam.CFrame.LookVector), -1, 1)))
		return a <= fov * 0.5
	end
	function E:Create(obj, cat)
		local a = self:Anchor(obj) if not a then return nil end
		local col = self:Colour(cat)
		local r = { obj = obj, anchor = a }
		if DRAW then
			r.box = Drawing.new("Square") r.box.Filled = false r.box.Thickness = 1 r.box.Color = col
			r.trace = Drawing.new("Line") r.trace.Thickness = 1 r.trace.Color = col
			r.text = Drawing.new("Text") r.text.Size = 13 r.text.Outline = true r.text.Color = col
		else
			local bb = Instance.new("BillboardGui")
			bb.Name, bb.AlwaysOnTop = "FischESP", true
			bb.Size, bb.StudsOffset, bb.Adornee = UDim2.fromOffset(140, 26), Vector3.new(0, 3, 0), a
			local l = Instance.new("TextLabel")
			l.Size, l.BackgroundTransparency = UDim2.fromScale(1, 1), 1
			l.TextColor3, l.TextStrokeTransparency, l.TextScaled = col, 0, true
			l.Font, l.Parent, bb.Parent = Enum.Font.GothamBold, bb, a
			r.gui, r.label = bb, l
		end
		return r
	end
	function E:Destroy(r)
		if not r then return end
		for _, k in ipairs({ "box", "trace", "text" }) do
			if r[k] then pcall(function() r[k]:Remove() end) end
		end
		if r.gui then pcall(function() r.gui:Destroy() end) end
	end
	function E:Collect()
		local out, seen = {}, {}
		if self:On_("player") then
			for _, pl in ipairs(P:GetPlayers()) do
				if pl ~= LP and pl.Character and pl.Character:FindFirstChild("HumanoidRootPart") then
					table.insert(out, { obj = pl.Character, cat = "player" })
				end
			end
		end
		for _, obj in ipairs(workspace:GetDescendants()) do
			if (obj:IsA("Model") or obj:IsA("BasePart")) and not seen[obj] then
				local cat = self:Classify(obj)
				if cat and cat ~= "player" and self:On_(cat) then
					seen[obj] = true table.insert(out, { obj = obj, cat = cat })
				end
			end
		end
		return out
	end
	function E:Step()
		local root = self.Hub.Char:Root() local cam = workspace.CurrentCamera
		if not root or not cam then return end
		local budget = math.min(self:Flag("cap", CAP), CAP)
		local maxD = self:Flag("maxDistance", 600)
		local want, n = {}, 0
		for _, e in ipairs(self:Collect()) do
			if n >= budget then break end
			local a = self:Anchor(e.obj)
			if a then
				local d = (a.Position - root.Position).Magnitude
				if d <= maxD and self:InFov(a.Position, root) then
					local r = self._live[e.obj]
					if not r then r = self:Create(e.obj, e.cat) self._live[e.obj] = r end
					if r then
						want[e.obj] = true n += 1 r.dist = d
						r.txt = self:Flag("names", true) and ("%s [%dm]"):format(e.obj.Name, math.floor(d)) or ""
					end
				end
			end
		end
		for obj, r in pairs(self._live) do
			if not want[obj] then self:Destroy(r) self._live[obj] = nil end
		end
		local vp = cam.ViewportSize
		self._n = 0
		for _, r in pairs(self._live) do
			local a = r.anchor
			if a and a.Parent then
				local pt, on = cam:WorldToViewportPoint(a.Position)
				local vis = on and pt.Z > 0
				if r.box then
					r.box.Visible = vis and self:Flag("boxes", true)
					r.trace.Visible = vis and self:Flag("tracers", true)
					r.text.Visible = vis and self:Flag("names", true)
					if vis then
						local h = math.clamp(1400 / math.max(r.dist or 1, 1), 12, 220)
						local w = h * 0.5
						r.box.Size = Vector2.new(w, h)
						r.box.Position = Vector2.new(pt.X - w * 0.5, pt.Y - h * 0.5)
						r.trace.From = Vector2.new(vp.X * 0.5, vp.Y)
						r.trace.To = Vector2.new(pt.X, pt.Y + h * 0.5)
						r.text.Position = Vector2.new(pt.X + w * 0.6, pt.Y - h * 0.5)
						r.text.Text = r.txt
					end
				elseif r.gui then
					r.gui.Enabled = vis
					if r.label then r.label.Text = r.txt end
				end
				self._n += 1
			else
				self:Destroy(r) self._live[r.obj] = nil
			end
		end
	end
	function E:Start()
		if self.State then return end
		self.State = true
		self._rec = self.Hub:Spawn(function()
			local last = os.clock()
			while self._rec and self._rec.alive do
				if os.clock() - last >= self:Flag("refresh", 0.25) then
					last = os.clock()
					local ok, err = pcall(self.Step, self)
					if not ok then self.Hub:Warn("esp", tostring(err)) end
				end
				RS.Heartbeat:Wait()
			end
		end)
	end
	function E:Stop()
		if not self.State then return end
		self.State = false
		if self._rec then self.Hub:Kill(self._rec) self._rec = nil end
		for obj, r in pairs(self._live) do self:Destroy(r) self._live[obj] = nil end
		self._n = 0
	end
	function E:Toggle() if self.State then self:Stop() else self:Start() end return self.State end
	function E:Count() return self._n end
	return E
end)

-- ============ modules/shop ============
Hub:Define("modules/shop", function()
	local S = {}
	S.Presets = {
		Luck = { "Weird Algae", "Night Shrimp", "Super Flakes" },
		Lure = { "Rapid Bait", "Swift Worms", "Flash Minnow" },
		Resilience = { "Sturdy Kelp", "Iron Chum", "Rock Grub" },
		Progress = { "Coral Chunk", "Deep Squid", "Abyss Paste" },
	}
	function S:Notify(t, tier)
		local n = self.Hub.Mods["util/notify"]
		if n and n.Push then pcall(n.Push, n, t, tier or "info") end
	end
	function S:Store() return LP:FindFirstChild("Shop") or LP:FindFirstChild("StoreData") end
	function S:List()
		local out = {}
		local s = self:Store() if not s then return out end
		for _, item in ipairs(s:GetChildren()) do
			local kind = item:GetAttribute("Kind") or item:GetAttribute("ItemType")
			if kind then
				table.insert(out, {
					ref = item, name = item.Name, kind = kind, price = tonumber(item:GetAttribute("Price")) or 0,
					luck = tonumber(item:GetAttribute("Luck")) or 0, owned = item:GetAttribute("Owned") == true,
				})
			end
		end
		return out
	end
	function S:Sort(list, mode)
		table.sort(list, function(a, b)
			if a.owned ~= b.owned then return not a.owned end
			if mode == "luck" then return a.luck > b.luck end
			return a.price < b.price
		end)
		return list
	end
	function S:Cash()
		local s = LP:FindFirstChild("Stats") or LP:FindFirstChild("PlayerStats")
		if not s then return 0 end
		return tonumber(s:GetAttribute("Cash")) or tonumber(s:GetAttribute("Coins")) or 0
	end
	function S:Buy(item, equip)
		if not item then return false end
		if item.owned then
			if equip then self.Hub.Remote:Fire("equipRod", item.ref) end
			return true
		end
		if self:Cash() < item.price then self:Notify("cannot afford " .. item.name, "warn") return false end
		local ok = self.Hub.Remote:Fire("buy", item.ref)
		if ok and equip then task.wait(0.25) self.Hub.Remote:Fire("equipRod", item.ref) end
		return ok
	end
	function S:BuyPreset(kind)
		local names = self.Presets[kind] if not names then return end
		for _, want in ipairs(names) do
			for _, item in ipairs(self:List()) do
				if item.name == want and not item.owned then self:Buy(item, false) task.wait(0.2) break end
			end
		end
		self:Notify("preset bought " .. kind, "ok")
	end
	function S:EquipPreset(kind)
		local names = self.Presets[kind] if not names then return end
		local bag = LP:FindFirstChild("Backpack") if not bag then return end
		for _, want in ipairs(names) do
			local tool = bag:FindFirstChild(want)
			if tool then self.Hub.Remote:Fire("equipBait", tool) self:Notify("bait " .. want, "ok") return end
		end
		self:Notify("no bait for " .. kind, "warn")
	end
	function S:Start() self.State = true end
	function S:Stop() self.State = false end
	function S:Toggle() if self.State then self:Stop() else self:Start() end return self.State end
	return S
end)

-- ============ modules/misc ============
Hub:Define("modules/misc", function()
	local M = {}
	local FLY = 70
	function M:Flag(k, d) return self.Hub:Flag("misc." .. k, d) end
	function M:Notify(t, tier)
		local n = self.Hub.Mods["util/notify"]
		if n and n.Push then pcall(n.Push, n, t, tier or "info") end
	end
	function M:Speed(v) self.Hub.Char:Take() local h = self.Hub.Char:Humanoid() if h then h.WalkSpeed = v end end
	function M:Jump(v)
		self.Hub.Char:Take() local h = self.Hub.Char:Humanoid()
		if h then h.UseJumpPower = true h.JumpPower = v end
	end
	function M:Unclip()
		local m = LP.Character if not m then return end
		for _, part in ipairs(m:GetDescendants()) do
			if part:IsA("BasePart") and part.CanCollide then part.CanCollide = false end
		end
	end
	function M:Noclip(on)
		if not on then
			local m = LP.Character
			if m then
				for _, part in ipairs(m:GetDescendants()) do
					if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then part.CanCollide = true end
				end
			end
			return
		end
		self._clip = self.Hub:On(RS.Stepped, function() self:Unclip() end)
	end
	function M:InfJump(on)
		if not on then
			if self._jump then self._jump:Disconnect() self._jump = nil end
			return
		end
		self._jump = self.Hub:On(UIS.JumpRequest, function()
			local h = self.Hub.Char:Humanoid()
			if h then h:ChangeState(Enum.HumanoidStateType.Jumping) end
		end)
	end
	function M:AntiAfk(on)
		if not on then
			if self._afk then self._afk:Disconnect() self._afk = nil end
			return
		end
		if self._afk then return end
		self._afk = self.Hub:On(LP.Idled, function()
			pcall(function() VU:CaptureController() VU:ClickButton2(Vector2.new()) end)
		end)
	end
	function M:Fly(on)
		if not on then
			if self._fly then self.Hub:Kill(self._fly) self._fly = nil end
			local root = self.Hub.Char:Root() local h = self.Hub.Char:Humanoid()
			if h then h.PlatformStand = false end
			if root then
				local b = root:FindFirstChild("FischFly")
				if b then b:Destroy() end
			end
			return
		end
		local root = self.Hub.Char:Root() local h = self.Hub.Char:Humanoid()
		if not root or not h then return end
		h.PlatformStand = true
		local body = Instance.new("BodyVelocity")
		body.Name, body.MaxForce, body.Velocity, body.Parent = "FischFly", Vector3.new(1e5, 1e5, 1e5), Vector3.zero, root
		self._fly = self.Hub:Spawn(function()
			local cam = workspace.CurrentCamera
			while self._fly and self._fly.alive do
				RS.Heartbeat:Wait()
				local move = Vector3.zero
				if UIS:IsKeyDown(Enum.KeyCode.W) then move += cam.CFrame.LookVector end
				if UIS:IsKeyDown(Enum.KeyCode.S) then move -= cam.CFrame.LookVector end
				if UIS:IsKeyDown(Enum.KeyCode.A) then move -= cam.CFrame.RightVector end
				if UIS:IsKeyDown(Enum.KeyCode.D) then move += cam.CFrame.RightVector end
				if UIS:IsKeyDown(Enum.KeyCode.Space) then move += Vector3.yAxis end
				if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then move -= Vector3.yAxis end
				if move.Magnitude > 0 then move = move.Unit end
				body.Velocity = move * FLY
			end
		end)
	end
	function M:Hop()
		local ok, body = pcall(function()
			return game:HttpGet("https://games.roblox.com/v1/games/" .. game.PlaceId .. "/servers/Public?limit=100")
		end)
		if not ok then self:Notify("hop fetch failed", "error") return end
		local dec = HS:JSONDecode(body)
		for _, s in ipairs(dec.data or {}) do
			if s.id ~= game.JobId and s.playing < s.maxPlayers then
				pcall(function() TS:TeleportToPlaceInstance(game.PlaceId, s.id, LP) end)
				return
			end
		end
		self:Notify("no open server", "warn")
	end
	function M:Rejoin() pcall(function() TS:Teleport(game.PlaceId, LP) end) end
	function M:AutoEvent()
		if self._ev then self.Hub:Kill(self._ev) self._ev = nil return end
		self._ev = self.Hub:Spawn(function()
			while self._ev and self._ev.alive do
				local hit = false
				for _, obj in ipairs(workspace:GetDescendants()) do
					if obj:GetAttribute("Event") or obj.Name:lower():find("event", 1, true) then
						local a = obj:IsA("BasePart") and obj or (obj:IsA("Model") and obj.PrimaryPart)
						local root = self.Hub.Char:Root()
						if a and root then root.CFrame = CFrame.new(a.Position + Vector3.new(0, 5, 0)) hit = true break end
					end
				end
				if not hit then self:Notify("no event", "info") end
				task.wait(6)
			end
		end)
	end
	function M:AutoQuest()
		if self._q then self.Hub:Kill(self._q) self._q = nil return end
		self._q = self.Hub:Spawn(function()
			while self._q and self._q.alive do
				for _, obj in ipairs(workspace:GetDescendants()) do
					if obj:GetAttribute("Quest") or obj.Name:lower():find("quest", 1, true) then
						local a = obj:IsA("BasePart") and obj or (obj:IsA("Model") and obj.PrimaryPart)
						local root = self.Hub.Char:Root()
						if a and root then
							self.Hub.Remote:Fire("claim")
							root.CFrame = CFrame.new(a.Position + Vector3.new(0, 5, 0))
							break
						end
					end
				end
				task.wait(4)
			end
		end)
	end
	function M:Bestiary()
		local b = LP:FindFirstChild("Bestiary") if not b then self:Notify("no bestiary", "warn") return end
		local miss = 0
		for _, e in ipairs(b:GetChildren()) do if e:GetAttribute("Caught") ~= true then miss += 1 end end
		self:Notify(("bestiary missing %d"):format(miss), "info")
	end
	function M:Fps() return math.floor(1 / math.max(RS.Heartbeat:Wait(), 1 / 240)) end
	function M:Ping()
		local s = game:GetService("Stats").Network.ServerStatsItem
		local ok, v = pcall(function() return s["Data Ping"]:GetValue() end)
		if ok then return math.floor(v) end
		return 0
	end
	function M:HidePlayers(on)
		for _, pl in ipairs(P:GetPlayers()) do
			if pl ~= LP and pl.Character then
				for _, part in ipairs(pl.Character:GetDescendants()) do
					if part:IsA("BasePart") then part.LocalTransparencyModifier = on and 1 or 0 end
				end
			end
		end
	end
	function M:Start()
		if self.State then return end
		self.State = true
		self.Hub.Char:OnReapply(function()
			if self:Flag("speedOn", false) then self:Speed(self:Flag("speed", 40)) end
			if self:Flag("jumpOn", false) then self:Jump(self:Flag("jump", 90)) end
			if self:Flag("noclip", false) then self:Noclip(true) end
		end)
	end
	function M:Stop()
		if not self.State then return end
		self.State = false
		self:Fly(false) self:Noclip(false) self:InfJump(false) self:AntiAfk(false)
		if self._ev then self.Hub:Kill(self._ev) self._ev = nil end
		if self._q then self.Hub:Kill(self._q) self._q = nil end
		self.Hub.Char:RestoreAll()
	end
	function M:Toggle() if self.State then self:Stop() else self:Start() end return self.State end
	return M
end)

-- ============ modules/webhook ============
Hub:Define("modules/webhook", function()
	local W = {}
	W._q, W._sent, W._drop = {}, 0, 0
	local LIMIT, WINDOW = 5, 2
	function W:Flag(k, d) return self.Hub:Flag("wh." .. k, d) end
	function W:Notify(t, tier)
		local n = self.Hub.Mods["util/notify"]
		if n and n.Push then pcall(n.Push, n, t, tier or "info") end
	end
	function W:Colour(r)
		local c = self.Hub.Math.Color[r] if not c then return 9807270 end
		return math.floor(c.R * 255) * 65536 + math.floor(c.G * 255) * 256 + math.floor(c.B * 255)
	end
	function W:Enqueue(c)
		if not self.State then return end
		if c.rarity and not self.Hub.Math.AtLeast(c.rarity, self:Flag("minRarity", "Rare")) then return end
		if #self._q >= 200 then self._drop += 1 return end
		table.insert(self._q, c)
	end
	function W:Build(c)
		return {
			username = "Fisch Hub",
			embeds = { {
				title = c.name or "Catch", color = self:Colour(c.rarity),
				fields = {
					{ name = "Rarity", value = tostring(c.rarity or "?"), inline = true },
					{ name = "Weight", value = ("%.2f kg"):format(tonumber(c.weight) or 0), inline = true },
					{ name = "Value", value = ("C$ %s"):format(tostring(c.value or 0)), inline = true },
					{ name = "Zone", value = tostring(c.zone or "?"), inline = true },
					{ name = "Mutation", value = tostring(c.mutation or "none"), inline = true },
				},
				footer = { text = os.date("%Y-%m-%d %H:%M:%S") },
			} },
		}
	end
	function W:Post(p)
		local url = self:Flag("url", "")
		if #url < 20 then return false end
		local ok, body = pcall(function() return HS:JSONEncode(p) end)
		if not ok then return false end
		local sent = pcall(function()
			request({ Url = url, Method = "POST", Headers = { ["Content-Type"] = "application/json" }, Body = body })
		end)
		if sent then self._sent += 1 end
		return sent
	end
	function W:Drain()
		local budget, start = LIMIT, os.clock()
		while #self._q > 0 and budget > 0 do
			self:Post(self:Build(table.remove(self._q, 1)))
			budget -= 1
			if budget == 0 then
				while os.clock() - start < WINDOW do RS.Heartbeat:Wait() end
				budget, start = LIMIT, os.clock()
			end
		end
	end
	function W:Test()
		local ok = self:Post({ username = "Fisch Hub", embeds = { { title = "test", description = self.Hub.Version, color = 3447003 } } })
		self:Notify(ok and "webhook ok" or "webhook failed", ok and "ok" or "error")
		return ok
	end
	function W:Start()
		if self.State then return end
		self.State = true
		self._rec = self.Hub:Spawn(function()
			while self._rec and self._rec.alive do
				if #self._q > 0 then pcall(self.Drain, self) end
				RS.Heartbeat:Wait()
			end
		end)
	end
	function W:Stop()
		if not self.State then return end
		self.State = false
		if self._rec then self.Hub:Kill(self._rec) self._rec = nil end
	end
	function W:Toggle() if self.State then self:Stop() else self:Start() end return self.State end
	return W
end)

-- ============ boot ============
function Hub:Boot()
	if self.Booted or self.Dead then return end
	self.Booted = true
	local t0 = os.clock()
	self.Config = self:Require("core/config")
	self.Remote = self:Require("core/remote")
	self.Char = self:Require("core/character")
	self.Math = self:Require("core/math")
	self.Config:Start()
	self.Config:LoadProfile(self.Config.Last or "default")
	self.Remote:Start()
	self.Char:Start()
	self.Math:Start()
	for _, path in ipairs(ORDER) do
		if not CORE[path] then
			local mod = self:Require(path)
			if mod and mod.Start then
				local ok, err = pcall(mod.Start, mod)
				if not ok then self:Warn("start", path, tostring(err)) mod.State = "failed" end
			end
		end
	end
	self:BuildUI()
	self:Log(("booted %.2fs"):format(os.clock() - t0))
end

function Hub:Unload()
	if self.Dead then return end
	self.Dead = true
	for i = #ORDER, 1, -1 do
		local mod = self.Mods[ORDER[i]]
		if mod and mod.Stop then pcall(mod.Stop, mod) end
	end
	for _, rec in ipairs(self.Threads) do rec.alive = false end
	table.clear(self.Threads)
	for _, conn in ipairs(self.Con) do pcall(function() conn:Disconnect() end) end
	table.clear(self.Con)
	self:RunRestores()
	if self.UI then pcall(self.UI.Destroy, self.UI) end
	if self.Char then pcall(self.Char.Stop, self.Char) end
	table.clear(self.Mods)
	_G.FischHub = nil
	self:Log("unloaded")
end

-- ============ UI assembly ============
function Hub:BuildUI()
	local notify = self:Require("util/notify")
	local win = self:Require("ui/window")
	local widgets = self:Require("ui/widgets")
	local tabs = self:Require("ui/tabs")
	local AF = self:Require("modules/autofish")
	local MG = self:Require("modules/minigame")
	local SL = self:Require("modules/sell")
	local TP = self:Require("modules/teleport")
	local ES = self:Require("modules/esp")
	local SH = self:Require("modules/shop")
	local MS = self:Require("modules/misc")
	local WH = self:Require("modules/webhook")
	self.UI = win
	widgets.Window = win
	tabs.Window = win
	win:Start()

	local names = { "Main", "Auto", "Teleports", "Shop", "ESP", "Misc", "Settings" }
	tabs:Build(win, names)

	local main = tabs:Group("Main", "Session")
	widgets:Label(main, ("Fisch Hub %s — %s"):format(self.Version, self.Name))
	widgets:Button(main, "Status snapshot", function()
		local af = AF:State and "af:on" or "af:off"
		local st = SL:Stats()
		notify:Push(("%s · sold %d · esp %d"):format(af, st.sold, ES:Count()), "info")
	end)
	widgets:Button(main, "Unload hub", function() self:Unload() end, win:Theme().error)

	local auto = tabs:Group("Auto", "Fishing loop")
	widgets:Toggle(auto, "Auto fish", false, function(on) AF:Toggle() end)
	widgets:Toggle(auto, "Perfect cast only", false, function(on) self:Flag("af.perfectOnly", on) end)
	widgets:Toggle(auto, "Disable shake", false, function(on) self:Flag("af.disableShake", on) end)
	widgets:Toggle(auto, "Instant reel", true, function(on) self:Flag("af.instantReel", on) end)
	widgets:Toggle(auto, "Require bait", true, function(on) self:Flag("af.requireBait", on) end)
	widgets:Toggle(auto, "Stop on fail", false, function(on) self:Flag("af.stopOnFail", on) end)
	widgets:Slider(auto, "Min durability", 0, 100, 15, function(v) self:Flag("af.minDurability", math.floor(v)) end)
	widgets:Dropdown(auto, "Min rarity", self.Math.Rarity, "Trash", function(v) self:Flag("af.minRarity", v) end)

	local solve = tabs:Group("Auto", "Solver")
	widgets:Toggle(solve, "Solver", true, function(on) if on then MG:Start() else MG:Stop() end end)
	widgets:Dropdown(solve, "Mode", { "Legit", "Blatant", "Adaptive" }, "Legit", function(v) MG:SetMode(v) end)
	widgets:Button(solve, "Streak", function()
		notify:Push(("streak %d"):format(MG:Streak()), "info")
	end)

	local sellG = tabs:Group("Auto", "Selling")
	widgets:Toggle(sellG, "Auto sell", false, function(on) if on then SL:Start() else SL:Stop() end end)
	widgets:Toggle(sellG, "Dry run", false, function(on) self:Flag("sell.dryRun", on) end)
	widgets:Toggle(sellG, "Duplicates only", false, function(on) self:Flag("sell.duplicatesOnly", on) end)
	widgets:Dropdown(sellG, "Keep at or above", self.Math.Rarity, "Legendary", function(v) self:Flag("sell.minRarity", v) end)
	widgets:Slider(sellG, "Min C$/kg", 0, 500, 0, function(v) self:Flag("sell.minPerKg", math.floor(v)) end)
	widgets:Textbox(sellG, "Whitelist", "Kittyfish,Candy Cane", function(t) self:Flag("sell.whitelist", t) end)

	local tpG = tabs:Group("Teleports", "Regions")
	local pointBox
	local regionBox = widgets:Dropdown(tpG, "Region", TP:Names(), "Moosewood", function(v)
		if pointBox then pointBox.set("anchor") end
		self._tpRegion = v
	end)
	pointBox = widgets:Dropdown(tpG, "Point", TP:Points("Moosewood"), "Dock", function(v) self._tpPoint = v end)
	widgets:Button(tpG, "Teleport", function() TP:Go(self._tpRegion or regionBox.get(), self._tpPoint) end)
	widgets:Toggle(tpG, "Walk-style lerp", false, function(on) self:Flag("tp.lerp", on) end)
	widgets:Dropdown(tpG, "Waypoint", { "Merchant", "Pierre", "Travelling Merchant", "Ancient Archives Anvil" }, "Merchant",
		function(v) TP:GoWaypoint(v) end)

	local shopG = tabs:Group("Shop", "Buying")
	local pick
	widgets:Dropdown(shopG, "Sort", { "price", "luck" }, "price", function(v) self._shopSort = v end)
	widgets:Dropdown(shopG, "Item", (function()
		local o = {}
		for _, i in ipairs(SH:Sort(SH:List(), "price")) do table.insert(o, i.name) end
		return o
	end)(), "none", function(v) pick = v end)
	widgets:Button(shopG, "Buy selected", function()
		for _, i in ipairs(SH:List()) do
			if i.name == pick then SH:Buy(i, false) return end
		end
	end)
	widgets:Button(shopG, "Buy best affordable rod", function()
		local best = SH:BestAffordable()
		if best then SH:Buy(best, true) else notify:Push("nothing affordable", "warn") end
	end)
	for _, kind in ipairs({ "Luck", "Lure", "Resilience", "Progress" }) do
		widgets:Button(shopG, "Buy " .. kind .. " preset", function() SH:BuyPreset(kind) end)
	end

	local espG = tabs:Group("ESP", "Categories")
	for cat in pairs(ES.Cats) do
		widgets:Toggle(espG, cat, cat ~= "player", function(on) self:Flag("esp.on." .. cat, on) end)
	end
	widgets:Toggle(espG, "ESP master", false, function(on) if on then ES:Start() else ES:Stop() end end)
	widgets:Slider(espG, "Max distance", 50, 2000, 600, function(v) self:Flag("esp.maxDistance", math.floor(v)) end)
	widgets:Slider(espG, "FOV", 0, 360, 0, function(v) self:Flag("esp.fov", math.floor(v)) end)
	widgets:Slider(espG, "Object cap", 20, 300, 300, function(v) self:Flag("esp.cap", math.floor(v)) end)

	local miscG = tabs:Group("Misc", "Movement")
	widgets:Toggle(miscG, "Speed", false, function(on)
		self:Flag("misc.speedOn", on)
		if on then MS:Speed(self:Flag("misc.speed", 40)) else self.Char:RestoreAll() end
	end)
	widgets:Slider(miscG, "Speed value", 16, 300, 40, function(v) self:Flag("misc.speed", math.floor(v)) if self:Flag("misc.speedOn", false) then MS:Speed(math.floor(v)) end end)
	widgets:Toggle(miscG, "Jump", false, function(on)
		self:Flag("misc.jumpOn", on)
		if on then MS:Jump(self:Flag("misc.jump", 90)) else self.Char:RestoreAll() end
	end)
	widgets:Toggle(miscG, "Fly", false, function(on) MS:Fly(on) end)
	widgets:Toggle(miscG, "Noclip", false, function(on) MS:Noclip(on) end)
	widgets:Toggle(miscG, "Infinite jump", false, function(on) MS:InfJump(on) end)
	widgets:Toggle(miscG, "Anti-AFK", true, function(on) MS:AntiAfk(on) end)

	local sessG = tabs:Group("Misc", "Session")
	widgets:Button(sessG, "Server hop", function() MS:Hop() end)
	widgets:Button(sessG, "Rejoin", function() MS:Rejoin() end)
	widgets:Button(sessG, "Auto event", function() MS:AutoEvent() end)
	widgets:Button(sessG, "Auto quest", function() MS:AutoQuest() end)
	widgets:Button(sessG, "Bestiary check", function() MS:Bestiary() end)
	widgets:Toggle(sessG, "Hide players", false, function(on) MS:HidePlayers(on) end)

	local setG = tabs:Group("Settings", "Profiles")
	widgets:Dropdown(setG, "Profile", self.Config:List(), self.Config.Last or "default", function(v) self.Config:LoadProfile(v) end)
	widgets:Button(setG, "Save profile", function() self.Config:SaveProfile() notify:Push("saved", "ok") end)
	widgets:Button(setG, "Delete profile", function() self.Config:DeleteProfile(self.Config.Last) end)

	local hookG = tabs:Group("Settings", "Webhook")
	widgets:Textbox(hookG, "URL", self:Flag("wh.url", ""), function(t) self:Flag("wh.url", t) end)
	widgets:Dropdown(hookG, "Min rarity", self.Math.Rarity, "Rare", function(v) self:Flag("wh.minRarity", v) end)
	widgets:Toggle(hookG, "Webhook on", false, function(on) if on then WH:Start() else WH:Stop() end end)
	widgets:Button(hookG, "Test webhook", function() WH:Test() end)
	widgets:Button(hookG, "Unload", function() self:Unload() end, win:Theme().error)

	MS:AntiAfk(true)
	notify:Push(("loaded %s"):format(self.Version), "ok")
end

Hub:Boot()
return Hub
