--[[
	FischHub 1.4.3 — single-file release
	Entry: loadstring(game:HttpGet(RAW_URL))()
	Requires: loadstring, writefile/readfile/isfile/makefolder, request, Drawing (optional)
	Key: RightShift. Client-side only.
]]

local prevHub = _G.FischHub
if prevHub and prevHub.Unload then pcall(prevHub.Unload, prevHub) end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LP = Players.LocalPlayer
local CAM = workspace.CurrentCamera

local CORE = {
	["core/char"] = true,
	["core/remote"] = true,
	["core/config"] = true,
	["core/math"] = true,
}

local Hub = {}

Hub.Mods = {}
Hub.Threads = {}
Hub.Connections = {}
Hub.Flags = {}
Hub.Dead = false

local function now()
	return os.clock()
end

function Hub:Warn(where, msg)
	warn(("[FischHub] %s: %s"):format(tostring(where), tostring(msg)))
end

function Hub:Notify(title, text, kind)
	local n = self:Require("modules/util/notify")
	if n then n:Push(title, text, kind) end
end

function Hub:Define(path, factory)
	local ok, err = pcall(factory, self)
	if not ok then self:Warn("define " .. path, tostring(err)) end
end

function Hub:Require(path)
	return self.Mods[path]
end

function Hub:Flag(key, default)
	if self.Config then return self.Config:Flag(key, default) end
	if self.Flags[key] == nil then self.Flags[key] = default end
	return self.Flags[key]
end

function Hub:GetFlags()
	return self.Flags
end

function Hub:On(signal, fn)
	local ok, conn = pcall(signal.Connect, signal, fn)
	if ok then table.insert(self.Connections, conn) end
	return ok and conn or nil
end

function Hub:Track(thread)
	table.insert(self.Threads, thread)
end

function Hub:Untrack(thread)
	local i = table.find(self.Threads, thread)
	if i then table.remove(self.Threads, i) end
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
		rec.alive = false
	end)
	return rec
end

-- ================= core/char =================
Hub:Define("core/char", function(Hub)
	local C = {}

	function C:Flag(k, d)
		return self.Hub:Flag("char." .. k, d)
	end

	function C:Root()
		return self.Player.Character and self.Player.Character:FindFirstChild("HumanoidRootPart")
	end

	function C:Humanoid()
		return self.Player.Character and self.Player.Character:FindFirstChildOfClass("Humanoid")
	end

	function C:Alive()
		local h = self:Humanoid()
		return h ~= nil and h.Health > 0
	end

	function C:OnReapply(fn)
		self.Reapply = fn
	end

	function C:Start()
		self.State = true
		self.Hub:On(self.Player.CharacterAdded, function()
			task.wait(0.6)
			if self.Reapply and not self.Hub.Dead then
				pcall(self.Reapply)
			end
		end)
	end

	function C:Stop()
		self.State = false
	end

	C.Player = LP
	C.Hub = Hub
	Hub.Mods["core/char"] = C
end)

-- ================= core/remote =================
Hub:Define("core/remote", function(Hub)
	local R = {}

	local PAT = {
		cast = { "CastRod", "Cast", "StartFishing" },
		reel = { "ReelIn", "Reel", "FinishCast" },
		sell = { "SellFish", "Sell", "SellAll" },
		equip = { "EquipRod", "EquipTool", "Equip" },
		buy = { "BuyRod", "Purchase", "Buy" },
	}

	function R:Store()
		local found = {}
	local function scan(root)
		if not root then return end
		for _, d in ipairs(root:GetDescendants()) do
			if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("BindableEvent") then
				local key = d.Name:lower()
				for name, list in pairs(PAT) do
					for _, pat in ipairs(list) do
						if key:find(pat:lower(), 1, true) and not found[name] then
							found[name] = d
						end
					end
				end
			end
		end
	end
	scan(ReplicatedStorage)
	scan(game:GetService("ServerScriptService"))
	return found
end

	function R:Start()
		self.State = true
		self.Map = self:Store()
		self.Deg = {}
		for name in pairs(PAT) do
			if not self.Map[name] then self.Deg[name] = true end
		end
		for name in pairs(self.Deg) do
			self.Hub:Warn("remote", name .. " unresolved")
		end
		if self.Deg.cast or self.Deg.reel then
			self.Hub:Notify("Remote", "cast/reel unresolved", "warn")
		end
	end

	function R:Stop()
		self.State = false
	end

	function R:Get(name)
		return self.Map and self.Map[name]
	end

	function R:IsDegraded(name)
		return self.Deg and self.Deg[name] == true
	end

	function R:Fire(name, ...)
		local r = self:Get(name)
		if not r then return false end
		if r:IsA("RemoteFunction") then
			local ok, res = pcall(r.InvokeServer, r, ...)
			return ok, res
		end
		return pcall(r.FireServer, r, ...)
	end

	function R:Invoke(name, ...)
		local r = self:Get(name)
		if not r then return nil end
		local ok, res = pcall(r.InvokeServer, r, ...)
		return ok and res or nil
	end

	R.Hub = Hub
	Hub.Mods["core/remote"] = R
end)

-- ================= core/config =================
Hub:Define("core/config", function(Hub)
	local C = {}

	C.Dir = "FischHub/profiles"
	C.Active = {}
	C.Def = {}

	local function guard(fn)
		if type(fn) == "function" then pcall(fn) end
	end

	function C:Ensure()
		if not isfolder then return end
		guard(function()
			if not isfolder("FischHub") then makefolder("FischHub") end
			if not isfolder(self.Dir) then makefolder(self.Dir) end
		end)
	end

	function C:Flush()
		if not writefile then return end
		guard(function()
			writefile(self.Dir .. "/" .. self.Active.name .. ".json", HttpService:JSONEncode(self.Active))
		end)
	end

	function C:Default(key, value)
		self.Def[key] = value
		self:Flush()
	end

	function C:Set(key, value)
		self.Active[key] = value
		self:Flush()
	end

	function C:Get(key)
		if self.Active[key] ~= nil then return self.Active[key] end
		return self.Def[key]
	end

	function C:Flag(key, default)
		if self.Active[key] ~= nil then return self.Active[key] end
		if self.Def[key] ~= nil then return self.Def[key] end
		if default ~= nil then self:Default(key, default) end
		return default
	end

	function C:List()
		local out = {}
		if not isfolder then return out end
		guard(function()
			for _, f in ipairs(listfiles(self.Dir)) do
				local name = f:match("([^/\\]+)%.json$")
				if name then table.insert(out, name) end
			end
		end)
		return out
	end

	function C:Save(name)
		self.Active.name = name
		self:Flush()
	end

	function C:Load(name)
		if not isfile or not readfile then return false end
		local ok, data = pcall(function()
			local raw = readfile(self.Dir .. "/" .. name .. ".json")
			return HttpService:JSONDecode(raw)
		end)
		if not ok or type(data) ~= "table" then return false end
		self.Active = data
		self.Active.name = name
		return true
	end

	function C:Start()
		self.State = true
		self:Ensure()
		self:Default("ui.pos", nil)
		if not self.Active.name then self:Load("default") end
		self.Active.name = self.Active.name or "default"
	end

	function C:Stop()
		self.State = false
	end

	C.Hub = Hub
	Hub.Mods["core/config"] = C
end)

-- ================= core/math =================
Hub:Define("core/math", function(Hub)
	local M = {}

	M.Rarity = { "Trash", "Common", "Uncommon", "Rare", "Legendary", "Mythic", "Exotic", "Secret" }

	function M.Rank(name)
		for i, r in ipairs(M.Rarity) do
			if r == name then return i end
		end
		return 0
	end

	function M.Snap(progress, target)
		return math.abs(progress - target) <= 0.03
	end

	function M.Damp(a, b, speed)
		return a + (b - a) * (1 - math.exp(-speed * RunService.Heartbeat:Wait()))
	end

	function M.Predict(samples, frames, dt)
		if #samples < 2 then return samples[#samples] or 0.5 end
		local n = #samples
		local v = (samples[n] - samples[n - 1]) / dt
		return math.clamp(samples[n] + v * dt * frames, 0, 1)
	end

	M.Hub = Hub
	Hub.Mods["core/math"] = M
end)

-- ================= util/notify =================
Hub:Define("modules/util/notify", function(Hub)
	local N = {}

	N.Queue = {}

	function N:Parent()
		if gethui then return gethui() end
		return game:GetService("CoreGui")
	end

	function N:Start()
		self.State = true
		self.Gui = Instance.new("ScreenGui")
		self.Gui.Name = "FischHubNotify"
		self.Gui.ResetOnSpawn = false
		self.Gui.IgnoreGuiInset = true
		self.Gui.DisplayOrder = 999
		local ok = pcall(function()
			self.Gui.Parent = self:Parent()
		end)
		if not ok then self.Gui.Parent = LP:WaitForChild("PlayerGui") end
		self.Holder = Instance.new("Frame")
		self.Holder.BackgroundTransparency = 1
		self.Holder.Size = UDim2.new(0, 260, 1, 0)
		self.Holder.Position = UDim2.new(1, -280, 0, 90)
		self.Holder.Parent = self.Gui
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 6)
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = self.Holder
	end

	function N:Stop()
		self.State = false
		if self.Gui then self.Gui:Destroy() end
	end

	function N:Push(title, text, kind)
		if not self.Holder then return end
		local card = Instance.new("Frame")
		card.Size = UDim2.new(1, 0, 0, 44)
		card.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
		card.BackgroundTransparency = 0.1
		card.BorderSizePixel = 0
		card.Parent = self.Holder
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 6)
		corner.Parent = card
		local bar = Instance.new("Frame")
		bar.Size = UDim2.new(0, 3, 1, -12)
		bar.Position = UDim2.new(0, 6, 0, 6)
		bar.BorderSizePixel = 0
		bar.BackgroundColor3 = kind == "warn" and Color3.fromRGB(230, 180, 60)
			or kind == "err" and Color3.fromRGB(230, 80, 80)
			or Color3.fromRGB(90, 200, 130)
		bar.Parent = card
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1
		t.Position = UDim2.new(0, 16, 0, 4)
		t.Size = UDim2.new(1, -22, 0, 16)
		t.Font = Enum.Font.GothamBold
		t.TextSize = 13
		t.TextXAlignment = Enum.TextXAlignment.Left
		t.TextColor3 = Color3.fromRGB(235, 235, 240)
		t.Text = title
		t.Parent = card
		local b = Instance.new("TextLabel")
		b.BackgroundTransparency = 1
		b.Position = UDim2.new(0, 16, 0, 22)
		b.Size = UDim2.new(1, -22, 0, 16)
		b.Font = Enum.Font.Gotham
		b.TextSize = 12
		b.TextXAlignment = Enum.TextXAlignment.Left
		b.TextColor3 = Color3.fromRGB(160, 160, 170)
		b.Text = text
		b.Parent = card
		task.delay(3.4, function()
			if card.Parent then card:Destroy() end
		end)
	end

	N.Hub = Hub
	Hub.Mods["modules/util/notify"] = N
end)

-- ================= ui/widgets =================
Hub:Define("modules/ui/widgets", function(Hub)
	local W = {}

	W.Theme = {
		Bg = Color3.fromRGB(16, 16, 20),
		Panel = Color3.fromRGB(22, 22, 27),
		Line = Color3.fromRGB(38, 38, 45),
		Text = Color3.fromRGB(235, 235, 240),
		Dim = Color3.fromRGB(150, 150, 160),
		Accent = Color3.fromRGB(120, 170, 255),
	}

	function W:Flag(k, d)
		return self.Hub:Flag("ui." .. k, d)
	end

	function W:Label(parent, text, size)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Size = UDim2.new(1, 0, 0, size or 16)
		l.Font = Enum.Font.Gotham
		l.TextSize = size and 13 or 12
		l.TextXAlignment = Enum.TextXAlignment.Left
		l.TextColor3 = self.Theme.Text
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
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 8)
		corner.Parent = button
		local knob = Instance.new("Frame")
		knob.AnchorPoint = Vector2.new(0, 0.5)
		knob.Position = UDim2.new(0, 2, 0.5, 0)
		knob.Size = UDim2.new(0, 12, 0, 12)
		knob.BorderSizePixel = 0
		knob.Parent = button
		local kc = Instance.new("UICorner")
		kc.CornerRadius = UDim.new(1, 0)
		kc.Parent = knob
		local widget = { State = default and true or false, Callback = callback }
		function widget:Render()
			button.BackgroundColor3 = self.State and self.Theme.Accent or Color3.fromRGB(50, 50, 58)
			knob.Position = self.State and UDim2.new(1, -14, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)
			knob.BackgroundColor3 = self.State and Color3.fromRGB(255, 255, 255) or self.Theme.Dim
		end
		function widget:Set(state)
			self.State = state and true or false
			self:Render()
			if self.Callback then task.spawn(self.Callback, self.State) end
		end
		widget.Theme = self.Theme
		widget:Render()
		button.MouseButton1Click:Connect(function()
			self.State = not self.State
			self:Render()
			if self.Callback then task.spawn(self.Callback, self.State) end
		end)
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
		text.Text = label
		text.Parent = row
		local bar = Instance.new("Frame")
		bar.Position = UDim2.new(0, 0, 0, 22)
		bar.Size = UDim2.new(1, 0, 0, 4)
		bar.BorderSizePixel = 0
		bar.BackgroundColor3 = Color3.fromRGB(45, 45, 52)
		bar.Parent = row
		local fill = Instance.new("Frame")
		fill.Size = UDim2.new(0, 0, 1, 0)
		fill.BorderSizePixel = 0
		fill.BackgroundColor3 = self.Theme.Accent
		fill.Parent = bar
		local slider = { Value = default }
		local function render()
			local span = max - min
			local alpha = span == 0 and 0 or (slider.Value - min) / span
			fill.Size = UDim2.new(math.clamp(alpha, 0, 1), 0, 1, 0)
			text.Text = ("%s  (%s)"):format(label, tostring(math.floor(slider.Value * 10 + 0.5) / 10))
		end
		function slider:Set(value)
			self.Value = math.clamp(value, min, max)
			render()
			if callback then task.spawn(callback, self.Value) end
		end
		bar.InputBegan:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
			local function move()
				local alpha = math.clamp((input.Position.X - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
				slider:Set(min + (max - min) * alpha)
			end
			move()
			local conn
			conn = UserInputService.InputChanged:Connect(function(i)
				if i.UserInputType == Enum.UserInputType.MouseMovement then move() end
			end)
			local up
			up = UserInputService.InputEnded:Connect(function(i)
				if i.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
				conn:Disconnect()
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
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 5)
		corner.Parent = head
		local dropdown = { Value = default, Open = false }
		function dropdown:Build()
			if self.List then self.List:Destroy() end
			local list = Instance.new("Frame")
			list.Size = UDim2.new(1, 0, 0, math.min(#options * 20, 120))
			list.Position = UDim2.new(0, 0, 1, 2)
			list.BackgroundColor3 = Color3.fromRGB(26, 26, 32)
			list.BorderSizePixel = 0
			list.ZIndex = 5
			list.Parent = row
			local scroll = Instance.new("ScrollingFrame")
			scroll.Size = UDim2.new(1, 0, 1, 0)
			scroll.BackgroundTransparency = 1
			scroll.BorderSizePixel = 0
			scroll.CanvasSize = UDim2.new(0, 0, 0, #options * 20)
			scroll.ScrollBarThickness = 3
			scroll.Parent = list
			for _, opt in ipairs(options) do
				local b = Instance.new("TextButton")
				b.Size = UDim2.new(1, 0, 0, 20)
				b.BackgroundTransparency = 1
				b.Font = Enum.Font.Gotham
				b.TextSize = 12
				b.TextXAlignment = Enum.TextXAlignment.Left
				b.TextColor3 = self.Theme.Dim
				b.Text = "  " .. opt
				b.ZIndex = 6
				b.Parent = scroll
				b.MouseButton1Click:Connect(function()
					self.Value = opt
					head.Text = ("  %s: %s"):format(label, opt)
					self:Close()
					if callback then task.spawn(callback, opt) end
				end)
			end
			self.List = list
		end
		function dropdown:Open_()
			self.Open = true
			self:Build()
		end
		function dropdown:Close()
			self.Open = false
			if self.List then self.List:Destroy() self.List = nil end
		end
		head.MouseButton1Click:Connect(function()
			if self.Open then self:Close() else self:Open_() end
		end)
		return dropdown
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
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 5)
		corner.Parent = b
		b.MouseButton1Click:Connect(function()
			task.spawn(callback)
		end)
		return b
	end

	function W:Textbox(parent, label, default, callback)
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, 0, 0, 40)
		row.BackgroundTransparency = 1
		row.Parent = parent
		self:Label(row, label)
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
		box.Parent = row
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 5)
		corner.Parent = box
		local widget = {}
		function widget:Get()
			return box.Text ~= "" and box.Text or box.PlaceholderText
		end
		box.FocusLost:Connect(function()
			if callback then task.spawn(callback, box.Text) end
		end)
		return widget
	end

	W.Hub = Hub
	Hub.Mods["modules/ui/widgets"] = W
end)

-- ================= ui/tabs =================
Hub:Define("modules/ui/tabs", function(Hub)
	local T = {}

	function T:Start()
		self.State = true
	end

	function T:Stop()
		self.State = false
	end

	function T:Build(window, names)
		self.Window = window
		self.Rows = {}
		self.Order = names
		local theme = window:Theme()
		local strip = Instance.new("Frame")
		strip.Size = UDim2.new(1, 0, 0, 26)
		strip.BackgroundTransparency = 1
		strip.Parent = window:Body()
		local layout = Instance.new("UIListLayout")
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.Padding = UDim.new(0, 4)
		layout.Parent = strip
		for _, name in ipairs(names) do
			local b = Instance.new("TextButton")
			b.Size = UDim2.new(0, 62, 1, 0)
			b.BorderSizePixel = 0
			b.BackgroundColor3 = Color3.fromRGB(28, 28, 34)
			b.Font = Enum.Font.GothamMedium
			b.TextSize = 11
			b.TextColor3 = theme.Dim
			b.Text = name
			b.Parent = strip
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, 5)
			corner.Parent = b
			local row = { button = b, groups = {} }
			self.Rows[name] = row
			b.MouseButton1Click:Connect(function()
				self:Select(name)
			end)
		end
		self:Select(names[1])
	end

	function T:Select(name)
		local row = self.Rows[name]
		if not row then return end
		self.Active = name
		for other, r in pairs(self.Rows) do
			r.button.BackgroundColor3 = other == name and Color3.fromRGB(40, 40, 50) or Color3.fromRGB(28, 28, 34)
			r.button.TextColor3 = other == name and self.Window:Theme().Text or self.Window:Theme().Dim
			for _, group in ipairs(r.groups) do
				group.frame.Visible = other == name
			end
		end
	end

	function T:Group(label)
		local row = self.Rows[self.Active]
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
		title.TextColor3 = self.Window:Theme().Accent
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
		frame.Visible = false
		return inner
	end

	T.Hub = Hub
	Hub.Mods["modules/ui/tabs"] = T
end)

-- ================= ui/window =================
Hub:Define("modules/ui/window", function(Hub)
	local W = {}

	W.Theme = {
		Bg = Color3.fromRGB(16, 16, 20),
		Panel = Color3.fromRGB(22, 22, 27),
		Line = Color3.fromRGB(38, 38, 45),
		Text = Color3.fromRGB(235, 235, 240),
		Dim = Color3.fromRGB(150, 150, 160),
		Accent = Color3.fromRGB(120, 170, 255),
	}

	function W:Theme()
		return self.Theme
	end

	function W:Flag(k, d)
		return self.Hub:Flag("ui." .. k, d)
	end

	function W:Start()
		if self.State then return end
		self.State = true
		self:Build()
		self:Show(true)
	end

	function W:Stop()
		self:Show(false)
		self.State = false
	end

	function W:Body()
		return self.Scroll
	end

	function W:MakeDrag(frame)
		local dragging, delta = false, nil
		frame.InputBegan:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.MouseButton1
				and input.UserInputType ~= Enum.UserInputType.Touch then return end
			dragging = true
			delta = input.Position - self.Gui.AbsolutePosition
		end)
		UserInputService.InputChanged:Connect(function(input)
			if not dragging then return end
			if input.UserInputType ~= Enum.UserInputType.MouseMovement
				and input.UserInputType ~= Enum.UserInputType.Touch then return end
			self.Gui.Position = UDim2.fromOffset(input.Position.X - delta.X, input.Position.Y - delta.Y)
		end)
		UserInputService.InputEnded:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.MouseButton1
				and input.UserInputType ~= Enum.UserInputType.Touch then return end
			dragging = false
			self.Hub.Config:Set("ui.pos", { x = self.Gui.AbsolutePosition.X, y = self.Gui.AbsolutePosition.Y })
		end)
	end

	function W:Restore()
		local pos = self.Hub.Config:Get("ui.pos")
		if type(pos) == "table" and pos.x and pos.y then
			self.Gui.Position = UDim2.fromOffset(pos.x, pos.y)
		else
			self.Gui.Position = UDim2.new(0.5, -150, 0.5, -190)
		end
	end

	function W:MakeKeys()
		self.Hub:On(UserInputService.InputBegan, function(input, processed)
			if processed then return end
			if input.KeyCode == Enum.KeyCode.RightShift then
				self:Toggle()
			end
		end)
	end

	function W:Build()
		if self.Gui then return end
		local gui = Instance.new("ScreenGui")
		gui.Name = "FischHub"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.DisplayOrder = 100
		local ok = pcall(function()
			gui.Parent = gethui and gethui() or game:GetService("CoreGui")
		end)
		if not ok then gui.Parent = LP:WaitForChild("PlayerGui") end
		self.Gui = gui
		local frame = Instance.new("Frame")
		frame.Size = UDim2.new(0, 300, 0, 380)
		frame.BackgroundColor3 = self.Theme.Bg
		frame.BorderSizePixel = 0
		frame.Parent = gui
		self.Frame = frame
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 8)
		corner.Parent = frame
		local stroke = Instance.new("UIStroke")
		stroke.Color = self.Theme.Line
		stroke.Parent = frame
		local bar = Instance.new("Frame")
		bar.Size = UDim2.new(1, 0, 0, 28)
		bar.BackgroundColor3 = self.Theme.Panel
		bar.BorderSizePixel = 0
		bar.Parent = frame
		local bc = Instance.new("UICorner")
		bc.CornerRadius = UDim.new(0, 8)
		bc.Parent = bar
		local title = Instance.new("TextLabel")
		title.BackgroundTransparency = 1
		title.Position = UDim2.new(0, 10, 0, 0)
		title.Size = UDim2.new(1, -60, 1, 0)
		title.Font = Enum.Font.GothamBold
		title.TextSize = 12
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.TextColor3 = self.Theme.Text
		title.Text = "FischHub"
		title.Parent = bar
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
		close.Parent = bar
		local cc = Instance.new("UICorner")
		cc.CornerRadius = UDim.new(0, 4)
		cc.Parent = close
		close.MouseButton1Click:Connect(function()
			self:Show(false)
		end)
		local scroll = Instance.new("ScrollingFrame")
		scroll.Position = UDim2.new(0, 0, 0, 34)
		scroll.Size = UDim2.new(1, 0, 1, -34)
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
		pad.PaddingTop = UDim.new(0, 6)
		pad.PaddingLeft = UDim.new(0, 8)
		pad.PaddingRight = UDim.new(0, 8)
		pad.Parent = scroll
		self:MakeDrag(bar)
		self:MakeKeys()
		self:Restore()
		if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
			self:MakePill()
		end
	end

	function W:MakePill()
		local pill = Instance.new("TextButton")
		pill.Size = UDim2.new(0, 30, 0, 30)
		pill.Position = UDim2.new(0, 14, 0, 110)
		pill.BorderSizePixel = 0
		pill.BackgroundColor3 = self.Theme.Accent
		pill.Font = Enum.Font.GothamBold
		pill.TextSize = 14
		pill.TextColor3 = Color3.new(0, 0, 0)
		pill.Text = "F"
		pill.Parent = self.Gui
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = pill
		pill.MouseButton1Click:Connect(function()
			self:Toggle()
		end)
	end

	function W:Toggle()
		self:Show(not self.State or not self.Frame.Visible)
		self.State = self.Frame.Visible
	end

	function W:Show(on)
		if not self.Frame then return end
		self.Frame.Visible = on
		self.State = on
	end

	function W:Destroy()
		if self.Gui then self.Gui:Destroy() end
		self.Gui = nil
	end

	W.Hub = Hub
	Hub.Mods["modules/ui/window"] = W
end)

-- ================= modules/autofish =================
Hub:Define("modules/autofish", function(Hub)
	local A = {}

	function A:Flag(k, d)
		return self.Hub:Flag("af." .. k, d)
	end

	function A:Notify(t, k)
		self.Hub:Notify("Auto fish", t, k)
	end

	function A:Allowed(f)
		local min = self:Flag("minRarity", "Trash")
		return self.Hub.Math.Rank(f.rarity) >= self.Hub.Math.Rank(min)
	end

	function A:Grade()
		if not self._rec then return end
		local t = self:Flag("castTimeout", 14)
		if now() - self._rec.started > t then
			self._rec.grade = "timeout"
			self._rec.alive = false
			self._phase = "idle"
			self:Notify("cast timeout", "warn")
		end
	end

	function A:Reel()
		local R = self.Hub.Remote
		local now_ = now()
		local until_ = now_ + 3.5
		while now() < until_ do
			if not self.State then return end
			R:Fire("reel")
			task.wait(0.25)
		end
	end

	function A:Cast()
		local R = self.Hub.Remote
		local rec = {
			started = now(),
			alive = true,
			grade = nil,
		}
		self._rec = rec
		self._phase = "cast"
		local ok = R:Fire("cast")
		if not ok then
			rec.grade = "firefail"
			rec.alive = false
			self._phase = "idle"
			return
		end
		local deadline = now() + self:Flag("castTimeout", 14)
		while rec.alive and now() < deadline do
			if not self.State then return end
			task.wait(0.1)
		end
		if rec.grade == nil then rec.grade = "timeout" end
		self:Reel()
		self._phase = "idle"
	end

	function A:Sample(f, dt)
		local root = self.Hub.Char:Root()
		if not root then return end
		local pos = f.Position
		local dir = pos - root.Position
		local dist = dir.Magnitude
		if dist < 1 then return end
		local dirN = dir.Unit
		local SWEEP = 8
		local hit = workspace:Raycast(root.Position, dirN * (dist + 2), self.Params)
		local travel = hit and (hit.Position - root.Position).Magnitude or dist
		self._pos = (self._pos or 0) + travel / SWEEP
		self._dir = dirN
		self._samples = self._samples or {}
		table.insert(self._samples, math.clamp(travel / SWEEP, 0, 1))
		if #self._samples > 12 then table.remove(self._samples, 1) end
	end

	function A:Step()
		if not self.State or not self._rec.alive then return end
		local dt = RunService.Heartbeat:Wait()
		if self:Flag("stopOnFail", false) and self._rec.grade then
			self.State = false
			self:Notify("stopped: " .. tostring(self._rec.grade), "err")
			return
		end
		self:Grade()
	end

	function A:Start()
		if self.Hub.Remote:IsDegraded("cast") then
			self:Notify("cast remote missing", "err")
			return
		end
		self.State = true
		self._why = nil
		self._phase = "idle"
		self.Params = RaycastParams.new()
		self.Params.FilterType = Enum.RaycastFilterType.Exclude
		self.Params.FilterDescendantsInstances = { LP.Character }
		self._rec = self.Hub:Spawn(function()
			local last = now()
			while self._rec and self._rec.alive do
				local ok, err = pcall(self.Step, self)
				if not ok then
					self.Hub:Warn("autofish", tostring(err))
					task.wait(0.5)
				end
				if self._rec and not self._rec.alive then break end
				if now() - last > self:Flag("castTimeout", 14) and self._phase == "idle" then
					last = now()
				end
				RunService.Heartbeat:Wait()
			end
		end)
		self:Notify("auto fish on", "ok")
	end

	function A:Stop()
		self.State = false
		self.Hub:Kill(self._rec)
		self._rec = nil
		self._phase = "idle"
		self:Notify("auto fish off", "warn")
	end

	function A:Toggle()
		if self.State then self:Stop() else self:Start() end
	end

	A.Hub = Hub
	Hub.Mods["modules/autofish"] = A
end)

-- ================= modules/minigame =================
Hub:Define("modules/minigame", function(Hub)
	local S = {}

	function S:Flag(k, d)
		return self.Hub:Flag("mg." .. k, d)
	end

	function S:Notify(t, k)
		self.Hub:Notify("Solver", t, k)
	end

	function S:Bar()
		local pg = LP:FindFirstChild("PlayerGui")
		if not pg then return end
		for _, d in ipairs(pg:GetDescendants()) do
			if d:IsA("GuiObject") and (d.Name == "MinigameBar" or d.Name == "Bar") then
				return d
			end
		end
	end

	function S:Tension()
		local bar = self:Bar()
		if not bar then return end
		local fish = bar:FindFirstChild("Fish") or bar:FindFirstChild("FishIcon")
		local control = bar:FindFirstChild("Control") or bar:FindFirstChild("Slider")
		if not fish or not control then return end
		return fish, control
	end

	function S:Norm(obj)
		local bar = self:Bar()
		if not bar then return end
		local rel = (obj.AbsolutePosition.X - bar.AbsolutePosition.X) / bar.AbsoluteSize.X
		return math.clamp(rel, 0, 1)
	end

	function S:Resilience()
		return self:Flag("resilience", 0.5)
	end

	function S:Centre(fish, control)
		local f = self:Norm(fish)
		local c = self:Norm(control)
		if not f or not c then return end
		return math.clamp((f + c) / 2, 0, 1)
	end

	function S:Step()
		local fish, control = self:Tension()
		if not fish or not control then return end
		local dt = RunService.Heartbeat:Wait()
		self._samples = self._samples or {}
		local f = self:Norm(fish)
		if not f then return end
		table.insert(self._samples, f)
		if #self._samples > 12 then table.remove(self._samples, 1) end
		local centre = self:Centre(fish, control)
		local target = self.Hub.Math.Predict(self._samples, 3, dt)
		local snapping = self.Hub.Math.Snap(target, centre)
		local rate = self.Hub.Math.Damp(self:Resilience(), 14)
		local offset = (target - centre) * rate
		local screen = CAM:WorldToViewportPoint(workspace.CurrentCamera.CFrame.Position)
		VirtualInputManager:SendMouseMoveEvent(screen.X + offset * 60, screen.Y, false)
	end

	function S:Start()
		self.State = true
		self._rec = self.Hub:Spawn(function()
			while self._rec and self._rec.alive do
				local ok, err = pcall(self.Step, self)
				if not ok then self.Hub:Warn("minigame", tostring(err)) end
				if self._rec and not self._rec.alive then break end
				RunService.Heartbeat:Wait()
			end
		end)
		self:Notify("solver on", "ok")
	end

	function S:Stop()
		self.State = false
		self.Hub:Kill(self._rec)
		self._rec = nil
		self:Notify("solver off", "warn")
	end

	function S:Toggle()
		if self.State then self:Stop() else self:Start() end
	end

	S.Hub = Hub
	Hub.Mods["modules/minigame"] = S
end)

-- ================= modules/sell =================
Hub:Define("modules/sell", function(Hub)
	local S = {}

	S._sold, S._kept = 0, 0

	function S:Flag(k, d)
		return self.Hub:Flag("sell." .. k, d)
	end

	function S:Notify(t, k)
		self.Hub:Notify("Auto sell", t, k)
	end

	function S:Whitelist()
		local out = {}
		for name in self:Flag("keep", ""):gmatch("[^,]+") do
			out[name:lower():gsub("%s", "")] = true
		end
		return out
	end

	function S:Keep(f)
		if not f.name then return false end
		if self:Whitelist()[f.name:lower()] then return true end
		return self.Hub.Math.Rank(f.rarity) >= self.Hub.Math.Rank(self:Flag("minRarity", "Uncommon"))
	end

	function S:Merchant()
		return workspace:FindFirstChild("Merchant")
	end

	function S:Bag()
		local bag = LP.Character and LP.Character:FindFirstChild("Backpack")
		if not bag then return end
		local out = {}
		for _, t in ipairs(bag:GetChildren()) do
			if t:IsA("Tool") then
				table.insert(out, {
					name = t.Name,
					ref = t,
					rarity = t:GetAttribute("Rarity") or "Trash",
				})
			end
		end
		return out
	end

	function S:RunOnce()
		if not self:Merchant() then return end
		for _, f in ipairs(self:Bag() or {}) do
			if not self:Keep(f) then
				local ok = self.Hub.Remote:Fire("sell", f.ref)
				if ok then
					self._sold = self._sold + 1
				end
				task.wait(0.1)
			else
				self._kept = self._kept + 1
			end
		end
	end

	function S:Stats()
		return { sold = self._sold, kept = self._kept }
	end

	function S:Start()
		if self.Hub.Remote:IsDegraded("sell") then
			self:Notify("sell remote missing", "err")
			return
		end
		self.State = true
		self._rec = self.Hub:Spawn(function()
			while self._rec and self._rec.alive do
				local ok, err = pcall(self.RunOnce, self)
				if not ok then self.Hub:Warn("sell", tostring(err)) end
				if self._rec and not self._rec.alive then break end
				task.wait(self:Flag("interval", 12))
			end
		end)
		self:Notify("auto sell on", "ok")
	end

	function S:Stop()
		self.State = false
		self.Hub:Kill(self._rec)
		self._rec = nil
		self:Notify("auto sell off", "warn")
	end

	function S:Toggle()
		if self.State then self:Stop() else self:Start() end
	end

	S.Hub = Hub
	Hub.Mods["modules/sell"] = S
end)

-- ================= modules/teleport =================
Hub:Define("modules/teleport", function(Hub)
	local T = {}

	T.Points = {
		Moosewood = Vector3.new(310, 6, 330),
		Roslit = Vector3.new(-200, 8, 260),
		Snowcap = Vector3.new(1200, 60, 700),
		Desolate = Vector3.new(-900, 20, -700),
	}

	function T:Flag(k, d)
		return self.Hub:Flag("tp." .. k, d)
	end

	function T:Names()
		local out = {}
		for name in pairs(self.Points) do table.insert(out, name) end
		table.sort(out)
		return out
	end

	function T:Point(name)
		return self.Points[name]
	end

	function T:Go(vec)
		local root = self.Hub.Char:Root()
		if not root or not vec then return end
		if self:Flag("lerp", false) then
			local start = root.CFrame
			local target = CFrame.new(vec)
			local alpha = 0
			local conn = RunService.RenderStepped:Connect(function(dt)
				alpha = math.min(alpha + dt * 3, 1)
				root.CFrame = start:Lerp(target, alpha)
				if alpha >= 1 then conn:Disconnect() end
			end)
		else
			root.CFrame = CFrame.new(vec)
		end
	end

	function T:Land()
		local root = self.Hub.Char:Root()
		if not root then return end
		local ray = RaycastParams.new()
		ray.FilterDescendantsInstances = { LP.Character }
		ray.FilterType = Enum.RaycastFilterType.Exclude
		local hit = workspace:Raycast(root.Position, Vector3.new(0, -400, 0), ray)
		if hit then
			root.CFrame = CFrame.new(hit.Position + Vector3.new(0, 4, 0))
		end
	end

	function T:Start()
		self.State = true
	end

	function T:Stop()
		self.State = false
	end

	T.Hub = Hub
	Hub.Mods["modules/teleport"] = T
end)

-- ================= modules/esp =================
Hub:Define("modules/esp", function(Hub)
	local E = {}

	E.Cats = {
		fish = { match = { "fish" }, color = Color3.fromRGB(120, 220, 255) },
		merchant = { match = { "merchant", "shop" }, color = Color3.fromRGB(255, 210, 90) },
		player = { match = {}, color = Color3.fromRGB(160, 255, 160) },
	}

	E.Colours = {
		fish = Color3.fromRGB(120, 220, 255),
		merchant = Color3.fromRGB(255, 210, 90),
		player = Color3.fromRGB(160, 255, 160),
	}

	function E:Flag(k, d)
		return self.Hub:Flag("esp." .. k, d)
	end

	function E:Colour(cat)
		return self:Flag("color." .. cat, nil) or self.Colours[cat]
	end

	function E:Count()
		local n = 0
		for _ in pairs(self._drawn or {}) do n = n + 1 end
		return n
	end

	function E:Classify(inst)
		local name = inst.Name:lower()
		for cat, def in pairs(self.Cats) do
			for _, m in ipairs(def.match) do
				if name:find(m, 1, true) then return cat end
			end
		end
	end

	function E:Collect()
		local out = {}
		for _, d in ipairs(workspace:GetDescendants()) do
			if d:IsA("Model") or d:IsA("BasePart") then
				local cat = self:Classify(d)
				if cat then table.insert(out, { obj = d, cat = cat }) end
			end
		end
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= LP and p.Character then
				table.insert(out, { obj = p.Character, cat = "player" })
			end
		end
		return out
	end

	function E:On_(cat)
		return self:Flag("on." .. cat, false)
	end

	function E:Create(item)
		local box
		if Drawing then
			box = Drawing.new("Square")
			box.Thickness = 1
			box.Filled = false
			box.Color = self:Colour(item.cat)
			box.Visible = false
		else
			box = Instance.new("BillboardGui")
			box.Size = UDim2.new(0, 40, 0, 40)
			box.AlwaysOnTop = true
			local frame = Instance.new("Frame")
			frame.Size = UDim2.new(1, 0, 1, 0)
			frame.BackgroundTransparency = 1
			frame.BorderSizePixel = 1
			frame.BorderColor3 = self:Colour(item.cat)
			frame.Parent = box
		end
		return box
	end

	function E:Destroy(box)
		if not box then return end
		if typeof(box) == "Instance" then box:Destroy() else box:Remove() end
	end

	function E:Draw(item, box)
		local root = item.obj:IsA("Model") and item.obj:FindFirstChild("HumanoidRootPart")
			or item.obj:FindFirstChild("HumanoidRootPart")
		if not root then
			root = item.obj:IsA("BasePart") and item.obj or nil
		end
		if not root then return false end
		local pos, onScreen = CAM:WorldToViewportPoint(root.Position)
		if not onScreen then
			if Drawing and box.Visible ~= nil then box.Visible = false end
			return false
		end
		if Drawing then
			local scale = 1000 / math.max(pos.Z, 1)
			box.Size = Vector2.new(scale * 0.6, scale)
			box.Position = Vector2.new(pos.X - box.Size.X / 2, pos.Y - box.Size.Y / 2)
			box.Visible = true
		else
			box.Adornee = root
		end
		return true
	end

	function E:Step()
		local seen = {}
		for _, item in ipairs(self:Collect()) do
			if self:On_(item.cat) then
				local box = self._drawn[item.obj]
				if not box then
					box = self:Create(item)
					self._drawn[item.obj] = box
				end
				if Drawing then
					box.Color = self:Colour(item.cat)
				elseif box and box:FindFirstChild("Frame") then
					box.Frame.BorderColor3 = self:Colour(item.cat)
				end
				if self:Draw(item, box) then seen[item.obj] = true end
			end
		end
		for obj, box in pairs(self._drawn) do
			if not seen[obj] then
				self:Destroy(box)
				self._drawn[obj] = nil
			end
		end
	end

	function E:Start()
		self.State = true
		self._drawn = self._drawn or {}
		self._rec = self.Hub:Spawn(function()
			local last = 0
			while self._rec and self._rec.alive do
				if os.clock() - last >= self:Flag("refresh", 0.25) then
					last = os.clock()
					local ok, err = pcall(self.Step, self)
					if not ok then self.Hub:Warn("esp", tostring(err)) end
				end
				if self._rec and not self._rec.alive then break end
				RunService.Heartbeat:Wait()
			end
		end)
		self:Notify("esp on", "ok")
	end

	function E:Stop()
		self.State = false
		self.Hub:Kill(self._rec)
		self._rec = nil
		for obj, box in pairs(self._drawn or {}) do
			self:Destroy(box)
			self._drawn[obj] = nil
		end
		self:Notify("esp off", "warn")
	end

	function E:Toggle()
		if self.State then self:Stop() else self:Start() end
	end

	E.Hub = Hub
	Hub.Mods["modules/esp"] = E
end)

-- ================= modules/shop =================
Hub:Define("modules/shop", function(Hub)
	local S = {}

	function S:Notify(t, k)
		self.Hub:Notify("Shop", t, k)
	end

	function S:Store()
		local st = workspace:FindFirstChild("Shop")
		if not st then return end
		local out = {}
		for _, d in ipairs(st:GetDescendants()) do
			if d:IsA("Model") then
				local price = d:GetAttribute("Price")
				if price then
					table.insert(out, {
						name = d.Name,
						ref = d,
						price = price,
						owned = d:GetAttribute("Owned") == true,
						kind = d:GetAttribute("Kind") or "Rod",
					})
				end
			end
		end
		return out
	end

	function S:List()
		return self:Store() or {}
	end

	function S:Sort(list, by)
		table.sort(list, function(a, b)
			if by == "name" then return a.name < b.name end
			return a.price < b.price
		end)
		return list
	end

	function S:Cash()
		local stats = LP:FindFirstChild("leaderstats")
		local cash = stats and stats:FindFirstChild("Cash")
		return cash and cash.Value or 0
	end

	function S:Buy(item, quiet)
		if not item then return false end
		local ok = self.Hub.Remote:Fire("buy", item.ref)
		if ok and not quiet then self:Notify("bought " .. item.name, "ok") end
		return ok
	end

	function S:BestAffordable()
		local best
		for _, i in ipairs(self:List()) do
			if not i.owned and i.kind ~= "Bait" and i.price <= self:Cash() then
				if not best or i.price > best.price then best = i end
			end
		end
		return best
	end

	function S:BuyPreset(name)
		for _, i in ipairs(self:List()) do
			if i.name == name then return self:Buy(i) end
		end
		return false
	end

	function S:EquipPreset(name)
		for _, i in ipairs(self:List()) do
			if i.name == name then
				return self.Hub.Remote:Fire("equip", i.ref)
			end
		end
		return false
	end

	function S:Start()
		self.State = true
	end

	function S:Stop()
		self.State = false
	end

	function S:Toggle()
		if self.State then self:Stop() else self:Start() end
	end

	S.Hub = Hub
	Hub.Mods["modules/shop"] = S
end)

-- ================= modules/misc =================
Hub:Define("modules/misc", function(Hub)
	local M = {}

	function M:Flag(k, d)
		return self.Hub:Flag("misc." .. k, d)
	end

	function M:AntiAfk(on)
		if on then
			if self._afk then return end
			self._afk = self.Hub:On(LP.Idled, function()
				VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
				task.wait(0.1)
				VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
			end)
		else
			if self._afk then
				pcall(function() self._afk:Disconnect() end)
				self._afk = nil
			end
		end
	end

	function M:Fly(on)
		if not on then
			self.Hub:Kill(self._fly)
			self._fly = nil
			local root = self.Hub.Char:Root()
			if root then root.CFrame = root.CFrame end
			return
		end
		self._fly = self.Hub:Spawn(function()
			local vel = Instance.new("BodyVelocity")
			vel.MaxForce = Vector3.new(1e5, 1e5, 1e5)
			vel.Velocity = Vector3.zero
			local root = self.Hub.Char:Root()
			if not root then return end
			vel.Parent = root
			while self._fly and self._fly.alive do
				local move = Vector3.zero
				local cf = CAM.CFrame
				if UserInputService:IsKeyDown(Enum.KeyCode.W) then move += cf.LookVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.S) then move -= cf.LookVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.A) then move -= cf.RightVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.D) then move += cf.RightVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.Space) then move += Vector3.yAxis end
				if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then move -= Vector3.yAxis end
				vel.Velocity = move * self:Flag("flySpeed", 60)
				if self._fly and not self._fly.alive then break end
				RunService.Heartbeat:Wait()
			end
			vel:Destroy()
		end)
	end

	function M:Noclip(on)
		self._noclip = on
		if self._noclip then
			self.Hub:On(RunService.Stepped, function()
				if not self._noclip then return end
				local char = LP.Character
				if not char then return end
				for _, p in ipairs(char:GetDescendants()) do
					if p:IsA("BasePart") and p.CanCollide then p.CanCollide = false end
				end
			end)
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

	function M:AutoEvent(on)
		if not on then
			self.Hub:Kill(self._ev)
			self._ev = nil
			return
		end
		self._ev = self.Hub:Spawn(function()
			while self._ev and self._ev.alive do
				local ev = workspace:FindFirstChild("Events") or workspace:FindFirstChild("Event")
				if ev then
					local root = self.Hub.Char:Root()
					local target = ev:FindFirstChildWhichIsA("BasePart")
					if root and target then root.CFrame = target.CFrame end
				end
				if self._ev and not self._ev.alive then break end
				task.wait(2)
			end
		end)
	end

	function M:AutoQuest(on)
		if not on then
			self.Hub:Kill(self._q)
			self._q = nil
			return
		end
		self._q = self.Hub:Spawn(function()
			while self._q and self._q.alive do
				local q = workspace:FindFirstChild("Quest")
				if q then
					local root = self.Hub.Char:Root()
					local target = q:FindFirstChildWhichIsA("BasePart")
					if root and target then root.CFrame = target.CFrame end
				end
				if self._q and not self._q.alive then break end
				task.wait(2)
			end
		end)
	end

	function M:Reapply()
		local h = self.Hub.Char:Humanoid()
		if not h then return end
		h.WalkSpeed = self:Flag("speed", 16)
		h.JumpPower = self:Flag("jump", 50)
		if self._noclip then self:Noclip(true) end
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
		self:AutoEvent(false)
		self:AutoQuest(false)
	end

	M.Hub = Hub
	Hub.Mods["modules/misc"] = M
end)

-- ================= modules/webhook =================
Hub:Define("modules/webhook", function(Hub)
	local W = {}

	W.Queue = {}

	function W:Flag(k, d)
		return self.Hub:Flag("wh." .. k, d)
	end

	function W:Post(payload)
		local url = self:Flag("url", "")
		if url == "" then return false end
		if not request then return false end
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
		table.insert(self.Queue, { kind = kind, text = text, at = os.time() })
	end

	function W:Flush()
		if #self.Queue == 0 then return end
		local batch = self.Queue
		self.Queue = {}
		self:Post({
			username = "FischHub",
			embeds = {
				{
					title = "events",
					description = table.concat((function()
						local out = {}
						for _, e in ipairs(batch) do
							table.insert(out, ("`%s` %s"):format(e.kind, e.text))
						end
						return out
					end)(), "\n"),
				},
			},
		})
	end

	function W:Start()
		self.State = true
		self._rec = self.Hub:Spawn(function()
			while self._rec and self._rec.alive do
				local ok, err = pcall(self.Flush, self)
				if not ok then self.Hub:Warn("webhook", tostring(err)) end
				if self._rec and not self._rec.alive then break end
				task.wait(5)
			end
		end)
	end

	function W:Stop()
		self.State = false
		self.Hub:Kill(self._rec)
		self._rec = nil
	end

	function W:Toggle()
		if self.State then self:Stop() else self:Start() end
	end

	W.Hub = Hub
	Hub.Mods["modules/webhook"] = W
end)

-- ================= build =================
function Hub:BuildUI()
	local widgets = self:Require("modules/ui/widgets")
	local tabs = self:Require("modules/ui/tabs")
	local win = self:Require("modules/ui/window")
	local AF = self:Require("modules/autofish")
	local MG = self:Require("modules/minigame")
	local SL = self:Require("modules/sell")
	local TP = self:Require("modules/teleport")
	local ES = self:Require("modules/esp")
	local SH = self:Require("modules/shop")
	local MS = self:Require("modules/misc")
	local WH = self:Require("modules/webhook")

	win:Start()
	self.UI = win

	local body = win:Body()
	local names = { "Main", "Auto", "Sell", "Shop", "Teleport", "ESP", "Misc", "Settings" }
	local build = tabs:Build(win, names)

	tabs:Select("Main")
	local main = tabs:Group("Status")
	widgets:Label(main, "fisch hub 1.4.3")
	widgets:Button(main, "Status snapshot", function()
		local st = SL:Stats()
		local af = AF:State and "af:on" or "af:off"
		local box = ES:Count()
		widgets:Label(main, ("%s sold %d kept %d boxes %d"):format(af, st.sold, st.kept, box))
	end)
	widgets:Button(main, "Unload", function()
		self:Unload()
	end)

	local auto = tabs:Group("Fishing")
	local autoW
	autoW = widgets:Toggle(auto, "Auto fish", false, function(on)
		AF:Toggle()
		if autoW.State ~= AF.State then
			autoW.State = AF.State
			autoW:Render()
		end
	end)
	local solveW
	solveW = widgets:Toggle(auto, "Solver", false, function(on)
		MG:Toggle()
		if solveW.State ~= MG.State then
			solveW.State = MG.State
			solveW:Render()
		end
	end)
	widgets:Slider(auto, "Resilience", 0.1, 2, 0.5, function(v)
		self:Flag("mg.resilience", v)
	end)
	widgets:Dropdown(auto, "Min rarity", self.Math.Rarity, "Trash", function(v)
		self:Flag("af.minRarity", v)
	end)
	widgets:Toggle(auto, "Stop on fail", false, function(on)
		self:Flag("af.stopOnFail", on)
	end)
	widgets:Textbox(auto, "Webhook url", self:Flag("wh.url", ""), function(v)
		self:Flag("wh.url", v)
		WH:Start()
	end)

	local sell = tabs:Group("Selling")
	local sellW
	sellW = widgets:Toggle(sell, "Auto sell", false, function(on)
		SL:Toggle()
		if sellW.State ~= SL.State then
			sellW.State = SL.State
			sellW:Render()
		end
	end)
	widgets:Slider(sell, "Interval", 4, 60, 12, function(v)
		self:Flag("sell.interval", v)
	end)
	widgets:Dropdown(sell, "Keep above", self.Math.Rarity, "Uncommon", function(v)
		self:Flag("sell.minRarity", v)
	end)
	widgets:Textbox(sell, "Whitelist (comma)", self:Flag("sell.keep", ""), function(v)
		self:Flag("sell.keep", v)
	end)

	local shop = tabs:Group("Store")
	widgets:Label(shop, "cash: " .. tostring(SH:Cash()))
	local presets = (function()
		local o = {}
		for _, i in ipairs(SH:Sort(SH:List(), "price")) do table.insert(o, i.name) end
		return o
	end)()
	widgets:Dropdown(shop, "Rod", presets, presets[1], function(v)
		self:Flag("shop.preset", v)
	end)
	widgets:Button(shop, "Buy selected", function()
		SH:BuyPreset(self:Flag("shop.preset", ""))
	end)
	widgets:Button(shop, "Equip selected", function()
		SH:EquipPreset(self:Flag("shop.preset", ""))
	end)
	widgets:Button(shop, "Buy best affordable rod", function()
		local best = SH:BestAffordable()
		if best then SH:Buy(best, true) end
	end)

	local tp = tabs:Group("Travel")
	local pointBox
	widgets:Dropdown(tp, "Region", TP:Names(), "Moosewood", function(v)
		if pointBox then pointBox.set(v) end
	end)
	pointBox = widgets:Dropdown(tp, "Point", { "anchor" }, "anchor", function() end)
	widgets:Toggle(tp, "Lerp", false, function(on)
		self:Flag("tp.lerp", on)
	end)
	widgets:Button(tp, "Go", function()
		TP:Go(TP:Point(self:Flag("tp.region", "Moosewood")))
	end)
	widgets:Button(tp, "Land", function()
		TP:Land()
	end)

	local espG = tabs:Group("Boxes")
	widgets:Toggle(espG, "ESP master", false, function(on)
		ES:Toggle()
	end)
	for cat in pairs(ES.Cats) do
		widgets:Toggle(espG, cat, false, function(on)
			ES:Flag("on." .. cat, on)
		end)
		widgets:Dropdown(espG, "colour " .. cat, { "default" }, "default", function(v)
			ES:Colour(cat)
		end)
	end
	widgets:Slider(espG, "Refresh", 0.1, 1, 0.25, function(v)
		self:Flag("esp.refresh", v)
	end)

	local misc = tabs:Group("Movement")
	widgets:Toggle(misc, "Anti-AFK", true, function(on)
		MS:AntiAfk(on)
	end)
	widgets:Toggle(misc, "Fly", false, function(on)
		MS:Fly(on)
	end)
	widgets:Slider(misc, "Fly speed", 10, 200, 60, function(v)
		self:Flag("misc.flySpeed", v)
	end)
	widgets:Toggle(misc, "Noclip", false, function(on)
		MS:Noclip(on)
	end)
	widgets:Toggle(misc, "Hide players", false, function(on)
		MS:HidePlayers(on)
	end)
	widgets:Slider(misc, "Walk speed", 16, 200, 16, function(v)
		self:Flag("misc.speed", v)
		MS:Reapply()
	end)
	widgets:Slider(misc, "Jump", 50, 300, 50, function(v)
		self:Flag("misc.jump", v)
		MS:Reapply()
	end)

	local setG = tabs:Group("Profiles")
	local profiles = self.Config:List()
	widgets:Dropdown(setG, "Profile", profiles, profiles[1], function(v)
		self:Flag("cfg.preset", v)
	end)
	widgets:Button(setG, "Load", function()
		self.Config:Load(self:Flag("cfg.preset", "default"))
	end)
	widgets:Button(setG, "Save", function()
		self.Config:Save(self:Flag("cfg.preset", "default"))
	end)
	widgets:Button(setG, "New", function()
		local name = "p" .. tostring(os.time())
		self.Config:Save(name)
	end)

	local hookG = tabs:Group("Webhook")
	widgets:Textbox(hookG, "url", self:Flag("wh.url", ""), function(v)
		self:Flag("wh.url", v)
	end)
	widgets:Button(hookG, "Test", function()
		WH:Post({ content = "fisch hub online" })
	end)

	tabs:Select("Main")
	MS:Start()
	self:Notify("Hub", "loaded 1.4.3", "ok")
end

function Hub:Unload()
	self.Dead = true
	for _, mod in pairs(self.Mods) do
		if mod.Stop then pcall(mod.Stop, mod) end
	end
	for _, conn in ipairs(self.Connections) do
		pcall(function() conn:Disconnect() end)
	end
	for _, rec in ipairs(self.Threads) do
		pcall(self.Kill, self, rec)
	end
	if self.UI then pcall(self.UI.Destroy, self.UI) end
	local n = self:Require("modules/util/notify")
	if n then pcall(n.Stop, n) end
	if _G.FischHub == self then _G.FischHub = nil end
end

function Hub:Boot()
	if self.Dead then return end
	self.Char = self:Require("core/char")
	self.Remote = self:Require("core/remote")
	self.Config = self:Require("core/config")
	self.Math = self:Require("core/math")

	for _, path in ipairs({
		"core/char", "core/remote", "core/config", "core/math",
		"modules/util/notify", "modules/ui/widgets", "modules/ui/tabs", "modules/ui/window",
		"modules/autofish", "modules/minigame", "modules/sell", "modules/teleport",
		"modules/esp", "modules/shop", "modules/misc", "modules/webhook",
	}) do
		local mod = self:Require(path)
		if mod and mod.Start and not CORE[path] and not path:match("^modules/") then
			local ok, err = pcall(mod.Start, mod)
			if not ok then self:Warn("start " .. path, tostring(err)) end
		end
	end

	-- core modules need starting explicitly (they were skipped above)
	for _, path in ipairs({ "core/char", "core/remote", "core/config", "core/math" }) do
		local mod = self:Require(path)
		if mod and mod.Start then
			local ok, err = pcall(mod.Start, mod)
			if not ok then self:Warn("start " .. path, tostring(err)) end
		end
	end

	self:BuildUI()
end

_G.FischHub = Hub
Hub:Boot()
return Hub