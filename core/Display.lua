--[[
AdiButtonAuras - Display auras on action buttons.
Copyright 2013-2023 Adirelle (adirelle@gmail.com)
All rights reserved.

This file is part of AdiButtonAuras.

AdiButtonAuras is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

AdiButtonAuras is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with AdiButtonAuras. If not, see <http://www.gnu.org/licenses/>.
--]]

local addonName, addon = ...

local _G = _G
local CreateFrame = _G.CreateFrame
local C_Timer = _G.C_Timer
local GetTime = _G.GetTime
local UIParent = _G.UIParent
local floor = _G.floor
local format = _G.format
local hooksecurefunc = _G.hooksecurefunc
local next = _G.next
local pairs = _G.pairs
local strtrim = _G.strtrim
local tinsert = _G.tinsert
local tonumber = _G.tonumber
local tremove = _G.tremove
local type = _G.type
local unpack = _G.unpack
local max = _G.max
local ceil = _G.ceil
local InCombatLockdown = _G.InCombatLockdown
local ipairs = _G.ipairs

local LSM = addon.GetLib('LibSharedMedia-3.0')
local LBG = addon.GetLib('LibButtonGlow-1.0')

local issecretvalue = addon.issecretvalue

local fontFile, fontSize, fontFlag = [[Fonts\ARIALN.TTF]], 13, "OUTLINE"

local overlayPrototype = addon.overlayPrototype
local ColorGradient = addon.ColorGradient

local Timer_Update

local function Timer_Schedule(self, delay)
	local gen = self.generation
	C_Timer.After(max(0.1, delay), function()
		if self.generation == gen then
			return Timer_Update(self)
		end
	end)
end

function Timer_Update(self)
	local timeLeft = (self.expiration or 0) - GetTime()
	if timeLeft <= 0 then
		if self:IsShown() then
			self:Hide()
		end
		return
	end

	local prefs = addon.db.profile
	if timeLeft > prefs.maxCountdown then
		Timer_Schedule(self, timeLeft - prefs.maxCountdown)
		if self:IsShown() then
			self:Hide()
		end
		return
	end

	local style, value, delay
	if timeLeft > 3600 then
		style, value = "%dh", floor(timeLeft/3600)
		delay = ceil(timeLeft % 3600)
	elseif timeLeft > (self.compactTimeLeft and prefs.minMinuteSecs or prefs.minMinutes) then
		style, value = "%dm", floor(timeLeft/60)
		delay = ceil(timeLeft % 60)
	elseif timeLeft > prefs.minMinuteSecs then
		style, value = "%d:%02d", floor(timeLeft)
		delay = ceil((timeLeft % 1) * 10) / 10
	elseif timeLeft > prefs.maxTenth then
		style, value = "%d", floor(timeLeft)
		delay = ceil((timeLeft % 1) * 10) / 10
	else
		style, value = "%.1f", floor(timeLeft*10)
		delay = 0.1
	end
	if style ~= self.displayedStyle or value ~= self.displayedValue then
		self.displayedStyle, self.displayedValue = style, value
		if style == "%d:%02d" then
			self:SetFormattedText(style, floor(value/60), value % 60)
		elseif style == "%.1f" then
			self:SetFormattedText(style, value/10)
		else
			self:SetFormattedText(style, value)
		end
	end

	-- the color gradient only moves below 10 seconds, in displayable tenths
	local colorBucket = timeLeft > 10 and -1 or floor(timeLeft * 10)
	if colorBucket ~= self.displayedColorBucket then
		self.displayedColorBucket = colorBucket
		local r, g, b = unpack(prefs.colors.countdownHigh)
		if timeLeft <= 3 then
			local r1, g1, b1 = unpack(prefs.colors.countdownLow)
			local r2, g2, b2 = unpack(prefs.colors.countdownMedium)
			r, g, b = ColorGradient(timeLeft, 3, r1, g1, b1, r2, g2, b2)
		elseif timeLeft <= 10 then
			local r2, g2, b2 = unpack(prefs.colors.countdownMedium)
			r, g, b = ColorGradient(timeLeft - 3, 7, r2, g2, b2, r, g, b)
		end
		self:SetTextColor(r, g, b, 1)
	end

	Timer_Schedule(self, delay)

	-- avoid triggering the OnShow handler for nothing
	if not self:IsShown() then
		self:Show()
	end
end

local function Text_OnShowHide(text)
	text:GetParent():LayoutTexts()
end

function overlayPrototype:InitializeDisplay()
	local options = addon.db.profile
	-- action buttons have .cooldown; bag item buttons .Cooldown or a named child
	local button, buttonName = self.button, self.button:GetName()
	local cooldown = button.cooldown or button.Cooldown or (buttonName and _G[buttonName.."Cooldown"])
	self:SetFrameLevel((cooldown or button):GetFrameLevel()+1)
	self.parentCount = (buttonName and _G[buttonName.."Count"]) or button.Count

	local highlightParent = self
	if addon.hasSecrets then
		highlightParent = CreateFrame("Frame", nil, self)
		highlightParent:SetAllPoints(self)
		highlightParent:SetFrameLevel(self:GetFrameLevel() + 3)
	end
	local highlight = highlightParent:CreateTexture(self:GetName().."Highlight", "BACKGROUND")
	highlight:SetAllPoints(self)
	highlight:Hide()
	self.Highlight = highlight

	local overlay = self:CreateTexture(self:GetName().."Overlay", "BACKGROUND")
	overlay:SetColorTexture(0.4, 0.4, 0.4, 1)
	overlay:SetAllPoints(self)
	overlay:Hide()
	self.Overlay = overlay

	local timer = self:CreateFontString(self:GetName().."Timer", "OVERLAY")
	timer:SetFont(fontFile, fontSize, fontFlag)
	timer:SetPoint(options.textPosition .. "LEFT", options.textXOffset, options.textYOffset)
	timer:SetPoint(options.textPosition .. "RIGHT", -options.textXOffset, options.textYOffset)
	timer:SetJustifyV("BOTTOM")
	timer.Update = Timer_Update
	timer.generation = 0
	timer:Hide()
	hooksecurefunc(timer, "Show", Text_OnShowHide)
	hooksecurefunc(timer, "Hide", Text_OnShowHide)
	self.Timer = timer

	local count = self:CreateFontString(self:GetName().."Count", "OVERLAY")
	count:SetFont(fontFile, fontSize, fontFlag)
	count:SetPoint(options.textPosition .. "LEFT", options.textXOffset, options.textYOffset)
	count:SetPoint(options.textPosition .. "RIGHT", -options.textXOffset, options.textYOffset)
	count:SetJustifyV("BOTTOM")
	count:Hide()
	hooksecurefunc(count, "Show", Text_OnShowHide)
	hooksecurefunc(count, "Hide", Text_OnShowHide)
	self.Count = count

	self:ApplySkin()
end

function overlayPrototype:LayoutTexts()
	local count, timer = self.Count, self.Timer
	local parentCount = self.parentCount
	local parentText = parentCount:IsShown() and parentCount:GetText() or ""
	local parentTextIsSecret = issecretvalue(parentText)
	local parentCountIsShown = parentTextIsSecret or strtrim(parentText) ~= ""
	if parentCountIsShown and count:IsShown() and not parentTextIsSecret then
		local ownText = count:GetText()
		if not issecretvalue(ownText) and parentText == ownText then
			return count:Hide()
		end
	end
	local countIsShown = count:IsShown() or parentCountIsShown
	-- splitTimers: an engine-side aura timer takes the right half, or the left one when it is "right"
	local shareSpace = countIsShown or self.splitTimers
	timer.compactTimeLeft = shareSpace
	timer:SetJustifyH(shareSpace and (self.splitTimers == "right" and "RIGHT" or "LEFT") or "CENTER")
	count:SetJustifyH(timer:IsShown() and "RIGHT" or "CENTER")
end

------------------------------------------------------------------------------
-- Theme and skinning
------------------------------------------------------------------------------

function overlayPrototype:ApplyFont(fontString)
	local options = addon.db.profile
	local currentFile, currentSize = fontString:GetFont()
	local file, size = LSM:Fetch(LSM.MediaType.FONT, options.fontName), options.fontSize
	if currentFile ~= file or currentSize ~= size then
		fontString:SetFont(file, size, fontFlag)
	end

	fontString:ClearAllPoints()
	fontString:SetPoint(options.textPosition .. "LEFT", options.textXOffset, options.textYOffset)
	fontString:SetPoint(options.textPosition .. "RIGHT", -options.textXOffset, options.textYOffset)
end

function overlayPrototype:ApplyHighlightSkin()
	local highlight = self.Highlight
	highlight:SetAllPoints(self)
	local texture = LSM:Fetch(addon.HIGHLIGHT_MEDIATYPE, addon.db.profile.highlightTexture)
	highlight:SetTexture(texture)
end

function overlayPrototype:ApplySkin()
	local width, height = self.button:GetSize()
	self:SetSize(width or 36, height or 36)
	self:ApplyHighlightSkin()
	self:ApplyFont(self.Timer)
	self:ApplyFont(self.Count)
	if self.EngineTimer then
		self:ApplyFont(self.EngineTimer)
	end
	self:LayoutWeaponPips()
	self:ApplyWeaponPips()
end

------------------------------------------------------------------------------
-- Masque support
------------------------------------------------------------------------------

function overlayPrototype:GetHighlightStyle()
	return {
		texture = LSM:Fetch(addon.HIGHLIGHT_MEDIATYPE, addon.db.profile.highlightTexture),
		blendMode = "BLEND",
		allPoints = true,
	}
end

local Masque = addon.GetLib('Masque', true)
if Masque then
	local group = Masque:Group(addonName)

	local function MasqueEnabled()
		return not group.db.Disabled
	end

	local DefaultInitializeDisplay = overlayPrototype.InitializeDisplay
	overlayPrototype.InitializeDisplay = function(self)
		DefaultInitializeDisplay(self)
		-- Masque creates a backdrop when the region is missing, and it would hide the underlying button.
		local backdrop = self:CreateTexture(nil, "BACKGROUND")
		backdrop:SetAlpha(0)
		group:AddButton(self, {
			Border = self.Highlight,
			Normal = false,
			Backdrop = backdrop,
		})
	end

	local DefaultApplyHighlightSkin = overlayPrototype.ApplyHighlightSkin
	overlayPrototype.ApplyHighlightSkin = function(self)
		if MasqueEnabled() then
			-- the skin is sized against the overlay, which ApplySkin may have just resized
			return group:ReSkin(self)
		end
		-- undo what the skin changed besides the texture and the anchors
		local highlight = self.Highlight
		highlight:SetTexCoord(0, 1, 0, 1)
		highlight:SetBlendMode("BLEND")
		highlight:SetDrawLayer("BACKGROUND")
		return DefaultApplyHighlightSkin(self)
	end

	local DefaultGetHighlightStyle = overlayPrototype.GetHighlightStyle
	overlayPrototype.GetHighlightStyle = function(self)
		local highlight = self.Highlight
		local texture = highlight:GetTexture()
		if not MasqueEnabled() or not texture then
			return DefaultGetHighlightStyle(self)
		end
		local point, _, relPoint, xOffset, yOffset = highlight:GetPoint(1)
		local width, height = highlight:GetSize()
		return {
			texture = texture,
			texCoords = { highlight:GetTexCoord() },
			blendMode = highlight:GetBlendMode(),
			allPoints = highlight:GetNumPoints() ~= 1,
			width = width,
			height = height,
			point = point,
			relPoint = relPoint,
			xOffset = xOffset,
			yOffset = yOffset,
		}
	end

	group:RegisterCallback(function()
		addon:SendMessage(addon.THEME_CHANGED)
	end)

	function addon:PLAYER_LOGIN(event)
		self:UnregisterEvent(event)
		self[event] = nil
		C_Timer.After(0, function() addon:SendMessage(addon.THEME_CHANGED) end)
	end
	addon:RegisterEvent('PLAYER_LOGIN')
end

------------------------------------------------------------------------------
-- State setters
------------------------------------------------------------------------------

function overlayPrototype:SetExpiration(expiration)
	if type(expiration) ~= "number" or expiration <= GetTime() then
		expiration = nil
	end
	if self.expiration == expiration then return end
	self.expiration = expiration
	self:ApplyExpiration()
end

-- Engine-driven countdown, for timers whose values are secret.
function overlayPrototype:SetDuration(duration)
	if not duration and not self.duration then return end
	-- duration objects are fresh userdata on every query, always rebind
	self.duration = duration
	self:ApplyDuration()
end

function overlayPrototype:SetCount(count, maxCount)
	count = tonumber(count)
	maxCount = tonumber(maxCount)
	if count == 0 then count = nil end
	if maxCount == 0 then maxCount = nil end
	if self.count == count and self.maxCount == maxCount then return end
	self.count = count
	self.maxCount = maxCount
	self:ApplyCount()
end

function overlayPrototype:SetHighlight(highlight, dispel)
	if self.highlight == highlight and self.dispel == dispel then return end
	self.highlight, self.dispel = highlight, dispel
	self:ApplyHighlight()
end

function overlayPrototype:SetFlash(flash)
	flash = not not flash
	if self.flash == flash then return end
	self.flash = flash
	self:ApplyFlash()
end

function overlayPrototype:SetFlashSuppressed(suppressed)
	local previous = self.flashSuppressed
	if not (issecretvalue(suppressed) or suppressed ~= nil) and not (issecretvalue(previous) or previous ~= nil) then
		return
	end
	self.flashSuppressed = suppressed
	self:ApplyFlashSuppressed()
end

function overlayPrototype:SetHint(hint)
	hint = not not hint
	if self.hint == hint then return end
	self.hint = hint
	self:ApplyHint()
end

------------------------------------------------------------------------------
-- Actual state feedback
------------------------------------------------------------------------------

function overlayPrototype:ApplyExpiration()
	local timer = self.Timer
	timer.expiration = self.expiration
	timer.generation = timer.generation + 1
	-- invalidate render caches, as preferences may have changed
	timer.displayedStyle, timer.displayedValue, timer.displayedColorBucket = nil, nil, nil
	timer:Update()
end

-- On clients with secret values the remaining time of some timers cannot be read.
local GetDurationStyle
do
	local formatter, compactFormatter, colorCurve

	-- Same thresholds and formats as Timer_Update, as engine-side rules.
	local function CreateRuleFormatter(prefs, compact)
		local down = _G.Enum.NumericRuleFormatRounding.Down
		local rules = {
			{ threshold = 0, format = "%.1f", step = 0.1, rounding = down },
			{ threshold = prefs.maxTenth, format = "%d", step = 1, rounding = down },
			{
				threshold = prefs.minMinuteSecs, format = "%d:%02d",
				components = {
					{ div = 60, step = 1, rounding = down },
					{ mod = 60, step = 1, rounding = down },
				},
			},
			{
				threshold = compact and prefs.minMinuteSecs or prefs.minMinutes, format = "%dm",
				components = { { div = 60, step = 1, rounding = down } },
			},
			{
				threshold = 3600, format = "%dh",
				components = { { div = 3600, step = 1, rounding = down } },
			},
		}
		local breakpoints = {}
		if compact then
			tremove(rules, 3)
		end
		for _, rule in _G.ipairs(rules) do
			if rule.threshold < prefs.maxCountdown then
				tinsert(breakpoints, rule)
			end
		end
		-- no countdown above the configured maximum
		tinsert(breakpoints, { threshold = prefs.maxCountdown, format = "" })
		_G.table.sort(breakpoints, function(a, b) return a.threshold < b.threshold end)

		local ruleFormatter = _G.C_StringUtil.CreateNumericRuleFormatter()
		ruleFormatter:SetBreakpoints(breakpoints)
		return ruleFormatter
	end

	local STYLE_PREFS = { "maxTenth", "minMinuteSecs", "minMinutes", "maxCountdown" }
	local STYLE_COLORS = { "countdownLow", "countdownMedium", "countdownHigh" }
	local snapshot, version = {}, 0

	local function SettingsChanged(prefs)
		local changed, n = false, 0
		for _, name in _G.ipairs(STYLE_PREFS) do
			n = n + 1
			if snapshot[n] ~= prefs[name] then
				snapshot[n], changed = prefs[name], true
			end
		end
		for _, name in _G.ipairs(STYLE_COLORS) do
			local color = prefs.colors[name]
			for i = 1, 4 do
				n = n + 1
				if snapshot[n] ~= color[i] then
					snapshot[n], changed = color[i], true
				end
			end
		end
		return changed
	end

	function GetDurationStyle(compact)
		local prefs = addon.db.profile
		if SettingsChanged(prefs) or not formatter then
			local colors = prefs.colors
			formatter = CreateRuleFormatter(prefs)
			compactFormatter = CreateRuleFormatter(prefs, true)
			colorCurve = _G.C_CurveUtil.CreateColorCurve()
			colorCurve:AddPoint(0, _G.CreateColor(unpack(colors.countdownLow)))
			colorCurve:AddPoint(3, _G.CreateColor(unpack(colors.countdownMedium)))
			colorCurve:AddPoint(10, _G.CreateColor(unpack(colors.countdownHigh)))
			version = version + 1
		end
		return compact and compactFormatter or formatter, colorCurve, version
	end

	addon.GetDurationStyle = GetDurationStyle
end

function overlayPrototype:ApplyDuration()
	local duration = self.duration
	local text, binding = self.EngineTimer, self.durationBinding
	if not duration then
		if binding then
			binding:SetEnabled(false)
			text:Hide()
		end
		return
	end

	if not binding then
		text = self:CreateFontString(self:GetName().."EngineTimer", "OVERLAY")
		text:SetJustifyV("BOTTOM")
		self.EngineTimer = text
		self:ApplyFont(text)

		binding = _G.C_DurationUtil.CreateDurationTextBinding()
		binding:SetFontString(text)
		binding:SetExpiredText("")
		binding:SetZeroDurationText("")
		self.durationBinding = binding
	end

	local shareSpace = self.Count:IsShown() or self.splitTimers
	local formatter, colorCurve = GetDurationStyle(shareSpace)
	binding:SetFormatter(formatter)
	binding:SetTextColorCurve(colorCurve, _G.Enum.DurationTextBindingProperty.RemainingDuration)
	binding:SetDuration(duration)
	binding:SetEnabled(true)
	text:SetJustifyH(shareSpace and (self.splitTimers == "right" and "RIGHT" or "LEFT") or "CENTER")
	text:Show()
end

local function ScaleDown(value, unit, ...)
	if value > 1000 and ... then
		return ScaleDown(value / 1000, ...)
	end
	return format("%d%s", floor(value + 0.5), unit or "")
end

function overlayPrototype:ApplyCount()
	local count = self.count
	local maxCount = self.maxCount
	if count then
		self.Count:SetText(ScaleDown(count, nil, "k", "m", "b"))
		if maxCount and count >= maxCount then
			self.Count:SetTextColor(unpack(addon.db.profile.colors.countAtMax))
		else
			self.Count:SetTextColor(unpack(addon.db.profile.colors.countdownHigh))
		end
		self.Count:Show()
	else
		self.Count:Hide()
	end
end

function overlayPrototype:ApplyFlash()
	if self:ShouldShowFlash() or self:ShouldShowHint("flash") then
		self:ShowFlash()
		return self:ApplyFlashSuppressed()
	end
	self:HideFlash()
end

-- A flash can depend on a secret boolean, so we delegate to the engine.
function overlayPrototype:ApplyFlashSuppressed()
	local holder = self.FlashHolder
	if not holder then return end
	local suppressed = self.flashSuppressed
	if issecretvalue(suppressed) or suppressed ~= nil then
		holder:SetAlphaFromBoolean(suppressed, 0, 1)
	else
		holder:SetAlpha(1)
	end
end

function overlayPrototype:ShouldShowFlash()
	if addon.db.profile.noFlashOnCooldown and self.inCooldown then
		return false
	end
	if addon.db.profile.noFlashOutOfCombat and not self.inCombat then
		return false
	end
	return self.flash
end

function overlayPrototype:ApplyHighlight()
	local type, highlight, overlay, dispel = self.highlight, self.Highlight, self.Overlay, self.dispel
	if type == "darken" or type == "lighten" then
		overlay:SetBlendMode(type == "darken" and "MOD" or "ADD")
		overlay:Show()
	else
		overlay:Hide()
	end
	if type == "good" or type == "bad" then
		highlight:SetVertexColor(unpack(addon.db.profile.colors[type], 1, 4))
		highlight:Show()
	elseif type == "dispel" and dispel then
		highlight:SetVertexColor(unpack(addon.db.profile.colors[dispel], 1, 4))
		highlight:Show()
	else
		highlight:Hide()
	end
end

------------------------------------------------------------------------------
-- Weapon pips: one dot per weapon, main hand then off hand, in the top left corner.
-- Their colors tell which hand carries the button's enchant.
------------------------------------------------------------------------------

local PIP_TEXTURE = [[Interface\CharacterFrame\TempPortraitAlphaMask]]

local function CreatePip(parent)
	local shadow = parent:CreateTexture(nil, "OVERLAY", nil, 1)
	shadow:SetTexture(PIP_TEXTURE)
	shadow:SetVertexColor(0, 0, 0, 0.8)
	local dot = parent:CreateTexture(nil, "OVERLAY", nil, 2)
	dot:SetTexture(PIP_TEXTURE)
	dot:SetPoint("CENTER", shadow)
	return { shadow = shadow, dot = dot }
end

local function ShowPip(pip, state, size)
	if not state then
		pip.shadow:Hide()
		pip.dot:Hide()
		return
	end
	local colors = addon.db.profile.colors
	local color = state == addon.PIP_MATCH and colors.weaponPipMatch
		or state == addon.PIP_OTHER and colors.weaponPipOther
	pip.shadow:SetSize(size + 2, size + 2)
	pip.dot:SetSize(size, size)
	pip.dot:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
	pip.shadow:Show()
	pip.dot:Show()
end

-- The pips only tell the two weapons apart, so they show when both hands hold one and at least one of them
-- carries the button's enchant.
function overlayPrototype:SetWeaponPips(mainHand, offHand)
	if not (mainHand and offHand) or (mainHand ~= addon.PIP_MATCH and offHand ~= addon.PIP_MATCH) then
		mainHand, offHand = nil, nil
	end
	if self.mainHandPip == mainHand and self.offHandPip == offHand then return end
	self.mainHandPip, self.offHandPip = mainHand, offHand
	self:ApplyWeaponPips()
end

-- Skins shrink the icon to fit inside their border.
local function GetIconRegion(button)
	local name = button:GetName()
	local icon = button.icon or button.Icon or (name and (_G[name .. "Icon"] or _G[name .. "IconTexture"]))
	if icon and icon.GetObjectType and icon:GetObjectType() == "Texture" then
		return icon
	end
end

-- Placement only changes with the skin, not with the pip states.
function overlayPrototype:LayoutWeaponPips()
	local frame = self.Pips
	if not frame then return end
	local anchor = GetIconRegion(self.button) or self
	frame:ClearAllPoints()
	frame:SetAllPoints(anchor)
	local width = anchor:GetWidth()
	if issecretvalue(width) or not width or width < 10 then
		width = 36
	end
	local scale = addon.db.profile.weaponPipScale
	-- not rounded: a whole number of UI units is no whole number of pixels anyway, and rounding would
	-- leave most slider steps without effect
	local size = max(2, width * 0.155 * scale)
	-- from the icon edge to the pip's dark outline, clear of the highlight border
	local inset = max(3, floor(width * 0.11 + 0.5))
	local offset = inset + 1 + size / 2
	for hand, pip in ipairs(frame.pips) do
		pip.shadow:ClearAllPoints()
		pip.shadow:SetPoint("CENTER", frame, "TOPLEFT", offset + (hand - 1) * (size + 2), -offset)
	end
	frame.size, frame.scale = size, scale
end

function overlayPrototype:ApplyWeaponPips()
	local mainHand, offHand = self.mainHandPip, self.offHandPip
	local frame = self.Pips
	if not mainHand and not offHand then
		if frame then frame:Hide() end
		return
	end
	if not frame then
		frame = CreateFrame("Frame", nil, self)
		-- above the highlight and the engine's aura slots
		frame:SetFrameLevel(self:GetFrameLevel() + 4)
		frame.pips = { CreatePip(frame), CreatePip(frame) }
		self.Pips = frame
		self:LayoutWeaponPips()
	elseif frame.scale ~= addon.db.profile.weaponPipScale then
		self:LayoutWeaponPips()
	end
	ShowPip(frame.pips[1], mainHand, frame.size)
	ShowPip(frame.pips[2], offHand, frame.size)
	frame:Show()
end

function overlayPrototype:ApplyHint()
	if addon.db.profile.hints == "flash" then
		self:ApplyFlash()
		return self:HideHint()
	end
	if self:ShouldShowHint("show")  then
		return self:ShowHint()
	end
	self:HideHint()
end

function overlayPrototype:ShouldShowHint(expectedSetting)
	return self.hint and not self.inCooldown and self.inCombat and addon.db.profile.hints == expectedSetting
end

function overlayPrototype:UpdateDisplay(event)
	self:Debug('UpdateDisplay', event)
	self.inCombat = InCombatLockdown()
	self:ApplyExpiration()
	self:ApplyCount()
	self:ApplyHighlight()
	self:ApplyFlash()
	self:ApplyHint()
	self:ApplyWeaponPips()
	return true
end

function overlayPrototype:PLAYER_REGEN_ENABLED(event)
	self.inCombat = (event == "PLAYER_REGEN_DISABLED")
	self:ApplyHint()
	self:ApplyFlash()
	-- rules that look different in combat ask for these events
	if self.events[event] then
		self:ScheduleUpdate(event)
	end
end
overlayPrototype.PLAYER_REGEN_DISABLED = overlayPrototype.PLAYER_REGEN_ENABLED

-- Use LibButtonGlow-1.0 for flashing animation
if addon.hasSecrets then
	local function GetFlashHolder(self)
		local holder = self.FlashHolder
		if not holder then
			holder = CreateFrame("Frame", nil, self)
			holder:SetPoint("CENTER")
			self.FlashHolder = holder
		end
		holder:SetSize(self:GetSize())
		return holder
	end

	function overlayPrototype:ShowFlash()
		return LBG.ShowOverlayGlow(GetFlashHolder(self))
	end

	function overlayPrototype:HideFlash()
		if self.FlashHolder then
			return LBG.HideOverlayGlow(self.FlashHolder)
		end
	end
else
	overlayPrototype.ShowFlash = LBG.ShowOverlayGlow
	overlayPrototype.HideFlash = LBG.HideOverlayGlow
end

------------------------------------------------------------------------------
-- Animations
------------------------------------------------------------------------------

-- Overlay factory
local function CreateOverlayFactory(create, onAcquire, onRelease, onEnable, onDisable, onShow, onHide)
	local serial = 1
	local heap = {}

	local function Release(overlay)
		if heap[overlay] then return end
		heap[overlay] = true
		if onRelease then
			onRelease(overlay)
		end
		overlay.owner[heap] = nil
		overlay.owner = nil
		overlay:Hide()
		overlay:SetParent(nil)
		overlay:ClearAllPoints()
	end

	local function Create()
		serial = serial + 1
		local overlay = create(serial)
		overlay:Hide()
		overlay:SetScript('OnShow', onShow)
		overlay:SetScript('OnHide', onHide)
		overlay.Release = Release
		return overlay
	end

	local function Enable(owner)
		local overlay = owner[heap]
		if not overlay then
			overlay = tremove(heap) or Create()
			heap[overlay] = nil
			overlay.owner = owner
			owner[heap] = overlay
			onAcquire(overlay)
		end
		overlay:Show()
		if onEnable then
			onEnable(overlay)
		end
	end

	local function Disable(owner)
		local overlay = owner[heap]
		if overlay then
			(onDisable or Release)(overlay)
		end
	end

	return Enable, Disable
end

-- Another overlay, for suggestion
overlayPrototype.ShowHint, overlayPrototype.HideHint = CreateOverlayFactory(
	-- create
	function(serial)
		local overlay = CreateFrame("Frame", addonName.."Hint"..serial)
		overlay:SetAlpha(0.8)

		local tex = overlay:CreateTexture("OVERLAY")
		tex:SetTexture([[Interface\Cooldown\star4]])
		tex:SetBlendMode("ADD")
		tex:SetAllPoints(overlay)
		overlay.Texture = tex

		local animRotate = overlay:CreateAnimationGroup()
		animRotate:SetLooping("REPEAT")

		local rotation = animRotate:CreateAnimation("Rotation")
		rotation:SetOrder(1)
		rotation:SetDuration(3)
		rotation:SetDegrees(360)
		rotation:SetOrigin("CENTER", 0, 0)

		animRotate:Play()

		return overlay
	end,
	-- onAcquire
	function(overlay)
		overlay:SetParent(overlay.owner)
		overlay:SetPoint("CENTER")
		local w, h = overlay.owner:GetSize()
		overlay:SetSize(w*1.5, h*1.5)
	end
)
