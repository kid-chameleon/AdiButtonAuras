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
local CloseAllWindows = _G.CloseAllWindows
local CreateFrame = _G.CreateFrame
local error = _G.error
local format = _G.format
local GetCVarBool = _G.GetCVarBool
local geterrorhandler = _G.geterrorhandler
local GetModifiedClick = _G.GetModifiedClick
local gsub = _G.gsub
local hooksecurefunc = _G.hooksecurefunc
local ipairs = _G.ipairs
local IsAddOnLoaded = C_AddOns.IsAddOnLoaded
local IsInGroup = _G.IsInGroup
local IsInRaid = _G.IsInRaid
local LoadAddOn = C_AddOns.LoadAddOn
local next = _G.next
local NUM_ACTIONBAR_BUTTONS = _G.NUM_ACTIONBAR_BUTTONS
local NUM_PET_ACTION_SLOTS = _G.NUM_PET_ACTION_SLOTS
local pairs = _G.pairs
local pcall = _G.pcall
local print = _G.print
local select = _G.select
local setmetatable = _G.setmetatable
local strmatch = _G.strmatch
local tinsert = _G.tinsert
local tonumber = _G.tonumber
local tostring = _G.tostring
local tremove = _G.tremove
local type = _G.type
local UnitExists = _G.UnitExists
local UnitGUID = _G.UnitGUID
local UnitIsUnit = _G.UnitIsUnit
local wipe = _G.wipe
local xpcall = _G.xpcall
local assert = _G.assert
local UnitClass = _G.UnitClass

local L = addon.L

-- API
local api = {}
addon.api = api
_G.AdiButtonAuras = api

------------------------------------------------------------------------------
-- Game flavor detection
------------------------------------------------------------------------------

local FLAVORS = { [0] = 'vanilla', [1] = 'tbc', [2] = 'wrath', [3] = 'cata' }
addon.expansion = _G.LE_EXPANSION_LEVEL_CURRENT
addon.flavor = FLAVORS[addon.expansion] or 'vanilla'

-- Forever reports the vanilla expansion level but ships its own spell data and rules.
if _G.WOW_PROJECT_CAMELOT and _G.WOW_PROJECT_ID == _G.WOW_PROJECT_CAMELOT then
	addon.flavor = 'forever'
end

function addon.isFlavor(flavor)
	return flavor == 'ALL' or flavor == addon.flavor
end

-- Clients that enforce "secret values" hide aura, cooldown, power and health values from addons in combat.
-- The aura display is then delegated to the engine using AuraContainers. See core/SecretAuras.lua.
addon.hasSecrets = (_G.C_Secrets and _G.C_Secrets.HasSecretRestrictions and _G.C_Secrets.HasSecretRestrictions()) or false

-- issecretvalue(v): true when v is a secret.
-- hasanysecretvalues(...): true when any argument is a secret.
-- scrubsecretvalues(...): returns its arguments with secrets replaced by nil.
addon.issecretvalue = _G.issecretvalue or function() return false end
addon.hasanysecretvalues = _G.hasanysecretvalues or function() return false end
addon.scrubsecretvalues = _G.scrubsecretvalues or function(...) return ... end

------------------------------------------------------------------------------
-- Default config
------------------------------------------------------------------------------

addon.DEFAULT_SETTINGS = {
	profile = {
		enabled = { ['*'] = true },
		rules = { ['*'] = true },
		missing = { ['*'] = "none" },
		missingThreshold = { ['*'] = 0 },
		flashPromotion = { ['*'] = false },
		colors = {
			good            = { 0.0, 1.0, 0.0, 0.7 },
			bad             = { 1.0, 0.0, 0.0, 0.7 },
			expiring        = { 1.0, 1.0, 0.0, 0.7 },
			Curse           = { 0.6, 0.0, 1.0, 1.0 },
			Disease         = { 0.6, 0.4, 0.0, 1.0 },
			Magic           = { 0.2, 0.6, 1.0, 1.0 },
			Poison          = { 0.0, 0.6, 0.0, 1.0 },
			Enrage          = { 0.9, 0.6, 0.1, 1.0 },
			countdownLow    = { 1.0, 0.0, 0.0 },
			countdownMedium = { 1.0, 1.0, 0.0 },
			countdownHigh   = { 1.0, 1.0, 1.0 },
			countAtMax      = { 1.0, 0.0, 0.0 },
			weaponPipMatch  = { 0.0, 1.0, 0.0, 1.0 },
			weaponPipOther  = { 0.65, 0.65, 0.65, 1.0 },
		},
		maxCountdown = 600,
		minMinutes = 600,
		minMinuteSecs = 60,
		maxTenth = 3,
		noFlashOnCooldown = false,
		noFlashOutOfCombat = false,
		hints = "show",
		weaponPips = true,
		weaponPipScale = 1,
		fontSize = 13,
		textPosition = "BOTTOM",
		textXOffset = 2,
		textYOffset = 2,
		highlightTexture = "default",
		debuggingTooltip = false,
	},
	global = {
		userRules = {
			['**'] = {
				enabled = true,
				scope = "ALL",
				title = "",
				code = "",
			}
		},
	},
}

------------------------------------------------------------------------------
-- Keep track of used libraries and their version
------------------------------------------------------------------------------

local libraries = {}
local function GetLib(major, silent)
	local lib, minor = LibStub(major, silent)
	libraries[major] = minor
	return lib, minor
end
addon.libraries, addon.GetLib = libraries, GetLib

------------------------------------------------------------------------------
-- Stuff to embed
------------------------------------------------------------------------------

if AdiDebug then
	AdiDebug:Embed(addon, addonName)
	addon.GetName = function() return addonName end
	-- guards debug calls with costly argument expressions
	addon.debugEnabled = true
else
	addon.Debug = function() end
end

local mixins = {}
-- Event dispatching using CallbackHandler-1.0
local events = GetLib('CallbackHandler-1.0'):New(mixins, 'RegisterEvent', 'UnregisterEvent', 'UnregisterAllEvents')
local frame = CreateFrame("Frame")
frame:SetScript('OnEvent', function(_, ...) return events:Fire(...) end)
function events:OnUsed(_, event) return frame:RegisterEvent(event) end
function events:OnUnused(_, event) return frame:UnregisterEvent(event) end

-- Messaging using CallbackHandler-1.0
local bus = GetLib('CallbackHandler-1.0'):New(mixins, 'RegisterMessage', 'UnregisterMessage', 'UnregisterAllMessages')
addon.SendMessage = bus.Fire

local messages = {}
function bus:OnUsed(_, message)
	addon.Debug('Messages', 'OnUsed', message)
	if messages[message] and messages[message].OnUsed then
		messages[message].OnUsed(message)
	end
end
function bus:OnUnused(_, message)
	addon.Debug('Messages', 'OnUnused', message)
	if messages[message] and messages[message].OnUnused then
		messages[message].OnUnused(message)
	end
end
function mixins:DeclareMessage(message, OnUsed, OnUnused)
	messages[message] = { OnUsed = OnUsed, OnUnused = OnUnused }
end
function mixins:IsDeclaredMessage(str)
	return str and messages[str] and true
end

for name, func in pairs(mixins) do
	addon[name] = func
	api[name] = func
end

------------------------------------------------------------------------------
-- LibSharedMedia-3.0 stuff
------------------------------------------------------------------------------

local LSM = GetLib('LibSharedMedia-3.0')
local HIGHLIGHT_MEDIATYPE = LSM.MediaType.BUTTON_HIGHLIGHT
addon.HIGHLIGHT_MEDIATYPE = HIGHLIGHT_MEDIATYPE

-- Initialize the default font
do
	local default = LSM:GetDefault(LSM.MediaType.FONT)

	local wantedFile = _G.NumberFontNormalSmall:GetFont()
	for name, file in pairs(LSM:HashTable(LSM.MediaType.FONT)) do
		if file == wantedFile then
			default = name
			break
		end
	end

	addon.DEFAULT_SETTINGS.profile.fontName = default
end

------------------------------------------------------------------------------
-- Event names
------------------------------------------------------------------------------

local CONFIG_CHANGED = addonName..'_Config_Changed'
local THEME_CHANGED = addonName..'_Theme_Changed'
local RULES_UPDATED = addonName..'_Rules_Updated'

addon.RULES_UPDATED = RULES_UPDATED
addon.CONFIG_CHANGED = CONFIG_CHANGED
addon.THEME_CHANGED = THEME_CHANGED

------------------------------------------------------------------------------
-- Initialization
------------------------------------------------------------------------------

local function UpdateHandler(event, button)
	local overlay = addon:GetOverlay(button)
	if overlay and overlay:IsVisible() then
		return overlay:UpdateAction(event)
	end
end

local function UpdateHandlerForButton(button)
	return UpdateHandler('ActionButton_Update', button)
end

local hookedFrames = {}
local function HookButtonUpdate(button)
	if not hookedFrames[button] then
		hookedFrames[button] = true
		hooksecurefunc(button, 'Update', UpdateHandlerForButton)
	end
end

local function RegisterDominos()
	local Dominos = GetLib('AceAddon-3.0'):GetAddon('Dominos')
	for button in Dominos.ActionButtons:GetAll() do
		HookButtonUpdate(button)
		local _ = addon:GetOverlay(button)
	end
end

local labs = {}
function api:RegisterLAB(libName)
	assert(type(libName) == "string", format("Bad argument to 'RegisterLAB', expected string, got '%s'", type(libName)))

	if not libName:match("LibActionButton%-1%.0") then
		error(format("Bad argument to 'RegisterLAB', expected 'LibActionButton-1.0*', got '%s'", libName), 2)
	end

	if not labs[libName] then
		local lib = GetLib(libName, true)
		if lib then
			lib.RegisterCallback(addon, 'OnButtonCreated', UpdateHandler)
			lib.RegisterCallback(addon, 'OnButtonUpdate', UpdateHandler)
			for button in pairs(lib:GetAllButtons()) do
				local _ = addon:GetOverlay(button)
			end
			labs[libName] = true
		end
	end
end

------------------------------------------------------------------------------
-- Buttons without an action slot: Blizzard's bags, ArkInventory, AutoBar
------------------------------------------------------------------------------

local GetContainerItemID = _G.C_Container.GetContainerItemID
local GetSpellInfo = _G.C_Spell.GetSpellInfo

local function RegisterCustomButton(button, resolver, hasOwnCount)
	addon:RegisterCustomButton(button, resolver, hasOwnCount)
	return UpdateHandler('CustomButton_Update', button)
end

local function AsItem(itemId)
	if itemId then
		return "item", itemId
	end
end

-- The classic bag frames reuse their buttons for whichever bag they show.
local blizzardBagOf = setmetatable({}, { __mode = 'k' })

local function BlizzardBagItemId(button)
	local bag = blizzardBagOf[button] or (button.GetBagID and button:GetBagID())
	if bag then
		return AsItem(GetContainerItemID(bag, button:GetID()))
	end
end

local function RegisterBlizzardBags()
	if _G.ContainerFrameMixin and _G.ContainerFrameMixin.UpdateItems then
		-- the mixin is copied into each frame at creation, hook the frames
		local function OnUpdateItems(frame)
			for _, button in frame:EnumerateValidItems() do
				RegisterCustomButton(button, BlizzardBagItemId, true)
			end
		end
		local frames = { _G.ContainerFrameCombinedBags }
		for i = 1, _G.NUM_CONTAINER_FRAMES or 0 do
			tinsert(frames, _G['ContainerFrame'..i])
		end
		for _, frame in ipairs(frames) do
			if frame.UpdateItems and frame.EnumerateValidItems then
				hooksecurefunc(frame, 'UpdateItems', OnUpdateItems)
			end
		end
	elseif _G.ContainerFrame_Update then
		-- Era and Anniversary
		hooksecurefunc('ContainerFrame_Update', function(frame)
			local bag, name = frame:GetID(), frame:GetName()
			for i = 1, frame.size or 0 do
				local button = _G[name..'Item'..i]
				if button then
					blizzardBagOf[button] = bag
					RegisterCustomButton(button, BlizzardBagItemId, true)
				end
			end
		end)
	end
end

local function ArkInventoryItemId(button)
	local API = _G.ArkInventory.API
	local data = button.ARK_Data
	if not data or API.LocationIsOffline(data.loc_id) then return end
	-- the item table lookup walks ArkInventory's storage, which can be mid-rebuild
	local ok, item = pcall(API.ItemFrameItemTableGet, button)
	local link = ok and item and item.h
	return AsItem(link and tonumber(strmatch(link, "item:(%d+)")))
end

local function RegisterArkInventory()
	local API = _G.ArkInventory and _G.ArkInventory.API
	if not (API and API.ItemFrameLoaded and API.ItemFrameUpdated and API.ItemFrameItemTableGet
		and API.LocationIsOffline) then
		return
	end
	local function OnItemFrame(frame)
		return RegisterCustomButton(frame, ArkInventoryItemId, true)
	end
	-- documented extension points, see ArkInventoryAPI.lua
	hooksecurefunc(API, 'ItemFrameLoaded', OnItemFrame)
	hooksecurefunc(API, 'ItemFrameUpdated', OnItemFrame)

	-- ArkInventory walks every descendant of its windows to reset frame levels and fonts.
	-- On secret clients that reaches the engine's aura buttons inside our containers,
	-- which are forbidden objects: any method call on them throws. Skip those subtrees.
	local ark = _G.ArkInventory
	for _, key in ipairs({ 'FrameLevelReset', 'MediaFrameFontSet', 'MediaObjectFontSet' }) do
		local original = ark[key]
		if type(original) == 'function' then
			ark[key] = function(frame, ...)
				if type(frame) == 'table' and frame.IsForbidden and frame:IsForbidden() then
					return
				end
				return original(frame, ...)
			end
		end
	end
end

-- AutoBar keeps each button's current action in secure attributes: "type" plus "itemId"
-- (numeric) for items, or the spell name in "spell". Macro-text buttons are not supported.
local function AutoBarAction(button)
	local actionType = button:GetAttribute("type")
	if actionType == "item" then
		return AsItem(tonumber(button:GetAttribute("itemId")))
	elseif actionType == "toy" then
		return AsItem(tonumber(button:GetAttribute("toy")))
	elseif actionType == "spell" then
		local spell = button:GetAttribute("spell")
		local spellId = tonumber(spell)
		if not spellId and spell then
			local info = GetSpellInfo(spell)
			spellId = info and info.spellID
		end
		if spellId then
			return "spell", spellId
		end
	end
end

local function RegisterAutoBar()
	-- AutoBar's internals, not an API: bail out quietly if they change
	local AutoBarButton = _G.AutoBarButton
	if not (AutoBarButton and type(AutoBarButton.SetupButton) == "function") then
		return
	end
	local function RegisterAutoBarFrame(frame)
		if frame and frame.GetAttribute then
			RegisterCustomButton(frame, AutoBarAction)
		end
	end
	local function OnSetupButton(self)
		-- SetupButton assigns the main button and all of its popups
		RegisterAutoBarFrame(self.frame)
		local popupHeader = self.frame and self.frame.popupHeader
		if popupHeader and popupHeader.popupButtonList then
			for _, popupButton in pairs(popupHeader.popupButtonList) do
				RegisterAutoBarFrame(popupButton.frame)
			end
		end
	end
	hooksecurefunc(AutoBarButton, 'SetupButton', OnSetupButton)
	-- buttons AutoBar already set up before this hook existed
	if _G.AutoBar and type(_G.AutoBar.buttonList) == "table" then
		for _, button in pairs(_G.AutoBar.buttonList) do
			if type(button) == "table" and button.frame then
				OnSetupButton(button)
			end
		end
	end
end

function addon:ADDON_LOADED(event, name)
	if name ~= addonName then
		return
	end
	self:UnregisterEvent(event)
	self[event] = nil

	self:Initialize()

	if IsAddOnLoaded('Dominos') then
		GetLib('AceAddon-3.0'):GetAddon('Dominos').RegisterCallback(addon, 'LAYOUT_LOADED', RegisterDominos)
	end

	if IsAddOnLoaded('Bartender4') then
		self:ScanButtons("BT4Button", 120)
		self:ScanButtons("BT4PetButton", NUM_PET_ACTION_SLOTS)
		self:ScanButtons("BT4StanceButton")
	end

	RegisterBlizzardBags()
	if IsAddOnLoaded('ArkInventory') then
		RegisterArkInventory()
	end
	if IsAddOnLoaded('AutoBar') or IsAddOnLoaded('AutoBarClassic') then
		RegisterAutoBar()
	end

	-- LibActionButton support
	api:RegisterLAB('LibActionButton-1.0')
	api:RegisterLAB('LibActionButton-1.0-ElvUI')
	api:RegisterLAB('LibActionButton-1.0-nMainbar')
end

addon:RegisterEvent('ADDON_LOADED')

function addon:Initialize()
	self.db = GetLib('AceDB-3.0'):New(addonName.."DB", self.DEFAULT_SETTINGS, true)

	-- migrate SV from old inverted to new missing
	local profile = self.db.profile
	if profile.inverted then
		for key in pairs(profile.inverted) do
			if profile.flashPromotion[key] then
				profile.missing[key] = "flash"
				profile.flashPromotion[key] = nil
			else
				profile.missing[key] = "highlight"
			end
		end
		profile.inverted = nil
	end

	self.db.RegisterCallback(self, "OnProfileChanged")
	self.db.RegisterCallback(self, "OnProfileCopied", "OnProfileChanged")
	self.db.RegisterCallback(self, "OnProfileReset", "OnProfileChanged")

	-- the anniversary edition has dual spec, original era does not
	if addon.expansion >= _G.LE_EXPANSION_BURNING_CRUSADE then
		local LibDualSpec = GetLib('LibDualSpec-1.0', true)
		if LibDualSpec then
			LibDualSpec:EnhanceDatabase(self.db, addonName)
		end
	end

	self:ScanButtons("ActionButton", NUM_ACTIONBAR_BUTTONS)
	self:ScanButtons("MultiBarRightButton", NUM_ACTIONBAR_BUTTONS)
	self:ScanButtons("MultiBarLeftButton", NUM_ACTIONBAR_BUTTONS)
	self:ScanButtons("MultiBarBottomRightButton", NUM_ACTIONBAR_BUTTONS)
	self:ScanButtons("MultiBarBottomLeftButton", NUM_ACTIONBAR_BUTTONS)
	self:ScanButtons("StanceButton")
	self:ScanButtons("PetActionButton", NUM_PET_ACTION_SLOTS)

	for _, actionBarButton in next, _G.ActionBarButtonEventsFrame.frames do
		HookButtonUpdate(actionBarButton)
	end

	hooksecurefunc(_G.PetActionBar, 'Update', function()
		for _, button in next, _G.PetActionBar.actionButtons do
			UpdateHandler('PetActionBar_Update', button)
		end
	end)

	hooksecurefunc(_G.StanceBar, 'UpdateState', function()
		for _, button in next, _G.StanceBar.actionButtons do
			UpdateHandler('StanceBar_UpdateState', button)
		end
	end)

	self:RegisterEvent('UPDATE_MACROS')

	self:UpdateDynamicUnitConditionals()

	local LibSpellbook = GetLib('LibSpellbook-1.0')
	LibSpellbook.RegisterCallback(addon, 'LibSpellbook_Spells_Changed')
	if LibSpellbook:HasSpells() then
		addon:LibSpellbook_Spells_Changed('OnLoad')
	end

	LSM.RegisterCallback(self, "LibSharedMedia_SetGlobal", "OnMediaUpdate")
	LSM.RegisterCallback(self, "LibSharedMedia_Registered", "OnMediaUpdate")

	self:SendMessage(CONFIG_CHANGED)
	self:SendMessage(THEME_CHANGED)
end

function addon:OnProfileChanged()
	self:SendMessage(CONFIG_CHANGED)
end

function addon:OnMediaUpdate(event, mediatype)
	if mediatype == LSM.MediaType.FONT or mediatype == HIGHLIGHT_MEDIATYPE then
		self:SendMessage(THEME_CHANGED)
	end
end

------------------------------------------------------------------------------
-- Rule loading and updating
------------------------------------------------------------------------------

local builders
local initializers = {}

local rules, descriptions = {}, {}
addon.rules = rules
addon.descriptions = descriptions

local function errorhandler(msg)
	addon:Debug('|cffff0000'..tostring(msg)..'|r')
	return geterrorhandler()(msg)
end

local function GetBuilders(event)
	if not builders then
		addon:Debug('Initializing rules', event)
		if #initializers == 0 then
			error("No rules registered !", 2)
		end
		local t = {}
		for i, initializer in ipairs(initializers) do
			local ok, result = xpcall(initializer, errorhandler)
			if ok and result then
				tinsert(t, result)
			end
		end
		builders = addon.AsList(t, "function")
		addon:Debug(#builders, 'builders found')
	end
	return builders
end

function addon:LibSpellbook_Spells_Changed(event)
	self:Debug(event)
	wipe(rules)
	wipe(descriptions)
	for _, builder in ipairs(GetBuilders(event)) do
		xpcall(builder, errorhandler)
	end
	self:SendMessage(RULES_UPDATED)
end

function addon.api:RegisterRules(initializer)
	tinsert(initializers, addon.Restricted(initializer))
	if builders then
		addon:Debug('Rebuilding rules')
		builders = nil
		return addon:LibSpellbook_Spells_Changed('RegisterRules')
	end
end

function addon:GetActionConfiguration(actionType, actionId)
	if actionType == "empty" or actionType == "unsupported" or actionType == "hidden" then
		return nil, false, nil
	end
	if actionType ~= "item" and actionType ~= "spell" then
		error(format("Invalid action type: %q", tostring(actionType)))
	end
	local key = actionType..':'..actionId
	local rule = rules[key]
	if rule then
		return rule, self.db.profile.enabled[key], key
	else
		return nil, false, key
	end
end

function addon.isClass(class)
	return class == 'ALL' or class == select(2, UnitClass("player"))
	--@debug@
	--	or true
	--@end-debug@
end

------------------------------------------------------------------------------
-- Handle configuration
------------------------------------------------------------------------------

-- The loading handler
function addon:OpenConfiguration(args)
	local loaded, why

	-- Replace the handler to avoid infinite recursive loops
	addon.OpenConfiguration = function()
		if not loaded then
			print(format('|cffff0000[%s] %s: %s|r', addonName, L["Could not load configuration panel"], _G["ADDON_"..why]))
		end
	end

	-- Load the configuration addon
	loaded, why = LoadAddOn(addonName..'_Config')
	if loaded then
		CloseAllWindows()
		CloseAllWindows()
	end

	-- Forward the arguments
	return addon:OpenConfiguration(args)
end

-- Load the configuration addon alongside the settings panel
if _G.SettingsPanel then
	_G.SettingsPanel:HookScript('OnShow', function()
		LoadAddOn(addonName..'_Config')
	end)
end

-- The slash command
_G.SLASH_ADIBUTTONAURAS1 = "/adibuttonauras"
_G.SLASH_ADIBUTTONAURAS2 = "/aba"
_G.SlashCmdList["ADIBUTTONAURAS"] = function(args)
	if _G.InCombatLockdown() then
		return print(format('|cffff0000[%s] %s|r', addonName, _G.ERR_NOT_IN_COMBAT))
	end
	return addon:OpenConfiguration(args)
end

-- Used to register the actual configuration GUI, with access to internals
function addon.api:CreateConfig(func)
	return func(addonName, addon)
end

------------------------------------------------------------------------------
-- Group roster update
------------------------------------------------------------------------------

local GROUP_CHANGED = addonName..'_Group_Changed'
local groupPrefix, groupSize = "", 0
local groupUnits = {}
addon.GROUP_CHANGED, addon.groupUnits = GROUP_CHANGED, groupUnits

function addon:GROUP_ROSTER_UPDATE(event)
	local prefix, start, size = "", 1, 0
	if IsInRaid() then
		prefix, size = "raid", 40
	elseif IsInGroup() then
		prefix, start, size = "party", 0, 4
	else
		start = 0
	end
	if prefix ~= groupPrefix then
		wipe(groupUnits)
	end
	local changed = false
	for i = start, size do
		local unit, petUnit
		if i == 0 then
			unit, petUnit = "player", "pet"
		else
			unit, petUnit = prefix..i, prefix..'pet'..i
		end
		local guid, petGUID = UnitGUID(unit), UnitGUID(petUnit)
		if groupUnits[unit] ~= guid or groupUnits[petUnit] ~= petGUID then
			groupUnits[unit], groupUnits[petUnit] = guid, petGUID
			changed = true
		end
	end
	if changed then
		if addon.debugEnabled then
			addon.Debug('Group', addon.getkeys(groupUnits))
		end
		return self:SendMessage(GROUP_CHANGED)
	end
end

function addon:UNIT_PET(event, unit)
	local petUnit
	if unit == "player" then
		petUnit = "pet"
	elseif groupUnits[unit] then
		petUnit = gsub(unit.."pet", "(%d+)pet", "pet%1")
	else
		return
	end
	local guid = UnitGUID(petUnit)
	if groupUnits[petUnit] ~= guid then
		groupUnits[petUnit] = guid
		return self:SendMessage(GROUP_CHANGED)
	end
end

addon:DeclareMessage(
	GROUP_CHANGED,
	function()
		addon:RegisterEvent('GROUP_ROSTER_UPDATE')
		addon:RegisterEvent('UNIT_PET')
		addon:GROUP_ROSTER_UPDATE('OnUse')
	end,
	function()
		addon:UnregisterEvent('GROUP_ROSTER_UPDATE')
		addon:UnregisterEvent('UNIT_PET')
	end
)

------------------------------------------------------------------------------
-- Mouseover watching
------------------------------------------------------------------------------

local MOUSEOVER_CHANGED = addonName..'_Mouseover_Changed'
local MOUSEOVER_TICK = addonName..'_Mouseover_Tick'
local unitList = { "player", "pet", "target", "focus" }

addon.MOUSEOVER_CHANGED, addon.MOUSEOVER_TICK, addon.unitList = MOUSEOVER_CHANGED, MOUSEOVER_TICK, unitList

for i = 1,4 do tinsert(unitList, "party"..i) end
for i = 1,40 do tinsert(unitList, "raid"..i) end

local mouseoverUnit, mouseoverGUID = 'mouseover'

local function ResolveMouseover()
	if UnitExists('mouseover') then
		for i, unit in pairs(unitList) do
			local same = UnitIsUnit(unit, "mouseover")
			if issecretvalue(same) then break end
			if same then
				return unit
			end
		end
		return 'mouseover'
	end
end

local mouseoverFrame = CreateFrame("Frame")
mouseoverFrame:Hide()

function mouseoverFrame:Update(event)
	local unit = ResolveMouseover()
	mouseoverGUID = UnitGUID('mouseover')
	if mouseoverUnit ~= unit then
		mouseoverUnit = unit
		self:SetShown(unit == 'mouseover')
		addon.Debug('Mouseover', event, 'Changed:', unit)
		return addon:SendMessage(MOUSEOVER_CHANGED, 'mouseover', unit)
	elseif unit == 'mouseover' then
		addon.Debug('Mouseover', event, 'Tick')
		return addon:SendMessage(MOUSEOVER_TICK)
	end
end

local timer = 0
function mouseoverFrame:OnUpdate(elapsed)
	timer = timer - elapsed
	if timer <= 0 or UnitGUID('mouseover') ~= mouseoverGUID then
		timer = 0.5
		return self:Update('OnUpdate')
	end
end

mouseoverFrame:SetScript('OnEvent', mouseoverFrame.Update)
mouseoverFrame:SetScript('OnUpdate', mouseoverFrame.OnUpdate)

function addon:GetMouseoverUnit()
	return mouseoverUnit
end

do
	local mouseoverUsed = 0
	local function OnUsed(msg)
		if mouseoverUsed == 0 then
			mouseoverFrame:RegisterEvent('UPDATE_MOUSEOVER_UNIT')
			addon.Debug('Mouseover', 'Started listening to UPDATE_MOUSEOVER_UNIT')
			mouseoverFrame:Update('OnUsed')
		end
		mouseoverUsed = mouseoverUsed + 1
	end
	local function OnUnused(msg)
		mouseoverUsed = mouseoverUsed - 1
		if mouseoverUsed == 0 then
			mouseoverFrame:UnregisterEvent('UPDATE_MOUSEOVER_UNIT')
			mouseoverFrame:Hide()
			addon.Debug('Mouseover', 'Stopped listening to UPDATE_MOUSEOVER_UNIT')
		end
	end
	addon:DeclareMessage(MOUSEOVER_CHANGED, OnUsed, OnUnused)
	addon:DeclareMessage(MOUSEOVER_TICK, OnUsed, OnUnused)
end

------------------------------------------------------------------------------
-- "ally" and "enemy" pseudo-units
------------------------------------------------------------------------------

local DYNAMIC_UNIT_CONDITONALS_CHANGED = addonName..'_DynamicUnitConditionals_Changed'
local dynamicUnitConditionals = {}

addon.DYNAMIC_UNIT_CONDITONALS_CHANGED = DYNAMIC_UNIT_CONDITONALS_CHANGED
addon.dynamicUnitConditionals = dynamicUnitConditionals

function addon:UpdateDynamicUnitConditionals()
	local selfCast, focusCast = GetModifiedClick("SELFCAST"), GetModifiedClick("FOCUSCAST")
	local enemy = "[harm]"
	local ally
	if GetCVarBool("autoSelfCast") then
		ally = "[help,nodead][@player]"
	else
		ally = "[help]"
	end
	if focusCast ~= "NONE" then
		enemy = "[@focus,mod:"..focusCast.."]"..enemy
		ally = "[@focus,mod:"..focusCast.."]"..ally
	end
	if selfCast ~= "NONE" then
		ally = "[@player,mod:"..selfCast.."]"..ally
	end
	if dynamicUnitConditionals.enemy ~= enemy or dynamicUnitConditionals.ally ~= ally then
		dynamicUnitConditionals.enemy, dynamicUnitConditionals.ally = enemy, ally
		addon:SendMessage(DYNAMIC_UNIT_CONDITONALS_CHANGED)
	end
end

function addon:CVAR_UPDATE(_, name)
	if name == "autoSelfCast" then
		return self:UpdateDynamicUnitConditionals()
	end
end

addon:DeclareMessage(
	DYNAMIC_UNIT_CONDITONALS_CHANGED,
	function()
		addon:RegisterEvent('CVAR_UPDATE')
		addon:RegisterEvent('VARIABLES_LOADED', 'UpdateDynamicUnitConditionals')
		addon:RegisterEvent('UPDATE_BINDINGS', 'UpdateDynamicUnitConditionals')
		addon:UpdateDynamicUnitConditionals()
	end,
	function()
		addon:UnregisterEvent('CVAR_UPDATE')
		addon:UnregisterEvent('VARIABLES_LOADED')
		addon:UnregisterEvent('UPDATE_BINDINGS')
	end
)
