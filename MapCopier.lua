--[[
	DELTA MAP COPIER
	Jalankan di dalam map orang lain (executor Delta / Synapse / Wave dsb).
	Menyalin seluruh map + assets (mesh, texture, decal, sound, sky, terrain, GUI)
	ke folder lokal "salinan_map", lalu bisa di-export ke file .rbxlx
	untuk di-import ke Roblox Studio (File > Import / drag ke Studio).

	Catatan: script TIDAK menyalin script game (bisa diaktifkan lewat toggle).
]]

local Players      = game:GetService("Players")
local Workspace    = game:GetService("Workspace")
local Lighting     = game:GetService("Lighting")
local Collection   = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local LP           = Players.LocalPlayer

if not LP then
	return warn("[MapCopier] Jalankan script ini di dalam game, bukan di menu.")
end

local CONFIG = {
	rootName      = "salinan_map",
	copyTerrain   = true,
	copyLighting  = true,
	copyScripts   = true,
	copyServices  = true,
	copyNPCs      = true,
	anchorAll     = false,   -- true = semua part di-anchor biar tidak jatuh
	streamScan    = true,    -- sapu area agar part streaming ikut termuat
	scanRadius    = 8192,
	scanStep      = 512,
	filePath      = "salinan_map.rbxlx",
}

local SERVICE_LIST = {
	"ReplicatedStorage", "ReplicatedFirst", "ServerStorage", "ServerScriptService",
	"StarterGui", "StarterPack", "StarterPlayer", "SoundService", "Teams", "Chat",
}

local assets   = {}   -- [assetId] = jumlah pemakaian
local scriptText = {}  -- [instance] = source / bytecode
local serviceFolders = {}
local stats    = { parts = 0, gui = 0, fx = 0, scripts = 0, skipped = 0 }
local running  = false
local stopped  = false
local chars    = {}

local function note(text)
	if typeof(print) == "function" then
		warn("[MapCopier] " .. text)
	end
end

local function contentId(value)
	if type(value) == "string" then
		local id = value:match("%d+")
		if id and (value:find("rbxassetid") or value:find("^%d+$")) then
			local key = "rbxassetid://" .. id
			assets[key] = (assets[key] or 0) + 1
		end
	end
	return value
end

-- ============================================================
-- GUI
-- ============================================================
local gui = Instance.new("ScreenGui")
gui.Name = "DeltaMapCopier"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 999
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = LP:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(300, 406)
frame.Position = UDim2.new(0, 16, 0.5, -186)
frame.BackgroundColor3 = Color3.fromRGB(18, 18, 21)
frame.BorderSizePixel = 0
frame.Active = true
frame.Draggable = true
frame.Parent = gui

Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 10)
local stroke = Instance.new("UIStroke", frame)
stroke.Color = Color3.fromRGB(48, 48, 56)
stroke.Thickness = 1

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Size = UDim2.new(1, -24, 0, 34)
title.Position = UDim2.new(0, 12, 0, 8)
title.Font = Enum.Font.GothamBold
title.TextSize = 14
title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = Color3.fromRGB(240, 240, 245)
title.Text = "MAP COPIER"
title.Parent = frame

local sub = Instance.new("TextLabel")
sub.BackgroundTransparency = 1
sub.Size = UDim2.new(1, -24, 0, 16)
sub.Position = UDim2.new(0, 12, 0, 28)
sub.Font = Enum.Font.Gotham
sub.TextSize = 10
sub.TextXAlignment = Enum.TextXAlignment.Left
sub.TextColor3 = Color3.fromRGB(130, 130, 142)
sub.Text = "salin semua asset & struktur map"
sub.Parent = frame

local function toggleButton(text, key, y)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -24, 0, 30)
	btn.Position = UDim2.new(0, 12, 0, y)
	btn.BackgroundColor3 = Color3.fromRGB(28, 28, 33)
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.Font = Enum.Font.Gotham
	btn.TextSize = 11
	btn.TextXAlignment = Enum.TextXAlignment.Left
	btn.TextColor3 = Color3.fromRGB(200, 200, 210)
	btn.Text = "  " .. text
	btn.Parent = frame
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)

	local dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(1, 0.5)
	dot.Position = UDim2.new(1, -10, 0.5, 0)
	dot.Size = UDim2.fromOffset(8, 8)
	dot.BorderSizePixel = 0
	dot.Parent = btn
	Instance.new("UICorner", dot).CornerRadius = UDim.new(1, 0)

	local function paint()
		local on = CONFIG[key]
		dot.BackgroundColor3 = on and Color3.fromRGB(90, 200, 130) or Color3.fromRGB(70, 70, 78)
		btn.TextColor3 = on and Color3.fromRGB(235, 235, 240) or Color3.fromRGB(120, 120, 130)
	end
	btn.MouseButton1Click:Connect(function()
		if running then return end
		CONFIG[key] = not CONFIG[key]
		paint()
	end)
	paint()
	return btn
end

toggleButton("Salin terrain (voxel)", "copyTerrain", 56)
toggleButton("Salin lighting / sky", "copyLighting", 90)
toggleButton("Sertakan script + source", "copyScripts", 124)
toggleButton("Sertakan NPC", "copyNPCs", 158)
toggleButton("Anchor semua part", "anchorAll", 192)
toggleButton("Sapu area streaming", "streamScan", 226)
toggleButton("Salin sistem (services)", "copyServices", 260)

local barBack = Instance.new("Frame")
barBack.Size = UDim2.new(1, -24, 0, 6)
barBack.Position = UDim2.new(0, 12, 0, 302)
barBack.BackgroundColor3 = Color3.fromRGB(34, 34, 40)
barBack.BorderSizePixel = 0
barBack.Parent = frame
Instance.new("UICorner", barBack).CornerRadius = UDim.new(1, 0)

local bar = Instance.new("Frame")
bar.Size = UDim2.new(0, 0, 1, 0)
bar.BackgroundColor3 = Color3.fromRGB(225, 120, 70)
bar.BorderSizePixel = 0
bar.Parent = barBack
Instance.new("UICorner", bar).CornerRadius = UDim.new(1, 0)

local status = Instance.new("TextLabel")
status.BackgroundTransparency = 1
status.Size = UDim2.new(1, -24, 0, 40)
status.Position = UDim2.new(0, 12, 0, 314)
status.Font = Enum.Font.Gotham
status.TextSize = 10
status.TextWrapped = true
status.TextXAlignment = Enum.TextXAlignment.Left
status.TextYAlignment = Enum.TextYAlignment.Top
status.TextColor3 = Color3.fromRGB(140, 140, 152)
status.Text = "Siap. Berdiri di map target, lalu tekan SALIN."
status.Parent = frame

local function makeButton(text, x, width, color, y)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(0, width, 0, 32)
	btn.Position = UDim2.new(0, x, 0, y)
	btn.BackgroundColor3 = color
	btn.BorderSizePixel = 0
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 11
	btn.TextColor3 = Color3.fromRGB(245, 245, 248)
	btn.Text = text
	btn.Parent = frame
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
	return btn
end

local btnCopy   = makeButton("SALIN MAP", 12, 130, Color3.fromRGB(210, 100, 55), 360)
local btnExport = makeButton("SIMPAN .rbxl", 150, 100, Color3.fromRGB(52, 52, 60), 360)
local btnStop   = makeButton("STOP", 258, 30, Color3.fromRGB(52, 52, 60), 360)
btnExport.Visible = false

local function setProgress(done, total, text)
	bar.Size = UDim2.new(math.clamp(done / math.max(total, 1), 0, 1), 0, 1, 0)
	if text then status.Text = text end
end

local function summary()
	return ("Part: %d  GUI: %d  FX: %d  Script: %d  Asset: %d"):format(
		stats.parts, stats.gui, stats.fx, stats.scripts, (function()
			local n = 0
			for _ in pairs(assets) do n += 1 end
			return n
		end)())
end

-- ============================================================
-- Property whitelist per class
-- ============================================================
local BASE_PART = {
	"Name", "Anchored", "CanCollide", "CanTouch", "CanQuery", "CastShadow", "Locked",
	"Massless", "Transparency", "Reflectance", "Color", "Material", "Size", "CFrame",
	"CustomPhysicalProperties", "TopSurface", "BottomSurface", "LeftSurface",
	"RightSurface", "FrontSurface", "BackSurface",
}

local PROPS = {
	Part = { "Shape" },
	MeshPart = { "MeshId", "TextureID", "RenderFidelity", "DoubleSided", "CollisionFidelity" },
	SpecialMesh = { "MeshId", "TextureId", "Scale", "Offset", "MeshType", "VertexColor" },
	Decal = { "Texture", "Color3", "Transparency", "Face", "ZIndex" },
	Texture = { "Texture", "Color3", "Transparency", "Face", "StudsPerTileU", "StudsPerTileV" },
	SurfaceAppearance = { "ColorMap", "MetalnessMap", "NormalMap", "RoughnessMap", "AlphaMode", "Color" },
	ParticleEmitter = {
		"Texture", "Color", "Size", "Transparency", "Rate", "Speed", "Lifetime", "LightEmission",
		"LightInfluence", "Orientation", "SpreadAngle", "Acceleration", "Drag", "EmissionDirection",
		"Enabled", "ZOffset", "Rotation", "Shape", "ShapeStyle", "ShapePartial", "Squash",
	},
	Beam = {
		"Texture", "Color", "Width0", "Width1", "Transparency", "CurveSize0", "CurveSize1",
		"LightEmission", "LightInfluence", "FaceCamera", "Segments", "Enabled", "ZOffset",
	},
	Trail = { "Texture", "Color", "Transparency", "WidthScale", "Lifetime", "LightEmission", "FaceCamera", "Enabled" },
	PointLight = { "Brightness", "Color", "Range", "Shadows", "Enabled" },
	SpotLight = { "Brightness", "Color", "Range", "Shadows", "Enabled", "Angle", "Face" },
	SurfaceLight = { "Brightness", "Color", "Range", "Shadows", "Enabled", "Angle", "Face" },
	Sound = {
		"SoundId", "Volume", "PlaybackSpeed", "RollOffMode", "RollOffMinDistance",
		"RollOffMaxDistance", "Looped", "EmitterSize", "TimePosition",
	},
	Attachment = { "CFrame", "Position", "Orientation", "Axis", "SecondaryAxis", "Visible" },
	Motor6D = { "CFrame", "Transform" },
	Weld = { "CFrame" },
	Humanoid = {
		"Health", "MaxHealth", "WalkSpeed", "JumpPower", "JumpHeight", "HipHeight", "RigType",
		"DisplayDistanceType", "NameDisplayDistance", "HealthDisplayDistance", "MaxSlopeAngle",
		"AutoRotate", "AutoJumpEnabled", "UseJumpPower",
	},
	Tool = { "RequiresHandle", "CanBeDropped", "TextureId", "Enabled" },
	Seat = { "Disabled" },
	VehicleSeat = { "MaxSpeed", "Torque", "TurnSpeed" },
	ProximityPrompt = {
		"ActionText", "ObjectText", "HoldDuration", "MaxActivationDistance", "RequiresLineOfSight",
		"Style", "KeyboardKeyCode", "GamepadKeyCode", "ClickablePrompt", "Enabled",
	},
	ClickDetector = { "MaxActivationDistance", "CursorIcon" },
	SpawnLocation = { "Neutral", "AllowTeamChangeOnTouch", "Duration", "Enabled", "TeamColor" },
	ForceField = { "Visible" },
	Smoke = { "Color", "Opacity", "RiseVelocity", "Size" },
	Fire = { "Color", "SecondaryColor", "Heat", "Size" },
	Sparkles = { "Color", "SparkleColor" },
	Model = { "PrimaryPart" },
	WorldModel = { "PrimaryPart" },
	BillboardGui = { "Size", "StudsOffset", "StudsOffsetWorldSpace", "AlwaysOnTop", "LightInfluence", "MaxDistance", "ZIndexBehavior", "Active", "Brightness", "Adornee" },
	SurfaceGui = { "Size", "AlwaysOnTop", "LightInfluence", "MaxDistance", "ZIndexBehavior", "Face", "Active", "Brightness", "ClipsDescendants", "Adornee" },
	ScreenGui = { "DisplayOrder", "IgnoreGuiInset", "ResetOnSpawn", "ZIndexBehavior" },
	TextLabel = { "Text", "TextColor3", "TextStrokeColor3", "TextStrokeTransparency", "TextSize", "TextScaled", "TextWrapped", "RichText", "Font", "FontFace", "BackgroundColor3", "BackgroundTransparency", "BorderSizePixel", "BorderColor3", "TextXAlignment", "TextYAlignment", "TextTruncate", "ZIndex", "Visible", "Rotation", "LineHeight", "MaxVisibleGraphemes" },
	TextButton = { "Text", "TextColor3", "TextStrokeColor3", "TextStrokeTransparency", "TextSize", "TextScaled", "TextWrapped", "RichText", "Font", "FontFace", "BackgroundColor3", "BackgroundTransparency", "BorderSizePixel", "BorderColor3", "TextXAlignment", "TextYAlignment", "ZIndex", "Visible", "Rotation", "AutoButtonColor" },
	ImageLabel = { "Image", "ImageColor3", "ImageTransparency", "ImageRectOffset", "ImageRectSize", "ScaleType", "SliceCenter", "SliceScale", "TileSize", "BackgroundColor3", "BackgroundTransparency", "ZIndex", "Visible", "Rotation" },
	ImageButton = { "Image", "ImageColor3", "ImageTransparency", "ImageRectOffset", "ImageRectSize", "ScaleType", "SliceCenter", "SliceScale", "TileSize", "BackgroundColor3", "BackgroundTransparency", "ZIndex", "Visible", "HoverImage", "PressedImage" },
	Frame = { "BackgroundColor3", "BackgroundTransparency", "BorderSizePixel", "BorderColor3", "ClipsDescendants", "Size", "Position", "AnchorPoint", "Visible", "ZIndex", "Rotation" },
	ScrollingFrame = { "BackgroundColor3", "BackgroundTransparency", "BorderSizePixel", "BorderColor3", "ClipsDescendants", "Size", "Position", "AnchorPoint", "Visible", "ScrollingEnabled", "CanvasSize", "ScrollBarThickness", "AutomaticCanvasSize", "ScrollBarImageColor3" },
	UIListLayout = { "Padding", "FillDirection", "SortOrder", "HorizontalAlignment", "VerticalAlignment", "Wraps" },
	UIGridLayout = { "CellSize", "CellPadding", "FillDirection", "SortOrder", "HorizontalAlignment", "VerticalAlignment" },
	UIPadding = { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" },
	UICorner = { "CornerRadius" },
	UIStroke = { "Color", "Thickness", "ApplyStrokeMode", "Transparency", "LineJoinMode" },
	UIGradient = { "Color", "Transparency", "Rotation", "Offset", "Enabled" },
	UIAspectRatioConstraint = { "AspectRatio", "AspectType", "DominantAxis" },
	UISizeConstraint = { "MinSize", "MaxSize" },
	UIScale = { "Scale" },
	UIShadow = { "BlurRadius", "Color", "Offset", "Transparency" },
	ViewportFrame = { "Ambient", "LightColor", "LightDirection", "ImageColor3", "ImageTransparency", "BackgroundColor3", "BackgroundTransparency", "Size", "Position", "Visible" },
	Atmosphere = { "Density", "Offset", "Color", "Decay", "Glare", "Haze" },
	Sky = { "SkyboxBk", "SkyboxDn", "SkyboxFt", "SkyboxLf", "SkyboxRt", "SkyboxUp", "StarCount", "SunAngularSize", "MoonAngularSize", "CelestialBodiesShown", "SunTextureId", "MoonTextureId" },
	ValueBase = { "Value" },
	Terrain = {},
	Highlight = { "Adornee", "FillColor", "OutlineColor", "FillTransparency", "OutlineTransparency", "DepthMode", "Enabled" },
	Explosion = { "Position", "BlastRadius", "BlastPressure", "DestroyJointRadiusPercent", "Visible" },
	Configuration = {},
	Script = { "Disabled", "RunContext" },
	LocalScript = { "Disabled" },
	ModuleScript = {},
}

local REF_PROPS = {
	"Part0", "Part1", "Attachment0", "Attachment1", "Adornee", "Part", "PrimaryPart",
	"SeatWeld", "PlayerToHideFrom",
}

local SKIP_CLASS = {
	Player = true, Camera = true, Terrain = true, HiddenSurfaceRemovalModifier = true,
	ScriptDebugger = true, SelectionBox = true, Clouds = true, StreamingIntegrityMode = true,
	FlyweightService = true, TeamColor = true, TerrainDetail = true,
}

local SKIP_NAME = {
	Camera = true, Terrain = true, Baseplate = false,
}

local function cloneClass(class)
	if SKIP_CLASS[class] then return nil end
	if class == "Script" or class == "LocalScript" or class == "ModuleScript" then
		return CONFIG.copyScripts and Instance.new(class) or nil
	end
	local ok, inst = pcall(Instance.new, class)
	return ok and inst or nil
end

local function read(inst, prop)
	local ok, value = pcall(function() return inst[prop] end)
	if ok then return value end
	return nil
end

local function writeProp(inst, prop, value)
	if value == nil then return end
	if typeof(value) == "string" and prop ~= "Name" and prop ~= "Parent" then
		contentId(value)
	end
	pcall(function() inst[prop] = value end)
end

local function copyProps(src, dst)
	local class = src.ClassName
	local list = PROPS[class]
	if not list then return end
	for _, prop in ipairs(list) do writeProp(dst, prop, read(src, prop)) end
end

local function grabSource(src)
	local ok, value = pcall(function() return src.Source end)
	if ok and type(value) == "string" and #value > 2 and value ~= " " then return value, true end
	for _, name in ipairs({ "decompile", "getdecompiled" }) do
		local fn = rawget(_G, name) or rawget(getfenv(0), name)
		if type(fn) == "function" then
			local ok2, result = pcall(fn, src)
			if ok2 and type(result) == "string" and #result > 2 then return result, true end
		end
	end
	if type(getscriptbytecode) == "function" then
		local ok2, result = pcall(getscriptbytecode, src)
		if ok2 and type(result) == "string" and #result > 2 then return result, false end
	end
	return nil, false
end

local function copyBasePart(src, dst)
	for _, prop in ipairs(BASE_PART) do
		writeProp(dst, prop, read(src, prop))
	end
	if CONFIG.anchorAll and dst:IsA("BasePart") then dst.Anchored = true end
end

local function playerCharacterSet()
	local set = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then set[plr.Character] = true end
		if plr == LP then
			for _, descendant in ipairs(plr.Character and plr.Character:GetDescendants() or {}) do
				set[descendant] = true
			end
		end
	end
	return set
end

local function shouldSkip(inst, chars)
	if inst:IsA("Camera") or inst:IsA("Terrain") then return true end
	if chars[inst] then return true end
	if inst.Name == CONFIG.rootName or inst.Name == CONFIG.rootName .. "_lighting" then return true end
	if not CONFIG.copyNPCs and inst.Parent == Workspace and inst:FindFirstChildOfClass("Humanoid") then return true end
	if inst == gui or inst:IsDescendantOf(gui) then return true end
	return false
end

-- ------------------------------------------------------------
-- Streaming sweep: minta server mengirim area di sekitar pivot
-- ------------------------------------------------------------
local function sweepStreams(pivot, report)
	if not CONFIG.streamScan then return end
	if not LP.RequestStreamAroundAsync then return end
	Workspace.StreamingEnabled = Workspace.StreamingEnabled

	local points, radius = {}, 0
	while radius < CONFIG.scanRadius do
		radius += CONFIG.scanStep
		for i = 0, 7 do
			local angle = math.rad(i * 45)
			local p = pivot + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
			table.insert(points, p)
		end
	end
	for index, point in ipairs(points) do
		if stopped then break end
		pcall(function() LP:RequestStreamAroundAsync(point, 4) end)
		report(index, #points, ("streaming area %d/%d"):format(index, #points))
		task.wait(0.15)
	end
end

-- ------------------------------------------------------------
-- Terrain
-- ------------------------------------------------------------
local function copyTerrain(report)
	local src = Workspace.Terrain
	local dst = src:Clone()
	dst.Name = "Terrain"
	dst.Parent = Workspace
	for _, prop in ipairs({ "WaterColor", "WaterTransparency", "WaterWaveSize", "WaterWaveStrength", "Decoration" }) do
		pcall(function() dst[prop] = src[prop] end)
	end
	pcall(function() dst.MaterialColors = src.MaterialColors end)

	local ok, bounds = pcall(function() return src:GetBoundingBox() end)
	if not ok or not bounds then return dst end

	local maxExt = src.MaxExtents
	local size = Vector3.new(
		math.min(bounds.Size.X + 32, maxExt.X),
		math.min(bounds.Size.Y + 32, maxExt.Y),
		math.min(bounds.Size.Z + 32, maxExt.Z)
	)
	local min = bounds.Position - size / 2
	local step = 4
	local chunk = Vector3.new(256, 160, 256)
	size = Vector3.new(
		math.ceil(size.X / step) * step,
		math.ceil(size.Y / step) * step,
		math.ceil(size.Z / step) * step
	)

	local total = math.ceil(size.X / chunk.X) * math.ceil(size.Y / chunk.Y) * math.ceil(size.Z / chunk.Z)
	local index = 0
	for x = 0, size.X - 1, chunk.X do
		for y = 0, size.Y - 1, chunk.Y do
			for z = 0, size.Z - 1, chunk.Z do
				index += 1
				if stopped then return dst end
				local block = Vector3.new(
					math.min(chunk.X, size.X - x),
					math.min(chunk.Y, size.Y - y),
					math.min(chunk.Z, size.Z - z)
				)
				local region = Region3.new(min + Vector3.new(x, y, z), min + Vector3.new(x, y, z) + block)
				local readOk, materials, occupancy = pcall(function()
					return src:ReadVoxels(region, step)
				end)
				if readOk and materials then
					pcall(function() dst:WriteVoxels(region, step, materials, occupancy) end)
				end
				if index % 4 == 0 then
					report(index, total, ("terrain %d/%d"):format(index, total))
					task.wait()
				end
			end
		end
	end
	report(total, total, "terrain selesai")
	return dst
end

-- ------------------------------------------------------------
-- Main tree copy
-- ------------------------------------------------------------
local function copyTree(srcRoot, dstRoot, report)
	local map, pending, made = {}, {}, {}
	local queue = {}
	local total = 0

	for _, child in ipairs(srcRoot:GetChildren()) do
		if not shouldSkip(child, chars) then
			table.insert(queue, { src = child, parent = dstRoot })
			total += 1
		end
	end

	while #queue > 0 do
		local item = table.remove(queue)
		if stopped then break end
		local src, parent = item.src, item.parent
		local inst = cloneClass(src.ClassName)
		if inst then
			if inst:IsA("BasePart") then
				stats.parts += 1
			elseif src:IsA("GuiObject") or src:IsA("LayerCollector") then
				stats.gui += 1
			elseif src:IsA("ParticleEmitter") or src:IsA("Beam") or src:IsA("Trail") then
				stats.fx += 1
			elseif src:IsA("Script") or src:IsA("LuaSourceContainer") then
				stats.scripts += 1
			end

			if src:IsA("LuaSourceContainer") then
				local source, isText = grabSource(src)
				if source and CONFIG.copyScripts then
					scriptText[inst] = { text = source, isText = isText, name = src.Name }
					pcall(function() inst.Source = source end)
				else
					pcall(function() inst.Source = "-- source tidak terbaca oleh executor" end)
				end
				if src:IsA("BaseScript") then
					pcall(function() inst.Disabled = src.Disabled end)
					local okCtx, ctx = pcall(function() return src.RunContext end)
					if okCtx and ctx then pcall(function() inst.RunContext = ctx end) end
				end
			else
				copyProps(src, inst)
				if inst:IsA("BasePart") then copyBasePart(src, inst) end
				if not PROPS[src.ClassName] and src:IsA("ValueBase") then
					writeProp(inst, "Value", read(src, "Value"))
				end
			end

			local props = {}
			for _, prop in ipairs(REF_PROPS) do
				local target = read(src, prop)
				if target then props[prop] = target end
			end
			pending[inst] = props
			map[src] = inst

			for attr, value in pairs(src:GetAttributes()) do
				pcall(function() inst:SetAttribute(attr, value) end)
			end
			for _, tag in ipairs(Collection:GetTags(src)) do
				pcall(function() Collection:AddTag(inst, tag) end)
			end
			table.insert(made, inst)
			inst.Parent = parent
		end

		local target = inst or parent
		for _, child in ipairs(src:GetChildren()) do
			if not shouldSkip(child, chars) then
				table.insert(queue, { src = child, parent = target })
				total += 1
			end
		end
		if #made % 40 == 0 and #made > 0 then
			report(#made, math.max(total, #made), ("menyalin %d instance"):format(#made))
			task.wait()
		end
	end

	for inst, props in pairs(pending) do
		for prop, target in pairs(props) do
			local mapped = map[target]
			if mapped then pcall(function() inst[prop] = mapped end) end
		end
		if not inst.Parent then pcall(function() inst.Parent = dstRoot end) end
	end
	return made
end

-- ============================================================
-- Export .rbxlx
-- ============================================================
local TOKEN_PROPS = {
	Material = true, Shape = true, Face = true, RenderFidelity = true, CollisionFidelity = true,
	MeshType = true, EmissionDirection = true, ShapeStyle = true, AlphaMode = true, Style = true,
	FillDirection = true, SortOrder = true, HorizontalAlignment = true, VerticalAlignment = true,
	TextXAlignment = true, TextYAlignment = true, TextTruncate = true, ScaleType = true,
	ZIndexBehavior = true, RollOffMode = true, RigType = true, DisplayDistanceType = true,
	AutomaticCanvasSize = true, AspectType = true, DominantAxis = true, ApplyStrokeMode = true,
	LineJoinMode = true, TopSurface = true, BottomSurface = true, LeftSurface = true,
	RightSurface = true, FrontSurface = true, BackSurface = true, KeyboardKeyCode = true,
	GamepadKeyCode = true,
}

local INT_PROPS = {
	ZIndex = true, TextSize = true, BorderSizePixel = true, Segments = true, StarCount = true,
	SunAngularSize = true, MoonAngularSize = true, DisplayOrder = true, MaxVisibleGraphemes = true,
	TeamColor = true,
}

local CONTENT_PROPS = {
	Texture = true, TextureID = true, MeshId = true, SoundId = true, Image = true,
	HoverImage = true, PressedImage = true, ColorMap = true, MetalnessMap = true,
	NormalMap = true, RoughnessMap = true, SkyboxBk = true, SkyboxDn = true, SkyboxFt = true,
	SkyboxLf = true, SkyboxRt = true, SkyboxUp = true, SunTextureId = true, MoonTextureId = true,
	TextureId = true,
}

local XML = {}
local refCount = 0
local refOf = {}

local function esc(text)
	return (tostring(text):gsub("[&<>\"']", {
		["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;", ["'"] = "&apos;",
	}))
end

local function push(text) table.insert(XML, text) end

local function colorUint(color)
	local r = math.floor(math.clamp(color.R, 0, 1) * 255 + 0.5)
	local g = math.floor(math.clamp(color.G, 0, 1) * 255 + 0.5)
	local b = math.floor(math.clamp(color.B, 0, 1) * 255 + 0.5)
	return r + g * 256 + b * 65536
end

local function isContent(text)
	return type(text) == "string" and (text:find("rbxasset") or text:find("rbxthumb") or text:find("^http"))
end

local function serialize(prop, value)
	local kind = typeof(value)
	if kind == "string" then
		if CONTENT_PROPS[prop] or isContent(value) then
			push(('<Content name="%s"><url>%s</url></Content>'):format(prop, esc(value)))
		else
			push(('<string name="%s">%s</string>'):format(prop, esc(value)))
		end
	elseif kind == "boolean" then
		push(('<bool name="%s">%s</bool>'):format(prop, tostring(value)))
	elseif kind == "number" then
		if TOKEN_PROPS[prop] then
			push(('<token name="%s">%d</token>'):format(prop, math.floor(value)))
		elseif INT_PROPS[prop] then
			push(('<int name="%s">%d</int>'):format(prop, math.floor(value)))
		else
			push(('<float name="%s">%s</float>'):format(prop, tostring(value)))
		end
	elseif kind == "EnumItem" then
		push(('<token name="%s">%d</token>'):format(prop, value.Value))
	elseif kind == "Color3" then
		push(('<Color3uint8 name="%s">%d</Color3uint8>'):format(prop, colorUint(value)))
	elseif kind == "BrickColor" then
		push(('<int name="%s">%d</int>'):format(prop, value.Number))
	elseif kind == "Vector2" then
		push(('<Vector2 name="%s"><X>%s</X><Y>%s</Y></Vector2>'):format(prop, value.X, value.Y))
	elseif kind == "Vector3" then
		local name = prop == "Size" and "size" or prop
		push(('<Vector3 name="%s"><X>%s</X><Y>%s</Y><Z>%s</Z></Vector3>'):format(name, value.X, value.Y, value.Z))
	elseif kind == "UDim2" then
		push(('<UDim2 name="%s"><XS>%d</XS><XO>%d</XO><YS>%d</YS><YO>%d</YO></UDim2>'):format(
			prop, value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset))
	elseif kind == "UDim" then
		push(('<UDim name="%s"><S>%d</S><O>%d</O></UDim>'):format(prop, value.Scale, value.Offset))
	elseif kind == "CFrame" then
		local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = value:GetComponents()
		push(('<CoordinateFrame name="%s"><X>%s</X><Y>%s</Y><Z>%s</Z><R00>%s</R00><R01>%s</R01><R02>%s</R02><R10>%s</R10><R11>%s</R11><R12>%s</R12><R20>%s</R20><R21>%s</R21><R22>%s</R22></CoordinateFrame>'):format(
			prop, x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22))
	elseif kind == "NumberSequence" then
		push(('<NumberSequence name="%s"><keypoints>'):format(prop))
		for _, kp in ipairs(value.Keypoints) do
			push(('<Keypoint time="%s"><value>%s</value><envelope>%s</envelope></Keypoint>'):format(kp.Time, kp.Value, kp.Envelope))
		end
		push("</keypoints></NumberSequence>")
	elseif kind == "ColorSequence" then
		push(('<ColorSequence name="%s"><keypoints>'):format(prop))
		for _, kp in ipairs(value.Keypoints) do
			push(('<Keypoint time="%s"><value><R>%s</R><G>%s</G><B>%s</B></value></Keypoint>'):format(
				kp.Time, kp.Value.R, kp.Value.G, kp.Value.B))
		end
		push("</keypoints></ColorSequence>")
	elseif kind == "NumberRange" then
		push(('<NumberRange name="%s"><min>%s</min><max>%s</max></NumberRange>'):format(prop, value.Min, value.Max))
	elseif kind == "Rect" then
		push(('<Rect2D name="%s"><min><X>%s</X><Y>%s</Y></min><max><X>%s</X><Y>%s</Y></max></Rect2D>'):format(
			prop, value.Min.X, value.Min.Y, value.Max.X, value.Max.Y))
	end
end

local function refFor(inst)
	if not refOf[inst] then
		refCount += 1
		refOf[inst] = "RBX" .. refCount
	end
	return refOf[inst]
end

local MATERIAL_COLORS = {
	[Enum.Material.Grass] = Color3.fromRGB(96, 132, 62),
	[Enum.Material.LeafyGrass] = Color3.fromRGB(98, 140, 66),
	[Enum.Material.Ground] = Color3.fromRGB(110, 90, 60),
	[Enum.Material.Mud] = Color3.fromRGB(78, 62, 46),
	[Enum.Material.Sand] = Color3.fromRGB(190, 170, 120),
	[Enum.Material.Sandstone] = Color3.fromRGB(160, 130, 90),
	[Enum.Material.Rock] = Color3.fromRGB(110, 110, 110),
	[Enum.Material.Basalt] = Color3.fromRGB(60, 60, 62),
	[Enum.Material.Slate] = Color3.fromRGB(80, 82, 88),
	[Enum.Material.Snow] = Color3.fromRGB(240, 245, 250),
	[Enum.Material.Ice] = Color3.fromRGB(160, 200, 225),
	[Enum.Material.Water] = Color3.fromRGB(40, 100, 160),
	[Enum.Material.Asphalt] = Color3.fromRGB(70, 70, 72),
	[Enum.Material.Concrete] = Color3.fromRGB(150, 150, 150),
	[Enum.Material.Brick] = Color3.fromRGB(140, 70, 60),
	[Enum.Material.WoodPlanks] = Color3.fromRGB(140, 105, 60),
	[Enum.Material.Cobblestone] = Color3.fromRGB(100, 100, 96),
}

-- terrain diubah menjadi part kasar (hanya untuk file export)
local function terrainToParts(srcTerrain)
	local ok, bounds = pcall(function() return srcTerrain:GetBoundingBox() end)
	if not ok or not bounds or bounds.Size.Magnitude < 1 then return end
	local step = 32
	local size = Vector3.new(
		math.ceil((bounds.Size.X + step) / step) * step,
		math.ceil((bounds.Size.Y + step) / step) * step,
		math.ceil((bounds.Size.Z + step) / step) * step
	)
	local min = bounds.Position - size / 2
	local region = Region3.new(min, min + size)
	local readOk, mats, occ = pcall(function() return srcTerrain:ReadVoxels(region, step) end)
	if not readOk or not mats then return end

	push('<Item class="Folder" referent="' .. refFor(srcTerrain) .. '"><Properties><string name="Name">TERRAIN_GRID</string></Properties>')
	local count, full = 0, false

	for y = 1, mats.Size.Y do
		if full then break end
		for z = 1, mats.Size.Z do
			if full then break end
			local runStart = nil
			for x = 1, mats.Size.X do
				local solid = occ[x][y][z] >= 0.5
				if solid and not runStart then runStart = x end
				if runStart and (not solid or x == mats.Size.X) then
					local xEnd = solid and x or x - 1
					local length = (xEnd - runStart + 1) * step
					local pos = min + Vector3.new((runStart - 1) * step + length / 2, (y - 1) * step + step / 2, (z - 1) * step + step / 2)
					local mat = mats[runStart][y][z]
					local color = MATERIAL_COLORS[mat] or Color3.fromRGB(110, 110, 110)
					count += 1
					push('<Item class="Part" referent="' .. refFor({}) .. '"><Properties>')
					push('<string name="Name">terrain</string><bool name="Anchored">true</bool><bool name="CanCollide">true</bool>')
					push(('<CoordinateFrame name="CFrame"><X>%s</X><Y>%s</Y><Z>%s</Z>'):format(pos.X, pos.Y, pos.Z))
					push('<R00>1</R00><R01>0</R01><R02>0</R02><R10>0</R10><R11>1</R11><R12>0</R12><R20>0</R20><R21>0</R21><R22>1</R22></CoordinateFrame>')
					push(('<Vector3 name="size"><X>%s</X><Y>%s</Y><Z>%s</Z></Vector3>'):format(length, step, step))
					push(('<token name="Material">%d</token>'):format(mat.Value))
					push(('<Color3uint8 name="Color">%d</Color3uint8>'):format(colorUint(color)))
					push('</Properties></Item>')
					runStart = nil
					if count >= 25000 then full = true break end
				end
			end
		end
	end
	push('</Item>')
end

local function assignRefs(inst)
	refFor(inst)
	for _, child in ipairs(inst:GetChildren()) do
		if not child:IsA("Terrain") then assignRefs(child) end
	end
end

local function writeInstance(inst, depth)
	if not inst or inst.ClassName == "Terrain" then return end
	local svcName = serviceFolders[inst]
	if svcName then
		push(('%s<Item class="%s" referent="%s"><Properties><string name="Name">%s</string></Properties>'):format(
			string.rep("\t", depth), svcName, refFor(inst), svcName))
		for _, child in ipairs(inst:GetChildren()) do writeInstance(child, depth + 1) end
		push('</Item>')
		return
	end
	local ref = refFor(inst)
	push(('%s<Item class="%s" referent="%s"><Properties>'):format(string.rep("\t", depth), inst.ClassName, ref))
	push(('<string name="Name">%s</string>'):format(esc(inst.Name)))

	local list = {}
	if inst:IsA("BasePart") then
		for _, prop in ipairs(BASE_PART) do list[prop] = true end
	end
	for _, prop in ipairs(PROPS[inst.ClassName] or {}) do list[prop] = true end
	if inst:IsA("ValueBase") then list.Value = true end
	list.Name = nil

	for prop in pairs(list) do
		local value = read(inst, prop)
		if value ~= nil then pcall(serialize, prop, value) end
	end
	local saved = scriptText[inst]
	if saved and saved.isText then
		push(('<ProtectedString name="Source"><![CDATA[%s]]></ProtectedString>'):format(
			saved.text:gsub("%z", ""):gsub("]]>", "]]]]><![CDATA[>")))
	end
	for _, prop in ipairs(REF_PROPS) do
		local target = read(inst, prop)
		if target and refOf[target] then
			push(('<Ref name="%s">%s</Ref>'):format(prop, refOf[target]))
		end
	end
	push('</Properties>')

	for _, child in ipairs(inst:GetChildren()) do writeInstance(child, depth + 1) end
	push('</Item>')
end

local function buildXML(root, lightingFolder, terrain)
	XML, refCount, refOf, serviceFolders = {}, 0, {}, {}
	for _, child in ipairs(root:GetChildren()) do
		local name = child.Name:match("^SERVICE_(.+)$")
		if name then
			local ok, svc = pcall(function() return game:GetService(name) end)
			if ok and svc then
				serviceFolders[child] = name
				assignRefs(child)
			end
		end
	end
	assignRefs(root)
	if lightingFolder then
		for _, child in ipairs(lightingFolder:GetChildren()) do assignRefs(child) end
	end
	push('<roblox version="4"><External>null</External><External>nil</External>')
	for folder, name in pairs(serviceFolders) do
		if folder.Parent then writeInstance(folder, 0) end
	end
	push('<Item class="Workspace" referent="RBX0"><Properties><string name="Name">Workspace</string></Properties>')
	for _, child in ipairs(root:GetChildren()) do
		if not serviceFolders[child] then writeInstance(child, 1) end
	end
	if terrain then terrainToParts(terrain) end
	push('</Item>')
	if lightingFolder then
		push('<Item class="Lighting" referent="RBX0L"><Properties><string name="Name">Lighting</string></Properties>')
		for _, child in ipairs(lightingFolder:GetChildren()) do writeInstance(child, 1) end
		push('</Item>')
	end
	push('</roblox>')
	return table.concat(XML)
end

local function saveFile(xml)
	local stamp = os.date("%Y-%m-%d_%H-%M")
	local name = ("salinan_map_%s.rbxlx"):format(stamp)
	if writefile then
		local ok, err = pcall(writefile, name, xml)
		if ok then return name end
		note("writefile gagal: " .. tostring(err))
	end
	if setclipboard then
		pcall(setclipboard, xml)
		return "clipboard (" .. math.floor(#xml / 1024) .. " KB)"
	end
	return nil
end

local function moveFile(from, to)
	if not readfile or not writefile then return false end
	local ok, data = pcall(readfile, from)
	if not ok or not data then return false end
	local wrote = pcall(writefile, to, data)
	if wrote and delfile then pcall(delfile, from) end
	return wrote
end

local function newestPlace()
	if not listfiles then return nil end
	for _, name in ipairs(listfiles("")) do
		if name:match("%.rbxl$") and (not isfile or isfile(name)) then return name end
	end
	return nil
end

-- pakai saveinstance bawaan executor: hasilnya .rbxl biner, satu file
local function nativeSave(name)
	local fn = rawget(_G, "saveinstance") or rawget(getfenv(0), "saveinstance")
	if type(fn) ~= "function" then return false, "saveinstance() tidak tersedia di executor ini" end
	if isfile and isfile(name) and delfile then pcall(delfile, name) end

	local ok, err = pcall(fn, { FileName = name, ShowStatus = true, IgnoreList = {} })
	if not ok then
		pcall(fn, name)
	end

	for _ = 1, 40 do
		if not isfile or isfile(name) then break end
		task.wait(0.1)
	end
	if isfile and isfile(name) then
		return true
	end
	-- sebagian versi menulis nama sendiri, ambil hasil terbaru
	local fallback = newestPlace()
	if fallback and fallback ~= name and moveFile(fallback, name) then
		return true
	end
	return false, tostring(err)
end

-- ============================================================
-- Alur utama
-- ============================================================
local function cleanup()
	local old = Workspace:FindFirstChild(CONFIG.rootName)
	if old then old:Destroy() end
	local oldLight = Lighting:FindFirstChild(CONFIG.rootName .. "_lighting")
	if oldLight then oldLight:Destroy() end
	for _, child in ipairs(Workspace:GetChildren()) do
		if child.Name == CONFIG.rootName .. "_terrain" and child:IsA("Terrain") then child:Destroy() end
	end
end

local function run()
	if running then return end
	running, stopped = true, false
	btnCopy.Text = "BEKERJA..."
	btnCopy.BackgroundColor3 = Color3.fromRGB(90, 90, 98)
	btnExport.Visible = false
	assets, scriptText, stats = {}, {}, { parts = 0, gui = 0, fx = 0, scripts = 0, skipped = 0 }
	setProgress(0, 1, "membersihkan salinan lama...")
	cleanup()

	local ok, err = pcall(function()
		local root = Instance.new("Folder")
		root.Name = CONFIG.rootName
		root.Parent = Workspace
		chars = playerCharacterSet()

		local pivot = LP.Character and LP.Character:GetPivot().Position
			or Workspace.CurrentCamera.CFrame.Position
		sweepStreams(pivot, setProgress)

		setProgress(0, 1, "menyalin world...")
		copyTree(Workspace, root, setProgress)

		if CONFIG.copyServices then
			for _, name in ipairs(SERVICE_LIST) do
				if stopped then break end
				local okSvc, svc = pcall(function() return game:GetService(name) end)
				if okSvc and svc and svc ~= Workspace then
					local folder = Instance.new("Folder")
					folder.Name = "SERVICE_" .. name
					folder.Parent = root
					setProgress(0, 1, "menyalin sistem: " .. name)
					copyTree(svc, folder, setProgress)
				end
			end
		end

		local lightingFolder = nil
		if CONFIG.copyLighting then
			lightingFolder = Instance.new("Folder")
			lightingFolder.Name = CONFIG.rootName .. "_lighting"
			lightingFolder.Parent = Lighting
			copyTree(Lighting, lightingFolder, setProgress)
		end

		local terrain = nil
		if CONFIG.copyTerrain then
			local terrainOk, result = pcall(copyTerrain, setProgress)
			if terrainOk then
				terrain = result
				terrain.Name = CONFIG.rootName .. "_terrain"
				terrain.Parent = Workspace
			end
		end

		setProgress(1, 1, "menyiapkan export...")
		btnCopy.Text = "SALIN ULANG"
		status.Text = "Selesai. " .. summary()

		local stamp = os.date("%Y-%m-%d_%H-%M")
		local name = ("salinan_map_%s.rbxl"):format(stamp)
		setProgress(1, 1, "menulis file .rbxl...")

		local saved, saveErr = nativeSave(name)
		local path, kind = nil, nil
		if saved then
			path, kind = name, "rbxl"
		else
			-- fallback tanpa saveinstance: file XML (.rbxlx) + dump source
			local files = 0
			if writefile then
				pcall(function()
					if makefolder and isfolder and not isfolder("salinan_scripts") then makefolder("salinan_scripts") end
				end)
				for inst, data in pairs(scriptText) do
					files += 1
					local base = ("%03d_%s_%s"):format(files, inst.ClassName, data.name:gsub("[^%w%-_%. ]", "_"))
					pcall(writefile, ("salinan_scripts/%s.%s"):format(base, data.isText and "lua" or "bytecode.txt"), data.text)
				end
			end
			local xml = buildXML(root, lightingFolder, terrain)
			path, kind = saveFile(xml), "rbxlx"
			note("saveinstance gagal (" .. tostring(saveErr) .. "), pakai .rbxlx")
		end

		local size = ""
		if path and getfilesize and isfile and isfile(path) then
			local okSize, bytes = pcall(getfilesize, path)
			if okSize and tonumber(bytes) then size = (" (%.1f MB)"):format(bytes / 1048576) end
		end

		if path then
			status.Text = ("Beres: %s%s\nScript: %d | Part: %d | GUI: %d | FX: %d"):format(
				path, size, stats.scripts, stats.parts, stats.gui, stats.fx)
			if kind == "rbxlx" then
				status.Text = status.Text .. "\n(format XML; buka di Studio lalu Save As .rbxl)"
			end
		else
			status.Text = "Map tersalin di Workspace, tapi file tidak bisa ditulis. Salin manual lewat Studio."
		end
	end)

	running = false
	btnCopy.BackgroundColor3 = Color3.fromRGB(210, 100, 55)
	if not ok then
		btnCopy.Text = "SALIN MAP"
		status.Text = "Gagal: " .. tostring(err)
		note(tostring(err))
	end
	setProgress(1, 1)
end

btnCopy.MouseButton1Click:Connect(run)
btnStop.MouseButton1Click:Connect(function()
	stopped = true
	status.Text = "Dihentikan. Hasil sementara tetap ada di folder " .. CONFIG.rootName
	if not running then btnCopy.Text = "SALIN MAP" end
end)
btnExport.MouseButton1Click:Connect(function()
	if running then return end
end)

-- pintasan keyboard
local UIS = game:GetService("UserInputService")
UIS.InputBegan:Connect(function(input, processed)
	if processed then return end
	if input.KeyCode == Enum.KeyCode.F9 then
		frame.Visible = not frame.Visible
	elseif input.KeyCode == Enum.KeyCode.F10 then
		run()
	end
end)

status.Text = "Siap. Berdiri di map target lalu SALIN (F10). F9 sembunyikan panel."
note("GUI siap (F10 = salin, F9 = sembunyikan).")
