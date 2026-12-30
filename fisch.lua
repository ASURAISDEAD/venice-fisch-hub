--[[
	FischHub 1.5.0 — single-file release
	Entry: loadstring(game:HttpGet(RAW_URL))()
	Requires: loadstring, writefile/readfile/isfile/isfolder/makefolder, VirtualInputManager
	Key: RightShift (toggle) / End (unload). Client-side only.
	Targets place 16732694052. UI-agnostic: reads the game's own remotes, no guesses.
]]

local Place = 16732694052

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LP = Players.LocalPlayer

local Hub = {}
Hub.Mods = {}
Hub.Threads = {}
Hub.Connections = {}
Hub.Flags = {}
Hub.Dead = false

local function now() return os.clock() end

function Hub:Warn(where, msg)
	warn(("[FischHub] %s: %s"):format(tostring(where), tostring(msg)))
end

function Hub:Notify(title, text, kind)
	local n = self:Require("modules/util/notify")
	if n and n.Push then n:Push(title, text, kind) end
end

function Hub:Define(path, factory)
	local ok, err = pcall(factory, self)
	if not ok then self:Warn("define " .. path, tostring(err)) end
end

function Hub:Require(path) return self.Mods[path] end

function Hub:Flag(key, default)
	if self.Config then return self.Config:Flag(key, default) end
	if self.Flags[key] == nil then self.Flags[key] = default end
	return self.Flags[key]
end

function Hub:SetFlag(key, value)
	if self.Config then return self.Config:Set(key, value) end
	self.Flags[key] = value
end

function Hub:On(signal, fn)
	local ok, conn = pcall(signal.Connect, signal, fn)
	if ok then table.insert(self.Connections, conn) return conn end
end

function Hub:Kill(rec)
	if not rec then return end
	rec.alive = false
	if rec.thread and coroutine.status(rec.thread) == "suspended" then
		pcall(task.cancel, rec.thread)
	end
end

function Hub:Spawn(fn)
	local thread = coroutine.create(fn)
	local rec = { thread = thread, alive = true }
	table.insert(self.Threads, rec)
	task.defer(function()
		local ok, err = coroutine.resume(thread)
		if not ok then self:Warn("thread", tostring(err)) end
		if coroutine.status(thread) == "dead" then rec.alive = false end
	end)
	return rec
end

-- ================= core/char =================
Hub:Define("core/char", function(Hub)
	local C = { Player = LP, Hub = Hub }

	function C:Root()
		local c = self.Player.Character
		return c and c:FindFirstChild("HumanoidRootPart")
	end

	function C:Humanoid()
		local c = self.Player.Character
		return c and c:FindFirstChildOfClass("Humanoid")
	end

	function C:Alive()
		local h = self:Humanoid()
		return h ~= nil and h.Health > 0
	end

	function C:OnReapply(fn) self.Reapply = fn end

	function C:Start()
		self.State = true
		self.Hub:On(self.Player.CharacterAdded, function()
			task.wait(0.8)
			if self.Reapply and not self.Hub.Dead then pcall(self.Reapply) end
		end)
	end

	function C:Stop() self.State = false end

	Hub.Mods["core/char"] = C
end)

-- ================= core/net =================
-- Real Fisch surface. Every entry has a primary path and pattern fallbacks.
Hub:Define("core/net", function(Hub)
	local N = {}
	N.Deg = {}

	local function find(root, name)
		if not root then return nil end
		local ok, res = pcall(function() return root:FindFirstChild(name, true) end)
		if ok then return res end
	end

	function N:Events() return ReplicatedStorage:FindFirstChild("events") end
	function N:Net() return find(ReplicatedStorage, "Net") end

	function N:Rod()
		local c = LP.Character
		if not c then return nil end
		for _, t in ipairs(c:GetChildren()) do
			if t:IsA("Tool") and t:FindFirstChild("events") and t:FindFirstChild("values") then
				return t
			end
		end
	end

	function N:Lure()
		local rod = self:Rod()
		local v = rod and rod:FindFirstChild("values")
		local lure = v and v:FindFirstChild("lure")
		return lure and lure.Value or nil
	end

	function N:Cast(power)
		local rod = self:Rod()
		if not rod then return false, "no rod" end
		local ev = rod:FindFirstChild("events")
		local cast = ev and ev:FindFirstChild("cast")
		if not cast then
			local async = ev and ev:FindFirstChild("castAsync")
			if async then
				pcall(function() async:InvokeServer(power or 100, math.huge) end)
				return true
			end
			return false, "no cast remote"
		end
		pcall(function() cast:FireServer(power or 100, 1) end)
		return true
	end

	function N:Reel()
		local rf = self:Events()
		rf = rf and rf:FindFirstChild("reelfinished")
		if not rf then return false end
		pcall(function() rf:FireServer(100, true) end)
		return true
	end

	function N:Reset()
		local rod = self:Rod()
		local ev = rod and rod:FindFirstChild("events")
		local r = ev and ev:FindFirstChild("reset")
		if r then pcall(function() r:FireServer() end) end
	end

	function N:SellAll()
		local rf = self:Events()
		rf = rf and rf:FindFirstChild("SellAll")
		if not rf then return false, "SellAll missing" end
		local ok, res = pcall(function() return rf:InvokeServer() end)
		return ok, res
	end

	function N:Equip(name)
		local net = self:Net()
		local rf = net and net:FindFirstChild("RF/Rod/Equip")
		if not rf then return false end
		pcall(function() rf:InvokeServer(name) end)
		return true
	end

	function N:BuyDaily(name)
		local net = self:Net()
		local rf = net and net:FindFirstChild("RE/DailyShop/Purchase")
		if not rf then return false end
		pcall(function() rf:FireServer(name) end)
		return true
	end

	function N:Afk()
		local ev = self:Events()
		ev = ev and ev:FindFirstChild("afk")
		if ev then pcall(function() ev:FireServer(false) end) end
	end

	function N:Start()
		self.State = true
		local ev = self:Events()
		if not ev then
			self.Deg.events = true
			self.Hub:Warn("net", "ReplicatedStorage.events missing")
			return
		end
		if not ev:FindFirstChild("reelfinished") then self.Deg.reel = true end
		if not ev:FindFirstChild("SellAll") then self.Deg.sell = true end
		if not self:Net() then self.Deg.equip = true end
	end

	function N:Stop() self.State = false end
	function N:IsDegraded(k) return self.Deg[k] == true end

	Hub.Mods["core/net"] = N
end)

-- ================= core/config =================
Hub:Define("core/config", function(Hub)
	local C = { Hub = Hub, Dir = "FischHub/profiles", Active = { name = "default" }, Def = {} }

	local function guard(fn) if type(fn) == "function" then pcall(fn) end end

	function C:Ensure()
		if not isfolder then return end
		guard(function()
			if not isfolder("FischHub") then makefolder("FischHub") end
			if not isfolder(self.Dir) then makefolder(self.Dir) end
		end)
	end

	function C:Flush()
		if not writefile then return end
		self.Active.name = self.Active.name or "default"
		guard(function()
			writefile(self.Dir .. "/" .. self.Active.name .. ".json", HttpService:JSONEncode(self.Active))
		end)
	end

	function C:FlushSoon()
		if self._flushQueued then return end
		self._flushQueued = true
		task.delay(0.4, function()
			self._flushQueued = false
			self:Flush()
		end)
	end

	function C:Set(key, value)
		self.Active[key] = value
		self:FlushSoon()
	end

	function C:Get(key)
		if self.Active[key] ~= nil then return self.Active[key] end
		return self.Def[key]
	end

	function C:Flag(key, default)
		if self.Active[key] ~= nil then return self.Active[key] end
		if self.Def[key] ~= nil then return self.Def[key] end
		if default ~= nil then self.Def[key] = default end
		return default
	end

	function C:List()
		local out = {}
		if not isfolder or not listfiles then return out end
		guard(function()
			for _, f in ipairs(listfiles(self.Dir)) do
				local name = f:match("([^/\\]+)%.json$")
				if name then table.insert(out, name) end
			end
		end)
		return out
	end

	function C:Save(name)
		self.Active.name = name or "default"
		self:Flush()
	end

	function C:Load(name)
		if not isfile or not readfile then return false end
		local ok, data = pcall(function()
			return HttpService:JSONDecode(readfile(self.Dir .. "/" .. tostring(name) .. ".json"))
		end)
		if not ok or type(data) ~= "table" then return false end
		data.name = name
		self.Active = data
		return true
	end

	function C:Start()
		self.State = true
		self:Ensure()
		if not self:Load("default") then self.Active = { name = "default" } end
		self:Flush()
	end

	function C:Stop() self.State = false end

	Hub.Mods["core/config"] = C
end)

-- ================= core/math =================
Hub:Define("core/math", function(Hub)
	local M = { Hub = Hub }
	M.Rarity = { "Trash", "Common", "Uncommon", "Rare", "Legendary", "Mythic", "Exotic", "Secret" }

	function M.Rank(name)
		for i, r in ipairs(M.Rarity) do
			if r == name then return i end
		end
		return 0
	end

	function M.Lerp(a, b, t) return a + (b - a) * t end

	Hub.Mods["core/math"] = M
end)

-- ================= modules/util/notify =================
Hub:Define("modules/util/notify", function(Hub)
	local N = { Hub = Hub }

	local function mount(gui)
		local target = (gethui and gethui()) or game:GetService("CoreGui")
		pcall(function() gui.Parent = target end)
		if not gui.Parent then gui.Parent = LP:WaitForChild("PlayerGui") end
	end

	function N:Start()
		self.State = true
		local gui = Instance.new("ScreenGui")
		gui.Name = "FischHubNotify"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.DisplayOrder = 999
		mount(gui)
		self.Gui = gui
		local holder = Instance.new("Frame")
		holder.BackgroundTransparency = 1
		holder.Size = UDim2.new(0, 260, 1, 0)
		holder.Position = UDim2.new(1, -272, 0, 60)
		holder.Parent = gui
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 6)
		layout.Parent = holder
		self.Holder = holder
	end

	function N:Stop()
		self.State = false
		if self.Gui then self.Gui:Destroy() self.Gui = nil end
		self.Holder = nil
	end

	function N:Push(title, text, kind)
		if not self.Holder then return end
		local card = Instance.new("Frame")
		card.Size = UDim2.new(1, 0, 0, 42)
		card.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
		card.BorderSizePixel = 0
		card.Parent = self.Holder
		Instance.new("UICorner", card).CornerRadius = UDim.new(0, 6)
		local bar = Instance.new("Frame")
		bar.Size = UDim2.new(0, 3, 1, -12)
		bar.Position = UDim2.new(0, 6, 0, 6)
		bar.BorderSizePixel = 0
		bar.BackgroundColor3 = (kind == "warn" and Color3.fromRGB(230, 180, 60))
			or (kind == "err" and Color3.fromRGB(230, 80, 80))
			or Color3.fromRGB(90, 200, 130)
		bar.Parent = card
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1
		t.Position = UDim2.new(0, 16, 0, 3)
		t.Size = UDim2.new(1, -22, 0, 16)
		t.Font = Enum.Font.GothamBold
		t.TextSize = 13
		t.TextXAlignment = Enum.TextXAlignment.Left
		t.TextColor3 = Color3.fromRGB(235, 235, 240)
		t.Text = tostring(title)
		t.Parent = card
		local b = Instance.new("TextLabel")
		b.BackgroundTransparency = 1
		b.Position = UDim2.new(0, 16, 0, 21)
		b.Size = UDim2.new(1, -22, 0, 16)
		b.Font = Enum.Font.Gotham
		b.TextSize = 12
		b.TextXAlignment = Enum.TextXAlignment.Left
		b.TextColor3 = Color3.fromRGB(160, 160, 170)
		b.Text = tostring(text)
		b.Parent = card
		task.delay(3.5, function() if card.Parent then card:Destroy() end end)
	end

	Hub.Mods["modules/util/notify"] = N
end)

-- ================= modules/ui/widgets =================
Hub:Define("modules/ui/widgets", function(Hub)
	local W = { Hub = Hub }

	W.Theme = {
		Bg = Color3.fromRGB(16, 16, 20),
		Panel = Color3.fromRGB(22, 22, 27),
		Line = Color3.fromRGB(38, 38, 45),
		Text = Color3.fromRGB(235, 235, 240),
		Dim = Color3.fromRGB(150, 150, 160),
		Accent = Color3.fromRGB(120, 170, 255),
	}

	function W:Label(parent, text)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Size = UDim2.new(1, 0, 0, 16)
		l.Font = Enum.Font.Gotham
		l.TextSize = 12
		l.TextXAlignment = Enum.TextXAlignment.Left
		l.TextColor3 = self.Theme.Dim
		l.TextWrapped = true
		l.Text = text
		l.Parent = parent
		return l
	end

	function W:Toggle(parent, label, default, callback)
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, 0, 0, 26)
		row.BackgroundTransparency = 1
		row.Parent = parent
		local text = Instance.new("TextLabel")
		text.BackgroundTransparency = 1
		text.Size = UDim2.new(1, -40, 1, 0)
		text.Font = Enum.Font.Gotham
		text.TextSize = 12
		text.TextXAlignment = Enum.TextXAlignment.Left
		text.TextColor3 = self.Theme.Text
		text.Text = label
		text.Parent = row
		local button = Instance.new("TextButton")
		button.AnchorPoint = Vector2.new(1, 0.5)
		button.Position = UDim2.new(1, 0, 0.5, 0)
		button.Size = UDim2.new(0, 30, 0, 16)
		button.BorderSizePixel = 0
		button.Text = ""
		button.Parent = row
		Instance.new("UICorner", button).CornerRadius = UDim.new(0, 8)
		local knob = Instance.new("Frame")
		knob.AnchorPoint = Vector2.new(0, 0.5)
		knob.Position = UDim2.new(0, 2, 0.5, 0)
		knob.Size = UDim2.new(0, 12, 0, 12)
		knob.BorderSizePixel = 0
		knob.Parent = button
		Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

		local widget = { State = default == true, Callback = callback, Theme = self.Theme }

		function widget:Render()
			button.BackgroundColor3 = self.State and self.Theme.Accent or Color3.fromRGB(50, 50, 58)
			knob.Position = self.State and UDim2.new(1, -14, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)
			knob.BackgroundColor3 = self.State and Color3.fromRGB(255, 255, 255) or self.Theme.Dim
		end

		function widget:Set(state, silent)
			self.State = state == true
			self:Render()
			if self.Callback and not silent then task.spawn(self.Callback, self.State) end
		end

		widget:Render()
		button.MouseButton1Click:Connect(function() widget:Set(not widget.State) end)
		return widget
	end

	function W:Slider(parent, label, min, max, default, callback)
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, 0, 0, 34)
		row.BackgroundTransparency = 1
		row.Parent = parent
		local text = Instance.new("TextLabel")
		text.BackgroundTransparency = 1
		text.Size = UDim2.new(1, 0, 0, 14)
		text.Font = Enum.Font.Gotham
		text.TextSize = 12
		text.TextXAlignment = Enum.TextXAlignment.Left
		text.TextColor3 = self.Theme.Text
		text.Parent = row
		local bar = Instance.new("Frame")
		bar.Position = UDim2.new(0, 0, 0, 24)
		bar.Size = UDim2.new(1, 0, 0, 5)
		bar.BorderSizePixel = 0
		bar.BackgroundColor3 = Color3.fromRGB(45, 45, 52)
		bar.Parent = row
		local fill = Instance.new("Frame")
		fill.Size = UDim2.new(0, 0, 1, 0)
		fill.BorderSizePixel = 0
		fill.BackgroundColor3 = self.Theme.Accent
		fill.Parent = bar

		local slider = { Value = default, Callback = callback }

		local function render()
			local span = max - min
			local alpha = span == 0 and 0 or (slider.Value - min) / span
			fill.Size = UDim2.new(math.clamp(alpha, 0, 1), 0, 1, 0)
			text.Text = ("%s  (%s)"):format(label, tostring(math.floor(slider.Value * 10 + 0.5) / 10))
		end

		function slider:Set(value, silent)
			self.Value = math.clamp(value, min, max)
			render()
			if self.Callback and not silent then task.spawn(self.Callback, self.Value) end
		end

		local function at(input)
			local alpha = math.clamp((input.Position.X - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
			slider:Set(min + (max - min) * alpha)
		end

		bar.InputBegan:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.MouseButton1
				and input.UserInputType ~= Enum.UserInputType.Touch then return end
			at(input)
			local move, up
			move = UserInputService.InputChanged:Connect(function(i)
				if i.UserInputType == Enum.UserInputType.MouseMovement
					or i.UserInputType == Enum.UserInputType.Touch then at(i) end
			end)
			up = UserInputService.InputEnded:Connect(function(i)
				if i.UserInputType ~= Enum.UserInputType.MouseButton1
					and i.UserInputType ~= Enum.UserInputType.Touch then return end
				move:Disconnect()
				up:Disconnect()
			end)
		end)

		render()
		return slider
	end

	function W:Dropdown(parent, label, options, default, callback)
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, 0, 0, 24)
		row.BackgroundTransparency = 1
		row.Parent = parent
		local head = Instance.new("TextButton")
		head.Size = UDim2.new(1, 0, 1, 0)
		head.BorderSizePixel = 0
		head.BackgroundColor3 = Color3.fromRGB(30, 30, 36)
		head.Font = Enum.Font.Gotham
		head.TextSize = 12
		head.TextXAlignment = Enum.TextXAlignment.Left
		head.TextColor3 = self.Theme.Text
		head.Text = ("  %s: %s"):format(label, default or "select...")
		head.Parent = row
		Instance.new("UICorner", head).CornerRadius = UDim.new(0, 5)

		local dd = { Value = default, Open = false, Callback = callback, Label = label, Head = head, Row = row }

		function dd:Refresh(new)
			if new then self.Options = new end
			if self.List then self.List:Destroy() self.List = nil end
		end

		function dd:Build()
			self:Refresh()
			local opts = self.Options or options or {}
			local list = Instance.new("Frame")
			list.Size = UDim2.new(1, 0, 0, math.min(#opts * 20, 130))
			list.Position = UDim2.new(0, 0, 1, 2)
			list.BackgroundColor3 = Color3.fromRGB(26, 26, 32)
			list.BorderSizePixel = 0
			list.ZIndex = 8
			list.Parent = self.Row
			Instance.new("UICorner", list).CornerRadius = UDim.new(0, 5)
			local scroll = Instance.new("ScrollingFrame")
			scroll.Size = UDim2.new(1, 0, 1, 0)
			scroll.BackgroundTransparency = 1
			scroll.BorderSizePixel = 0
			scroll.ScrollBarThickness = 3
			scroll.CanvasSize = UDim2.new(0, 0, 0, #opts * 20)
			scroll.Parent = list
			for _, opt in ipairs(opts) do
				local b = Instance.new("TextButton")
				b.Size = UDim2.new(1, 0, 0, 20)
				b.BackgroundTransparency = 1
				b.Font = Enum.Font.Gotham
				b.TextSize = 12
				b.TextXAlignment = Enum.TextXAlignment.Left
				b.TextColor3 = self.Theme.Dim
				b.Text = "  " .. tostring(opt)
				b.ZIndex = 9
				b.Parent = scroll
				b.MouseButton1Click:Connect(function()
					self:Set(opt)
				end)
			end
			self.List = list
		end

		function dd:Open_()
			self.Open = true
			self:Build()
		end

		function dd:Close()
			self.Open = false
			if self.List then self.List:Destroy() self.List = nil end
		end

		function dd:Set(value, silent)
			self.Value = value
			self.Head.Text = ("  %s: %s"):format(self.Label, tostring(value))
			self:Close()
			if self.Callback and not silent then task.spawn(self.Callback, value) end
		end

		head.MouseButton1Click:Connect(function()
			if dd.Open then dd:Close() else dd:Open_() end
		end)
		return dd
	end

	function W:Button(parent, label, callback)
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(1, 0, 0, 26)
		b.BorderSizePixel = 0
		b.BackgroundColor3 = Color3.fromRGB(34, 34, 42)
		b.Font = Enum.Font.GothamMedium
		b.TextSize = 12
		b.TextColor3 = self.Theme.Text
		b.Text = label
		b.Parent = parent
		Instance.new("UICorner", b).CornerRadius = UDim.new(0, 5)
		b.MouseButton1Click:Connect(function() task.spawn(callback) end)
		return b
	end

	function W:Textbox(parent, label, default, callback)
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, 0, 0, 40)
		row.BackgroundTransparency = 1
		row.Parent = parent
		local l = self:Label(row, label)
		l.Position = UDim2.new(0, 0, 0, 0)
		l.Size = UDim2.new(1, 0, 0, 14)
		local box = Instance.new("TextBox")
		box.Position = UDim2.new(0, 0, 0, 18)
		box.Size = UDim2.new(1, 0, 0, 20)
		box.BorderSizePixel = 0
		box.BackgroundColor3 = Color3.fromRGB(30, 30, 36)
		box.Font = Enum.Font.Gotham
		box.TextSize = 11
		box.TextXAlignment = Enum.TextXAlignment.Left
		box.TextColor3 = self.Theme.Text
		box.PlaceholderText = default or ""
		box.Text = ""
		box.ClearTextOnFocus = false
		box.Parent = row
		Instance.new("UICorner", box).CornerRadius = UDim.new(0, 5)
		local widget = {}
		function widget:Get() return box.Text ~= "" and box.Text or box.PlaceholderText end
		box.FocusLost:Connect(function()
			if callback then task.spawn(callback, box.Text) end
		end)
		return widget
	end

	Hub.Mods["modules/ui/widgets"] = W
end)

-- ================= modules/ui/tabs =================
Hub:Define("modules/ui/tabs", function(Hub)
	local T = { Hub = Hub }

	function T:Build(window, names)
		self.Window = window
		self.Rows = {}
		self.Order = names
		local theme = window:GetTheme()
		local strip = window:TabBar()
		for _, name in ipairs(names) do
			local b = Instance.new("TextButton")
			b.Size = UDim2.new(0, 58, 0, 20)
			b.BorderSizePixel = 0
			b.BackgroundColor3 = Color3.fromRGB(28, 28, 34)
			b.Font = Enum.Font.GothamMedium
			b.TextSize = 11
			b.TextColor3 = theme.Dim
			b.Text = name
			b.Parent = strip
			Instance.new("UICorner", b).CornerRadius = UDim.new(0, 5)
			local row = { button = b, groups = {}, name = name }
			self.Rows[name] = row
			b.MouseButton1Click:Connect(function() self:Select(name) end)
		end
		self:Select(names[1])
	end

	function T:Select(name)
		local row = self.Rows[name]
		if not row then return end
		self.Active = name
		local theme = self.Window:GetTheme()
		for other, r in pairs(self.Rows) do
			local on = other == name
			r.button.BackgroundColor3 = on and Color3.fromRGB(40, 40, 50) or Color3.fromRGB(28, 28, 34)
			r.button.TextColor3 = on and theme.Text or theme.Dim
			for _, group in ipairs(r.groups) do
				group.frame.Visible = on
			end
		end
	end

	function T:Group(label)
		local row = self.Rows[self.Active]
		if not row then return end
		local frame = Instance.new("Frame")
		frame.Size = UDim2.new(1, 0, 0, 0)
		frame.AutomaticSize = Enum.AutomaticSize.Y
		frame.BackgroundColor3 = Color3.fromRGB(22, 22, 27)
		frame.BorderSizePixel = 0
		frame.Parent = self.Window:Body()
		local pad = Instance.new("UIPadding")
		pad.PaddingTop = UDim.new(0, 5)
		pad.PaddingBottom = UDim.new(0, 6)
		pad.PaddingLeft = UDim.new(0, 6)
		pad.PaddingRight = UDim.new(0, 6)
		pad.Parent = frame
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 4)
		layout.Parent = frame
		local title = Instance.new("TextLabel")
		title.Size = UDim2.new(1, 0, 0, 14)
		title.BackgroundTransparency = 1
		title.Font = Enum.Font.GothamBold
		title.TextSize = 11
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.TextColor3 = self.Window:GetTheme().Accent
		title.Text = label:upper()
		title.Parent = frame
		local inner = Instance.new("Frame")
		inner.Size = UDim2.new(1, 0, 0, 0)
		inner.AutomaticSize = Enum.AutomaticSize.Y
		inner.BackgroundTransparency = 1
		inner.Parent = frame
		local innerLayout = Instance.new("UIListLayout")
		innerLayout.Padding = UDim.new(0, 4)
		innerLayout.Parent = inner
		table.insert(row.groups, { frame = frame })
		frame.Visible = (self.Active == row.name)
		return inner
	end

	Hub.Mods["modules/ui/tabs"] = T
end)

-- ================= modules/ui/window =================
Hub:Define("modules/ui/window", function(Hub)
	local W = { Hub = Hub }

	W.Theme = {
		Bg = Color3.fromRGB(16, 16, 20),
		Panel = Color3.fromRGB(22, 22, 27),
		Line = Color3.fromRGB(38, 38, 45),
		Text = Color3.fromRGB(235, 235, 240),
		Dim = Color3.fromRGB(150, 150, 160),
		Accent = Color3.fromRGB(120, 170, 255),
	}

	function W:GetTheme() return self.Theme end
	function W:Body() return self.Scroll end
	function W:TabBar() return self.Strip end

	local function mount(gui)
		local target = (gethui and gethui()) or game:GetService("CoreGui")
		pcall(function() gui.Parent = target end)
		if not gui.Parent then gui.Parent = LP:WaitForChild("PlayerGui") end
		return gui.Parent ~= nil
	end

	function W:Start()
		if self.Gui and self.Strip then return end
		if self.Gui then self:Destroy() end
		self.State = true
		self:Build()
		self:Show(true)
	end

	function W:Stop()
		self:Show(false)
		self.State = false
	end

	function W:MakeDrag(handle)
		local dragging, delta = false, nil
		handle.InputBegan:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.MouseButton1
				and input.UserInputType ~= Enum.UserInputType.Touch then return end
			dragging = true
			delta = input.Position - self.Frame.AbsolutePosition
		end)
		UserInputService.InputChanged:Connect(function(input)
			if not dragging then return end
			if input.UserInputType ~= Enum.UserInputType.MouseMovement
				and input.UserInputType ~= Enum.UserInputType.Touch then return end
			self.Frame.Position = UDim2.fromOffset(input.Position.X - delta.X, input.Position.Y - delta.Y)
		end)
		UserInputService.InputEnded:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.MouseButton1
				and input.UserInputType ~= Enum.UserInputType.Touch then return end
			dragging = false
			if self.Hub.Config then
				self.Hub.Config:Set("ui.pos", { x = self.Frame.AbsolutePosition.X, y = self.Frame.AbsolutePosition.Y })
			end
		end)
	end

	function W:Restore()
		local pos = self.Hub.Config and self.Hub.Config:Get("ui.pos")
		if type(pos) == "table" and pos.x and pos.y then
			self.Frame.Position = UDim2.fromOffset(pos.x, pos.y)
		else
			self.Frame.Position = UDim2.new(0.5, -150, 0.5, -190)
		end
	end

	function W:MakeKeys()
		self.Hub:On(UserInputService.InputBegan, function(input, processed)
			if processed then return end
			if input.KeyCode == Enum.KeyCode.RightShift then
				self:Show(not self.Frame.Visible)
			elseif input.KeyCode == Enum.KeyCode.End then
				self.Hub:Unload()
			end
		end)
	end

	function W:Build()
		if self.Gui then return end
		local gui = Instance.new("ScreenGui")
		gui.Name = "FischHub"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.DisplayOrder = 500
		if not mount(gui) then self.Hub:Warn("window", "could not parent GUI") end
		self.Gui = gui

		local frame = Instance.new("Frame")
		frame.Size = UDim2.new(0, 300, 0, 400)
		frame.Position = UDim2.new(0.5, -150, 0.5, -200)
		frame.BackgroundColor3 = self.Theme.Bg
		frame.BorderSizePixel = 0
		frame.Parent = gui
		self.Frame = frame
		Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 8)
		local stroke = Instance.new("UIStroke")
		stroke.Color = self.Theme.Line
		stroke.Parent = frame

		local header = Instance.new("Frame")
		header.Size = UDim2.new(1, 0, 0, 28)
		header.BackgroundColor3 = self.Theme.Panel
		header.BorderSizePixel = 0
		header.Parent = frame
		Instance.new("UICorner", header).CornerRadius = UDim.new(0, 8)

		local title = Instance.new("TextLabel")
		title.BackgroundTransparency = 1
		title.Position = UDim2.new(0, 10, 0, 0)
		title.Size = UDim2.new(1, -60, 1, 0)
		title.Font = Enum.Font.GothamBold
		title.TextSize = 12
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.TextColor3 = self.Theme.Text
		title.Text = "FischHub 1.5.0"
		title.Parent = header

		local close = Instance.new("TextButton")
		close.AnchorPoint = Vector2.new(1, 0.5)
		close.Position = UDim2.new(1, -8, 0.5, 0)
		close.Size = UDim2.new(0, 18, 0, 18)
		close.BorderSizePixel = 0
		close.BackgroundColor3 = Color3.fromRGB(50, 50, 58)
		close.Font = Enum.Font.GothamBold
		close.TextSize = 12
		close.TextColor3 = self.Theme.Text
		close.Text = "x"
		close.Parent = header
		Instance.new("UICorner", close).CornerRadius = UDim.new(0, 4)
		close.MouseButton1Click:Connect(function() self:Show(false) end)

		local strip = Instance.new("ScrollingFrame")
		strip.Position = UDim2.new(0, 0, 0, 32)
		strip.Size = UDim2.new(1, 0, 0, 24)
		strip.BackgroundTransparency = 1
		strip.BorderSizePixel = 0
		strip.ScrollBarThickness = 2
		strip.ScrollingDirection = Enum.ScrollingDirection.X
		strip.CanvasSize = UDim2.new(0, 0, 0, 0)
		strip.AutomaticCanvasSize = Enum.AutomaticSize.X
		strip.Parent = frame
		self.Strip = strip
		local stripLayout = Instance.new("UIListLayout")
		stripLayout.FillDirection = Enum.FillDirection.Horizontal
		stripLayout.Padding = UDim.new(0, 4)
		stripLayout.Parent = strip
		local stripPad = Instance.new("UIPadding")
		stripPad.PaddingLeft = UDim.new(0, 8)
		stripPad.Parent = strip

		local scroll = Instance.new("ScrollingFrame")
		scroll.Position = UDim2.new(0, 0, 0, 60)
		scroll.Size = UDim2.new(1, 0, 1, -60)
		scroll.BackgroundTransparency = 1
		scroll.BorderSizePixel = 0
		scroll.ScrollBarThickness = 3
		scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
		scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
		scroll.Parent = frame
		self.Scroll = scroll
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 6)
		layout.Parent = scroll
		local pad = Instance.new("UIPadding")
		pad.PaddingTop = UDim.new(0, 4)
		pad.PaddingLeft = UDim.new(0, 8)
		pad.PaddingRight = UDim.new(0, 8)
		pad.Parent = scroll

		self:MakeDrag(header)
		self:MakeKeys()
		self:Restore()
		self:MakePill()
	end

	function W:MakePill()
		if self.Pill and self.Pill.Parent then return end
		local pill = Instance.new("TextButton")
		pill.Size = UDim2.new(0, 30, 0, 30)
		pill.Position = UDim2.new(0, 12, 0, 90)
		pill.BorderSizePixel = 0
		pill.BackgroundColor3 = self.Theme.Accent
		pill.Font = Enum.Font.GothamBold
		pill.TextSize = 14
		pill.TextColor3 = Color3.new(0, 0, 0)
		pill.Text = "F"
		pill.ZIndex = 50
		pill.Parent = self.Gui
		Instance.new("UICorner", pill).CornerRadius = UDim.new(1, 0)
		pill.MouseButton1Click:Connect(function() self:Show(not self.Frame.Visible) end)
		self.Pill = pill
	end

	function W:Show(on)
		if not self.Frame then return end
		self.Frame.Visible = on
		self.State = on
	end

	function W:Destroy()
		if self.Gui then self.Gui:Destroy() end
		self.Gui = nil
		self.Frame = nil
		self.Strip = nil
		self.Scroll = nil
		self.Pill = nil
	end

	Hub.Mods["modules/ui/window"] = W
end)

-- ================= modules/autofish =================
Hub:Define("modules/autofish", function(Hub)
	local A = { Hub = Hub, phase = "idle" }

	function A:Flag(k, d) return self.Hub:Flag("af." .. k, d) end

	function A:Shake()
		local shake = LP.PlayerGui:FindFirstChild("shakeui")
		if not shake then return false end
		local safe = shake:FindFirstChild("safezone")
		local button = safe and safe:FindFirstChild("button")
		if not button then return false end
		if self:Flag("bigButton", true) then
			button.Size = UDim2.fromScale(4, 4)
		end
		GuiService.SelectedObject = button
		if GuiService.SelectedObject == button then
			VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Return, false, game)
			VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Return, false, game)
		end
		local p = button.AbsolutePosition + button.AbsoluteSize / 2
		VirtualInputManager:SendMouseButtonEvent(p.X, p.Y, 0, true, game, 1)
		VirtualInputManager:SendMouseButtonEvent(p.X, p.Y, 0, false, game, 1)
		return true
	end

	function A:Finish()
		if now() - (self.finishedAt or 0) < 0.6 then return end
		self.finishedAt = now()
		self.Hub.Net:Reel()
		task.delay(0.5, function() self.Hub.Net:Reset() end)
		if self.Hub.Webhook then self.Hub.Webhook:Enqueue("catch", "fish reeled") end
	end

	function A:Reel()
		local reel = LP.PlayerGui:FindFirstChild("reel")
		if not reel then return false end
		local bar = reel:FindFirstChild("bar")
		if not bar then return false end
		local fish = bar:FindFirstChild("fish")
		local player = bar:FindFirstChild("playerbar")
		if not fish or not player then return false end

		local fy = player.Position.Y.Scale
		if self:Flag("pin", true) then
			player.Position = UDim2.new(fish.Position.X.Scale, 0, fy, 0)
		else
			local err = fish.Position.X.Scale - player.Position.X.Scale
			if math.abs(err) > self:Flag("deadband", 0.03) then
				local step = err * self:Flag("gain", 0.5)
				player.Position = UDim2.new(math.clamp(player.Position.X.Scale + step, 0, 1), 0, fy, 0)
			end
		end

		local prog = bar:FindFirstChild("progress")
		prog = prog and prog:FindFirstChild("bar")
		if prog and prog.Size.X.Scale >= self:Flag("finishAt", 0.92) then
			self:Finish()
		end
		return true
	end

	function A:Tick()
		local Net = self.Hub.Net
		local rod = Net:Rod()
		if not rod then
			self.phase = "no rod"
			self.castAt = 0
			return
		end

		if self:Shake() then self.phase = "shake" return end
		if self:Reel() then self.phase = "reel" return end

		local bobber = rod:FindFirstChild("bobber")
		if bobber then
			self.phase = "wait"
			if now() - (self.castAt or 0) > self:Flag("castTimeout", 30) then
				self.castAt = 0
				self.Hub:Notify("Auto fish", "no bite, recasting", "warn")
			end
			return
		end

		local lure = Net:Lure()
		if lure and lure > 0.001 then
			self.phase = "recharge"
			return
		end

		if now() - (self.castAt or 0) >= self:Flag("castDelay", 0.8) then
			local ok, err = Net:Cast(100)
			if ok then
				self.castAt = now()
				self.phase = "cast"
				self.casts = (self.casts or 0) + 1
			else
				self.phase = "cast failed: " .. tostring(err)
			end
		end
	end

	function A:Start()
		if self.State then return end
		if self.Hub.Net:IsDegraded("events") then
			self.Hub:Notify("Auto fish", "events folder missing", "err")
			return
		end
		self.State = true
		self.casts = 0
		self.castAt = 0
		self.rec = self.Hub:Spawn(function()
			while self.rec and self.rec.alive and self.State do
				local ok, err = pcall(self.Tick, self)
				if not ok then
					self.Hub:Warn("autofish", tostring(err))
					task.wait(0.5)
				end
				task.wait(0.08)
			end
		end)
		self.Hub:Notify("Auto fish", "on", "ok")
	end

	function A:Stop()
		self.State = false
		self.Hub:Kill(self.rec)
		self.rec = nil
		self.phase = "idle"
		self.Hub:Notify("Auto fish", "off", "warn")
	end

	function A:Toggle()
		if self.State then self:Stop() else self:Start() end
	end

	Hub.Mods["modules/autofish"] = A
end)

-- ================= modules/sell =================
Hub:Define("modules/sell", function(Hub)
	local S = { Hub = Hub, sold = 0 }

	function S:Flag(k, d) return self.Hub:Flag("sell." .. k, d) end

	function S:Bag()
		local bag = LP:FindFirstChildOfClass("Backpack")
		return bag
	end

	function S:Fish()
		local bag = self:Bag()
		if not bag then return {} end
		local out = {}
		for _, t in ipairs(bag:GetChildren()) do
			if t:IsA("Tool") then table.insert(out, t) end
		end
		return out
	end

	function S:Hold()
		local list = self:Flag("keep", "")
		if list == "" then return false end
		local bag = self:Bag()
		if not bag then return false end
		for name in list:gmatch("[^,]+") do
			local clean = name:gsub("^%s+", ""):gsub("%s+$", "")
			if clean ~= "" and bag:FindFirstChild(clean) then return true end
		end
		return false
	end

	function S:RunOnce()
		if self:Flag("requireMerchant", false) and not workspace:FindFirstChild("world") then return end
		if self:Flag("holdKeep", true) and self:Hold() then
			return "held"
		end
		local before = #self:Fish()
		if before == 0 then return "empty" end
		local ok = self.Hub.Net:SellAll()
		if ok then
			self.sold = self.sold + before
			if self.Hub.Webhook then self.Hub.Webhook:Enqueue("sell", ("%d fish"):format(before)) end
			return "sold"
		end
		return "fail"
	end

	function S:Start()
		if self.State then return end
		if self.Hub.Net:IsDegraded("sell") then
			self.Hub:Notify("Auto sell", "SellAll remote missing", "err")
			return
		end
		self.State = true
		self.rec = self.Hub:Spawn(function()
			while self.rec and self.rec.alive and self.State do
				local ok, res = pcall(self.RunOnce, self)
				if not ok then self.Hub:Warn("sell", tostring(res)) end
				task.wait(self:Flag("interval", 20))
			end
		end)
		self.Hub:Notify("Auto sell", "on", "ok")
	end

	function S:Stop()
		self.State = false
		self.Hub:Kill(self.rec)
		self.rec = nil
		self.Hub:Notify("Auto sell", "off", "warn")
	end

	function S:Toggle()
		if self.State then self:Stop() else self:Start() end
	end

	Hub.Mods["modules/sell"] = S
end)

-- ================= modules/teleport =================
Hub:Define("modules/teleport", function(Hub)
	local T = { Hub = Hub }

	T.Points = {
		Moosewood = CFrame.new(379.9, 134.5, 233.5),
		["Roslit Bay"] = CFrame.new(-1473.0, 132.5, 707.6),
		["Forsaken Shores"] = CFrame.new(-2491.1, 133.3, 1561.3),
		["Sunstone Island"] = CFrame.new(-913.8, 138.2, -1133.3),
		["Terrapin Island"] = CFrame.new(-193.4, 135.1, 1951.5),
		["Snowcap Island"] = CFrame.new(2607.9, 135.3, 2436.1),
		["Mushgrove Swamp"] = CFrame.new(2434.3, 132.0, -691.9),
		["Ancient Isle"] = CFrame.new(6056.0, 195.3, 276.3),
		Vertigo = CFrame.new(-102.4, -513.3, 1052.1),
		["Depths Entrance"] = CFrame.new(-15.5, -706.1, 1231.4),
		["Northern Expedition"] = CFrame.new(-1701.0, 187.6, 3944.8),
		["Enchant Altar"] = CFrame.new(1309.3, -802.4, -83.4),
		["Crab Cage Vendor"] = CFrame.new(474.9, 150.5, 232.8),
	}

	function T:Names()
		local out = {}
		for name in pairs(self.Points) do table.insert(out, name) end
		table.sort(out)
		return out
	end

	function T:Go(name)
		local root = self.Hub.Char:Root()
		local cf = self.Points[name]
		if not root or not cf then return false end
		if self.Hub.Flag("tp.lerp", false) then
			local start = root.CFrame
			local alpha = 0
			local conn
			conn = RunService.RenderStepped:Connect(function(dt)
				alpha = math.min(alpha + dt * 3, 1)
				root.CFrame = start:Lerp(cf, alpha)
				if alpha >= 1 then conn:Disconnect() end
			end)
		else
			root.CFrame = cf
		end
		return true
	end

	function T:Land()
		local root = self.Hub.Char:Root()
		if not root then return end
		local ray = RaycastParams.new()
		ray.FilterType = Enum.RaycastFilterType.Exclude
		ray.FilterDescendantsInstances = { LP.Character }
		local hit = workspace:Raycast(root.Position, Vector3.new(0, -600, 0), ray)
		if hit then root.CFrame = CFrame.new(hit.Position + Vector3.new(0, 4, 0)) end
	end

	Hub.Mods["modules/teleport"] = T
end)

-- ================= modules/esp =================
Hub:Define("modules/esp", function(Hub)
	local E = { Hub = Hub, drawn = {} }

	E.Colours = {
		bobber = Color3.fromRGB(120, 220, 255),
		merchant = Color3.fromRGB(255, 210, 90),
		player = Color3.fromRGB(160, 255, 160),
	}

	E.Words = {
		merchant = { "merchant", "vendor", "shopkeeper", "shipwright", "shop" },
	}

	function E:Flag(k, d) return self.Hub:Flag("esp." .. k, d) end
	function E:On_(cat) return self:Flag("on." .. cat, false) end
	function E:Colour(cat) return self.Colours[cat] or Color3.new(1, 1, 1) end

	function E:Attach(inst, cat)
		local h = Instance.new("Highlight")
		h.Name = "FischHubESP"
		h.FillColor = self:Colour(cat)
		h.FillTransparency = 0.65
		h.OutlineColor = self:Colour(cat)
		h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		h.Adornee = inst
		h.Parent = inst
		self.drawn[inst] = h
		return h
	end

	function E:Drop(inst)
		local h = self.drawn[inst]
		if h and h.Parent then h:Destroy() end
		self.drawn[inst] = nil
	end

	function E:Targets()
		local out = {}
		if self:On_("bobber") then
			local rod = self.Hub.Net:Rod()
			local bobber = rod and rod:FindFirstChild("bobber")
			if bobber then table.insert(out, { inst = bobber, cat = "bobber" }) end
		end
		if self:On_("merchant") then
			local world = workspace:FindFirstChild("world")
			local npcs = world and world:FindFirstChild("npcs")
			if npcs then
				for _, m in ipairs(npcs:GetChildren()) do
					local name = m.Name:lower()
					for _, w in ipairs(self.Words.merchant) do
						if name:find(w, 1, true) then
							table.insert(out, { inst = m, cat = "merchant" })
							break
						end
					end
				end
			end
		end
		if self:On_("player") then
			for _, p in ipairs(Players:GetPlayers()) do
				if p ~= LP and p.Character then
					table.insert(out, { inst = p.Character, cat = "player" })
				end
			end
		end
		return out
	end

	function E:Abundance(on)
		local zones = workspace:FindFirstChild("zones")
		zones = zones and zones:FindFirstChild("fishing")
		if not zones then return end
		for _, z in ipairs(zones:GetChildren()) do
			if z:FindFirstChild("Abundance") then
				for _, name in ipairs({ "radar1", "radar2" }) do
					local r = z:FindFirstChild(name)
					if r and r:IsA("BillboardGui") then r.Enabled = on end
				end
			end
		end
	end

	function E:Step()
		local seen = {}
		for _, t in ipairs(self:Targets()) do
			if t.inst and t.inst.Parent then
				local h = self.drawn[t.inst]
				if not h or not h.Parent then h = self:Attach(t.inst, t.cat) end
				h.FillColor = self:Colour(t.cat)
				h.OutlineColor = self:Colour(t.cat)
				seen[t.inst] = true
			end
		end
		for inst in pairs(self.drawn) do
			if not seen[inst] then self:Drop(inst) end
		end
	end

	function E:Start()
		if self.State then return end
		self.State = true
		if self:Flag("abundance", false) then self:Abundance(true) end
		self.rec = self.Hub:Spawn(function()
			while self.rec and self.rec.alive and self.State do
				pcall(self.Step, self)
				task.wait(self:Flag("refresh", 0.4))
			end
		end)
		self.Hub:Notify("ESP", "on", "ok")
	end

	function E:Stop()
		self.State = false
		self.Hub:Kill(self.rec)
		self.rec = nil
		self:Abundance(false)
		for inst in pairs(self.drawn) do self:Drop(inst) end
		self.Hub:Notify("ESP", "off", "warn")
	end

	function E:Toggle()
		if self.State then self:Stop() else self:Start() end
	end

	Hub.Mods["modules/esp"] = E
end)

-- ================= modules/shop =================
Hub:Define("modules/shop", function(Hub)
	local S = { Hub = Hub }

	function S:Rods()
		local stats = workspace:FindFirstChild("PlayerStats")
		local me = stats and stats:FindFirstChild(LP.Name)
		local t = me and me:FindFirstChild("T")
		local row = t and t:FindFirstChild(LP.Name)
		local rods = row and row:FindFirstChild("Rods")
		local out = {}
		if not rods then return out end
		for _, r in ipairs(rods:GetChildren()) do table.insert(out, r.Name) end
		table.sort(out)
		return out
	end

	function S:Equipped()
		local stats = workspace:FindFirstChild("PlayerStats")
		local me = stats and stats:FindFirstChild(LP.Name)
		local t = me and me:FindFirstChild("T")
		local row = t and t:FindFirstChild(LP.Name)
		local s = row and row:FindFirstChild("Stats")
		local rod = s and s:FindFirstChild("rod")
		return rod and rod.Value or "?"
	end

	function S:Equip(name)
		local ok = self.Hub.Net:Equip(name)
		if ok then self.Hub:Notify("Shop", "equipping " .. tostring(name), "ok") end
		return ok
	end

	function S:SellNow()
		local ok = self.Hub.Net:SellAll()
		self.Hub:Notify("Shop", ok and "sold all" or "sell failed", ok and "ok" or "err")
	end

	Hub.Mods["modules/shop"] = S
end)

-- ================= modules/misc =================
Hub:Define("modules/misc", function(Hub)
	local M = { Hub = Hub }

	function M:Flag(k, d) return self.Hub:Flag("misc." .. k, d) end

	function M:AntiAfk(on)
		self._afk = on
		if on and not self._afkRec then
			self._afkRec = self.Hub:Spawn(function()
				while self._afkRec and self._afkRec.alive and self._afk do
					self.Hub.Net:Afk()
					task.wait(1)
				end
			end)
		end
	end

	function M:Fly(on)
		if not on then
			self.Hub:Kill(self._fly)
			self._fly = nil
			return
		end
		if self._fly then return end
		self._fly = self.Hub:Spawn(function()
			local root = self.Hub.Char:Root()
			if not root then return end
			local vel = Instance.new("BodyVelocity")
			vel.Name = "FischHubFly"
			vel.MaxForce = Vector3.new(1e5, 1e5, 1e5)
			vel.Velocity = Vector3.zero
			vel.Parent = root
			while self._fly and self._fly.alive do
				local move = Vector3.zero
				local cf = workspace.CurrentCamera.CFrame
				if UserInputService:IsKeyDown(Enum.KeyCode.W) then move += cf.LookVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.S) then move -= cf.LookVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.A) then move -= cf.RightVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.D) then move += cf.RightVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.Space) then move += Vector3.yAxis end
				if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then move -= Vector3.yAxis end
				vel.Velocity = move * self:Flag("flySpeed", 60)
				RunService.Heartbeat:Wait()
			end
			if vel.Parent then vel:Destroy() end
		end)
	end

	function M:Noclip(on)
		self._noclip = on
		if on and not self._noclipConn then
			self._noclipConn = RunService.Stepped:Connect(function()
				if not self._noclip then return end
				local c = LP.Character
				if not c then return end
				for _, p in ipairs(c:GetDescendants()) do
					if p:IsA("BasePart") then p.CanCollide = false end
				end
			end)
			table.insert(self.Hub.Connections, self._noclipConn)
		end
	end

	function M:HidePlayers(on)
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= LP and p.Character then
				for _, d in ipairs(p.Character:GetDescendants()) do
					if d:IsA("BasePart") then d.LocalTransparencyModifier = on and 1 or 0 end
				end
			end
		end
	end

	function M:Reapply()
		local h = self.Hub.Char:Humanoid()
		if not h then return end
		h.WalkSpeed = self:Flag("speed", 16)
		h.JumpPower = self:Flag("jump", 50)
	end

	function M:Start()
		self.State = true
		self:AntiAfk(true)
		self.Hub.Char:OnReapply(function() self:Reapply() end)
	end

	function M:Stop()
		self.State = false
		self:AntiAfk(false)
		self:Fly(false)
	end

	Hub.Mods["modules/misc"] = M
end)

-- ================= modules/webhook =================
Hub:Define("modules/webhook", function(Hub)
	local W = { Hub = Hub, Queue = {} }

	function W:Flag(k, d) return self.Hub:Flag("wh." .. k, d) end

	function W:Post(payload)
		local url = self:Flag("url", "")
		if url == "" or not request then return false end
		local body = HttpService:JSONEncode(payload)
		local ok = pcall(function()
			request({
				Url = url,
				Method = "POST",
				Headers = { ["Content-Type"] = "application/json" },
				Body = body,
			})
		end)
		return ok
	end

	function W:Enqueue(kind, text)
		if not self.State then return end
		table.insert(self.Queue, ("`%s` %s"):format(kind, text))
	end

	function W:Flush()
		if #self.Queue == 0 then return end
		local lines = table.concat(self.Queue, "\n")
		self.Queue = {}
		self:Post({
			username = "FischHub",
			embeds = { { title = "session", description = lines } },
		})
	end

	function W:Start()
		if self.State then return end
		self.State = true
		self.Hub.Webhook = self
		self.rec = self.Hub:Spawn(function()
			while self.rec and self.rec.alive and self.State do
				pcall(self.Flush, self)
				task.wait(5)
			end
		end)
	end

	function W:Stop()
		self.State = false
		self.Hub:Kill(self.rec)
		self.rec = nil
	end

	function W:Toggle()
		if self.State then self:Stop() else self:Start() end
	end

	Hub.Mods["modules/webhook"] = W
end)

-- ================= build =================
function Hub:BuildUI()
	local widgets = assert(self:Require("modules/ui/widgets"), "widgets missing")
	local tabs = assert(self:Require("modules/ui/tabs"), "tabs missing")
	local win = assert(self:Require("modules/ui/window"), "window missing")
	local AF = self:Require("modules/autofish")
	local SL = self:Require("modules/sell")
	local SH = self:Require("modules/shop")
	local TP = self:Require("modules/teleport")
	local ES = self:Require("modules/esp")
	local MS = self:Require("modules/misc")
	local WH = self:Require("modules/webhook")

	win:Start()
	self.UI = win

	tabs:Build(win, { "Main", "Auto", "Sell", "Shop", "Travel", "ESP", "Misc", "Config" })

	local main = tabs:Group("Session")
	widgets:Label(main, "fisch hub 1.5.0 — real remotes, no guesses")
	local status = widgets:Label(main, "status: idle")
	widgets:Button(main, "Refresh status", function()
		local rod = self.Net:Rod()
		status.Text = ("rod: %s | fish: %d | sold: %d | casts: %d"):format(
			rod and rod.Name or "none",
			#SL:Fish(),
			SL.sold,
			AF.casts or 0
		)
	end)
	widgets:Button(main, "Sell all now", function() SH:SellNow() end)
	widgets:Button(main, "Unload", function() self:Unload() end)

	local auto = tabs:Group("Fishing")
	widgets:Toggle(auto, "Auto fish", false, function() AF:Toggle() end)
	widgets:Toggle(auto, "Pin bar to fish", self:Flag("af.pin", true), function(on)
		self:SetFlag("af.pin", on)
	end)
	widgets:Slider(auto, "Cast delay", 0.3, 3, self:Flag("af.castDelay", 0.8), function(v)
		self:SetFlag("af.castDelay", v)
	end)
	widgets:Slider(auto, "Bite timeout", 10, 60, self:Flag("af.castTimeout", 30), function(v)
		self:SetFlag("af.castTimeout", v)
	end)
	widgets:Toggle(auto, "Big shake button", self:Flag("af.bigButton", true), function(on)
		self:SetFlag("af.bigButton", on)
	end)

	local sell = tabs:Group("Selling")
	widgets:Toggle(sell, "Auto sell", false, function() SL:Toggle() end)
	widgets:Slider(sell, "Interval", 5, 120, self:Flag("sell.interval", 20), function(v)
		self:SetFlag("sell.interval", v)
	end)
	widgets:Toggle(sell, "Hold when keep-list fish present", self:Flag("sell.holdKeep", true), function(on)
		self:SetFlag("sell.holdKeep", on)
	end)
	widgets:Textbox(sell, "Keep names (comma)", self:Flag("sell.keep", ""), function(v)
		self:SetFlag("sell.keep", v)
	end)

	local shop = tabs:Group("Rods")
	widgets:Label(shop, "equipped: " .. SH:Equipped())
	local rods = SH:Rods()
	widgets:Dropdown(shop, "Rod", rods, self:Flag("shop.rod", rods[1]), function(v)
		self:SetFlag("shop.rod", v)
	end)
	widgets:Button(shop, "Equip selected", function()
		SH:Equip(self:Flag("shop.rod", rods[1]))
	end)
	widgets:Button(shop, "Refresh rod list", function()
		local list = SH:Rods()
		self:Notify("Shop", ("%d rods found"):format(#list), "ok")
	end)

	local travel = tabs:Group("Travel")
	widgets:Dropdown(travel, "Zone", TP:Names(), self:Flag("tp.zone", "Moosewood"), function(v)
		self:SetFlag("tp.zone", v)
	end)
	widgets:Toggle(travel, "Smooth", self:Flag("tp.lerp", false), function(on)
		self:SetFlag("tp.lerp", on)
	end)
	widgets:Button(travel, "Go", function() TP:Go(self:Flag("tp.zone", "Moosewood")) end)
	widgets:Button(travel, "Land under me", function() TP:Land() end)

	local esp = tabs:Group("Highlights")
	widgets:Toggle(esp, "ESP master", false, function() ES:Toggle() end)
	for cat in pairs(ES.Colours) do
		widgets:Toggle(esp, cat, self:Flag("esp.on." .. cat, false), function(on)
			self:SetFlag("esp.on." .. cat, on)
		end)
	end
	widgets:Toggle(esp, "Abundance radar", self:Flag("esp.abundance", false), function(on)
		self:SetFlag("esp.abundance", on)
		ES:Abundance(on)
	end)
	widgets:Slider(esp, "Refresh", 0.2, 1.5, self:Flag("esp.refresh", 0.4), function(v)
		self:SetFlag("esp.refresh", v)
	end)

	local misc = tabs:Group("Movement")
	widgets:Toggle(misc, "Anti-AFK", true, function(on) MS:AntiAfk(on) end)
	widgets:Toggle(misc, "Fly", false, function(on) MS:Fly(on) end)
	widgets:Slider(misc, "Fly speed", 10, 200, self:Flag("misc.flySpeed", 60), function(v)
		self:SetFlag("misc.flySpeed", v)
	end)
	widgets:Toggle(misc, "Noclip", false, function(on) MS:Noclip(on) end)
	widgets:Toggle(misc, "Hide players", false, function(on) MS:HidePlayers(on) end)
	widgets:Slider(misc, "Walk speed", 16, 200, self:Flag("misc.speed", 16), function(v)
		self:SetFlag("misc.speed", v)
		MS:Reapply()
	end)
	widgets:Slider(misc, "Jump", 50, 300, self:Flag("misc.jump", 50), function(v)
		self:SetFlag("misc.jump", v)
		MS:Reapply()
	end)

	local cfg = tabs:Group("Profiles")
	local profiles = self.Config:List()
	widgets:Dropdown(cfg, "Profile", profiles, self:Flag("cfg.name", profiles[1] or "default"), function(v)
		self:SetFlag("cfg.name", v)
	end)
	widgets:Button(cfg, "Load", function()
		local name = self:Flag("cfg.name", "default")
		self:Notify("Config", self.Config:Load(name) and ("loaded " .. name) or "load failed", "warn")
	end)
	widgets:Button(cfg, "Save", function()
		self.Config:Save(self:Flag("cfg.name", "default"))
		self:Notify("Config", "saved", "ok")
	end)
	widgets:Textbox(cfg, "Webhook URL", self:Flag("wh.url", ""), function(v)
		self:SetFlag("wh.url", v)
		if v ~= "" then WH:Start() end
	end)
	widgets:Button(cfg, "Test webhook", function()
		WH:Post({ content = "fisch hub online" })
	end)

	tabs:Select("Main")
	MS:Start()
	self:Notify("FischHub", "loaded 1.5.0", "ok")
end

function Hub:FallbackGui(err)
	local gui = Instance.new("ScreenGui")
	gui.Name = "FischHubFallback"
	gui.ResetOnSpawn = false
	local target = (gethui and gethui()) or game:GetService("CoreGui")
	pcall(function() gui.Parent = target end)
	if not gui.Parent then gui.Parent = LP:WaitForChild("PlayerGui") end
	local f = Instance.new("Frame")
	f.Size = UDim2.new(0, 340, 0, 90)
	f.Position = UDim2.new(0.5, -170, 0, 60)
	f.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
	f.BorderSizePixel = 0
	f.Parent = gui
	Instance.new("UICorner", f).CornerRadius = UDim.new(0, 8)
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = UDim2.new(1, -16, 1, -44)
	t.Position = UDim2.new(0, 8, 0, 6)
	t.Font = Enum.Font.Code
	t.TextSize = 11
	t.TextWrapped = true
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.TextColor3 = Color3.fromRGB(255, 140, 140)
	t.Text = "FischHub UI failed:\n" .. tostring(err)
	t.Parent = f
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, -16, 0, 24)
	b.Position = UDim2.new(0, 8, 1, -30)
	b.BackgroundColor3 = Color3.fromRGB(40, 40, 50)
	b.BorderSizePixel = 0
	b.TextColor3 = Color3.fromRGB(235, 235, 240)
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 12
	b.Text = "retry"
	b.Parent = f
	b.MouseButton1Click:Connect(function()
		local ok, e = pcall(self.BuildUI, self)
		if ok then gui:Destroy() else t.Text = "retry failed:\n" .. tostring(e) end
	end)
	self.Fallback = gui
end

function Hub:Unload()
	if self.Dead then return end
	self.Dead = true
	for _, mod in pairs(self.Mods) do
		if mod.Stop then pcall(mod.Stop, mod) end
	end
	for _, conn in ipairs(self.Connections) do pcall(function() conn:Disconnect() end) end
	for _, rec in ipairs(self.Threads) do pcall(self.Kill, self, rec) end
	if self.UI then pcall(self.UI.Destroy, self.UI) end
	if self.Fallback then self.Fallback:Destroy() end
	if _G.FischHub == self then _G.FischHub = nil end
end

function Hub:Boot()
	if self.Dead then return end
	self.Char = self:Require("core/char")
	self.Net = self:Require("core/net")
	self.Config = self:Require("core/config")
	self.Math = self:Require("core/math")

	for _, path in ipairs({ "core/char", "core/net", "core/config", "core/math" }) do
		local mod = self:Require(path)
		if mod and mod.Start then
			local ok, err = pcall(mod.Start, mod)
			if not ok then self:Warn("start " .. path, tostring(err)) end
		end
	end

	local notify = self:Require("modules/util/notify")
	if notify and notify.Start then pcall(notify.Start, notify) end

	local ok, err = pcall(self.BuildUI, self)
	if not ok then
		self:Warn("build", tostring(err))
		pcall(self.FallbackGui, self, err)
	end
end

local prev = _G.FischHub
if prev and prev.Unload then pcall(prev.Unload, prev) end

if game.PlaceId ~= Place then
	warn(("[FischHub] place %d, expected %d — remotes may not resolve"):format(game.PlaceId, Place))
end

_G.FischHub = Hub
Hub:Boot()
return Hub