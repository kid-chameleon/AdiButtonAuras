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
local bit = _G.bit
local error = _G.error
local floor = _G.floor
local format = _G.format
local GetItemInfo = _G.GetItemInfo or _G.C_Item.GetItemInfo
local GetSpellLink = C_Spell.GetSpellLink
local GetSpellName = C_Spell.GetSpellName
local IsSpellUsable = C_Spell.IsSpellUsable
local gsub = _G.gsub
local ipairs = _G.ipairs
local math = _G.math
local next = _G.next
local pairs = _G.pairs
local rawget = _G.rawget
local PowerType = _G.Enum.PowerType
local select = _G.select
local setfenv = _G.setfenv
local strjoin = _G.strjoin
local strmatch = _G.strmatch
local tinsert = _G.tinsert
local tonumber = _G.tonumber
local tostring = _G.tostring
local type = _G.type
local UnitClass = _G.UnitClass
local UnitHealth = _G.UnitHealth
local UnitHealthMax = _G.UnitHealthMax
local UnitPower = _G.UnitPower
local UnitPowerMax = _G.UnitPowerMax
local unpack = _G.unpack
local wipe = _G.wipe
local xpcall = _G.xpcall
local geterrorhandler = _G.geterrorhandler

local getkeys      = addon.getkeys
local scrubsecretvalues = addon.scrubsecretvalues
local ucfirst      = addon.ucfirst
local Do           = addon.Do
local ConcatLists  = addon.ConcatLists
local FlattenList  = addon.FlattenList
local AsList       = addon.AsList
local AsSet        = addon.AsSet
local MergeSets    = addon.MergeSets
local BuildKey     = addon.BuildKey

local DescribeHighlight = addon.DescribeHighlight
local DescribeFilter    = addon.DescribeFilter
local DescribeAllTokens = addon.DescribeAllTokens
local DescribeAllSpells = addon.DescribeAllSpells
local BuildDesc         = addon.BuildDesc
local DescribeLPSSource = addon.DescribeLPSSource

local GetPlayerBuff = addon.AuraTools.GetPlayerBuff
local GetPlayerDebuff = addon.AuraTools.GetPlayerDebuff
local AurasAreSecret = addon.AuraTools.AurasAreSecret
local InCombatLockdown = _G.InCombatLockdown

local L = addon.L

local LibPlayerSpells = addon.GetLib('LibPlayerSpells-1.0')
local LibSpellbook = addon.GetLib('LibSpellbook-1.0')

local PLAYER_CLASS = select(2, UnitClass("player"))

-- Local debug with dedicated prefix
local function Debug(...) return addon.Debug('|cffffff00Rules:|r', ...) end

local rules = addon.rules
local descriptions = addon.descriptions

-- Static description of every aura handler built below, keyed by the handler function.
local auraHandlerInfo = setmetatable({}, { __mode = 'k' })
addon.auraHandlerInfo = auraHandlerInfo

local timerlessHandlers = setmetatable({}, { __mode = 'k' })
addon.timerlessHandlers = timerlessHandlers

------------------------------------------------------------------------------
-- Rule creation
------------------------------------------------------------------------------

local function SpellOrItemId(value, callLevel)
	local spellId = tonumber(type(value) == "string" and strmatch(value, "spell:(%d+)") or value)
	if spellId then
		local name = GetSpellName(spellId)
		if not name then
			error(format("Invalid spell identifier: %s", tostring(value)), callLevel+1)
		end
		return format("spell:%d", spellId), "spell "..(GetSpellLink(spellId) or spellId), name, "spell", spellId
	end
	local itemId = tonumber(strmatch(tostring(value), "item:(%d+)"))
	if itemId then
		local name, link = GetItemInfo(itemId)
		return format("item:%d", itemId), link and ("item "..tostring(link)) or value, name or value, "item"
	end
	error(format("Invalid spell or item identifier: %s", tostring(value)), callLevel+1)
end

local function CheckAvailability(info, spellId, providers)
	if not LibSpellbook:IsKnown(spellId) then
		Debug('Unknown', info, spellId)
		return false
	end
	if not providers then return true end
	for _, provider in ipairs(providers) do
		if LibSpellbook:IsKnown(provider) then
			return true
		end
	end
	Debug(info..', no providers found: ', unpack(providers))
	return false
end

local function _AddRuleFor(key, desc, spell, units, events, handlers, providers, callLevel)
	local id, info, name, _type, subId = SpellOrItemId(spell, callLevel)
	if not id or (_type == "spell" and not CheckAvailability(info, subId, providers)) then
		return
	end
	if key then
		key = id..':'..key
		desc = gsub(desc or "", "@NAME", name)
		descriptions[key] = ucfirst(desc)
	end
	if addon.debugEnabled then
		Debug("Adding rule for", info,
			"key:", key,
			"desc:", desc,
			"units:", strjoin(",", getkeys(units)),
			"events:", strjoin(",", getkeys(events)),
			"handlers:", handlers,
			"providers:", providers and strjoin(",", unpack(providers)) or "-"
		)
	end
	-- rawget: a plain lookup would run the LibItemBuffs fallback in Items.lua (the __index of
	-- addon.rules) and append to that generic item rule, duplicating e.g. the rogue poison
	-- enchant timers. A hand-written rule replaces the generic one instead.
	local rule = rawget(rules, id)
	if not rule then
		rule = { name = name, units = {}, events = {}, handlers = {}, keys = {} }
		rules[id] = rule
	end
	if key then
		tinsert(rule.keys, key)
		if not addon.db.profile.rules[key] then
			return
		end
	end
	MergeSets(rule.units, units)
	MergeSets(rule.events, events)
	ConcatLists(rule.handlers, handlers)
end

local function CheckRuleArgs(units, events, handlers, providers, callLevel)
	local numUnits, numEvents

	units, numUnits = AsSet(units, "string", callLevel+1)
	if numUnits == 0 then
		error("Empty unit list", callLevel+1)
	end

	events, numEvents = AsSet(events, "string", callLevel+1)
	if numEvents == 0 then
		error("Empty event list", callLevel+1)
	end

	handlers = AsList(handlers, "function", callLevel+1)
	if #handlers == 0 then
		error("Empty handler list", callLevel+1)
	end

	providers = providers and AsList(providers, "number", callLevel+1) or nil

	return units, events, handlers, providers
end

local function AddRuleFor(key, desc, spell, units, events, handlers, providers)
	units, events, handlers, providers = CheckRuleArgs(units, events, handlers, providers, 2)
	return _AddRuleFor(key, desc, spell, units, events, handlers, providers, 2)
end

local function Configure(key, desc, spells, units, events, handlers, providers, callLevel)
	callLevel = callLevel or 1
	spells = AsList(spells)
	if #spells == 0 then
		error("Empty spell list", callLevel+1)
	end
	units, events, handlers, providers = CheckRuleArgs(units, events, handlers, providers, callLevel+1)
	local builders = {}
	for _, spell in ipairs(spells) do
		tinsert(builders, function()
			_AddRuleFor(key, desc, spell, units, events, handlers, providers, callLevel+1)
		end)
	end
	return #builders == 1 and builders[1] or builders
end

------------------------------------------------------------------------------
-- Handler builders
------------------------------------------------------------------------------

local function GetHighlightHandler(highlight)
	if highlight == "flash" then
		return function(model) model.flash = true end
	end
	if highlight == "hint" then
		return function(model) model.hint = true end
	end
	if highlight == "stacks" then
		return function(model, count)
			if count and count > 1 then
				model.count = count
			end
		end
	end
	if highlight == "good" or highlight == "bad" or highlight == "darken" or highlight == "lighten" then
		return function(model, count, expiration)
			model.highlight = highlight
			if count and count > 1 then
				model.count = count
			end
			if expiration then
				model.expiration = expiration
			end
		end
	end
	if highlight == "dispel" then
		return function(model, count, expiration, dispel)
			model.highlight = highlight
			if count and count > 1 then
				model.count = count
			end
			if expiration then
				model.expiration = expiration
			end
			if dispel then
				model.dispel = dispel
			end
		end
	end
	return function() end
end

local function BuildAuraHandler_Single(filter, highlight, token, buff, callLevel)
	local GetAura = addon.GetAuraGetter(filter)
	local Show = GetHighlightHandler(highlight)
	local handler = function(units, model)
		local unit = units[token]
		if not unit or unit == '' then return end
		local found, count, expiration = GetAura(unit, buff)
		if found then
			Show(model, count, expiration)
			return true
		end
	end
	auraHandlerInfo[handler] = { filter = filter, highlight = highlight, token = token, buffs = { [buff] = true } }
	return handler
end

local function BuildAuraHandler_Longest(filter, highlight, token, buffs, callLevel)
	callLevel = callLevel or 1
	local numBuffs
	buffs, numBuffs = AsSet(buffs, "number", callLevel+1)
	if numBuffs == 1 then
		return BuildAuraHandler_Single(filter, highlight, token, next(buffs), callLevel+1)
	end
	local IterateAuras = addon.GetAuraIterator(filter)
	local Show = GetHighlightHandler(highlight)
	local handler = function(units, model)
		local unit = units[token]
		if not unit or unit == '' then return end
		local longest = -1
		for _, id, count, expiration in IterateAuras(unit) do
			if buffs[id] and expiration > longest then
				longest = expiration
				Show(model, count, expiration)
			end
		end
		return longest > -1
	end
	auraHandlerInfo[handler] = { filter = filter, highlight = highlight, token = token, buffs = buffs }
	return handler
end

local function BuildAuraHandler_FirstOf(filter, highlight, token, buffs, callLevel)
	callLevel = callLevel or 1
	local numBuffs
	buffs, numBuffs = AsSet(buffs, "number", callLevel+1)
	if numBuffs == 1 then
		return BuildAuraHandler_Single(filter, highlight, token, next(buffs), callLevel+1)
	end
	local IterateAuras = addon.GetAuraIterator(filter)
	local Show = GetHighlightHandler(highlight)
	local handler = function(units, model)
		local unit = units[token]
		if not unit or unit == '' then return end
		for _, id, count, expiration in IterateAuras(unit) do
			if buffs[id] then
				Show(model, count, expiration)
				return true
			end
		end
	end
	auraHandlerInfo[handler] = { filter = filter, highlight = highlight, token = token, buffs = buffs }
	return handler
end

local function BuildDispelHandler(filter, highlight, token, dispellable, callLevel)
	local IterateAuras = addon.GetAuraIterator(filter)
	local Show = GetHighlightHandler(highlight)
	local handler = function(units, model)
		local unit = units[token]
		if not unit or unit == '' then return end
		for _, _, count, expiration, dispel in IterateAuras(unit) do
			if dispellable[dispel] then
				Show(model, count, expiration, dispel)
				return true
			end
		end
	end
	auraHandlerInfo[handler] = { filter = filter, highlight = highlight, token = token, dispel = dispellable }
	return handler
end

local function BuildTemporaryPetHandler(guid, highlight)
	return function (_, model)
		local pet = scrubsecretvalues(UnitGUID('pet'))

		if pet and pet:match('%-' .. guid .. '%-') then
			local remaining = GetPetTimeRemaining()

			if remaining then
				model.expiration = GetTime() + remaining / 1000
				model.highlight = highlight

				return true
			end
		end
	end
end

-- Temporary weapon enchants, one entry per enchant: the hand (1 main hand, 2 off hand, 3 ranged),
-- the enchant id, the remaining time in milliseconds and the charges.
local enchantHands, enchantIds, enchantTimes, enchantCharges = {}, {}, {}, {}

local ReadWeaponEnchants
if _G.C_Item and _G.C_Item.GetWeaponEnchantInfo then
	-- one list per slot, as weapons can have multiple enchants applied
	local GetSlotEnchants = _G.C_Item.GetWeaponEnchantInfo
	local WeaponSlot = _G.Enum.WeaponSlot
	local SLOTS = { WeaponSlot.MainHand, WeaponSlot.OffHand, WeaponSlot.Ranged }
	function ReadWeaponEnchants()
		local n = 0
		for hand, slot in ipairs(SLOTS) do
			local enchants = GetSlotEnchants(slot)
			if enchants then
				for _, enchant in pairs(enchants) do
					if enchant.hasEnchant then
						n = n + 1
						enchantHands[n], enchantIds[n] = hand, enchant.enchantID
						enchantTimes[n], enchantCharges[n] = enchant.timeLeft, enchant.charges
					end
				end
			end
		end
		return n
	end
else
	local GetWeaponEnchantInfo = _G.GetWeaponEnchantInfo
	local function Add(n, hand, has, timeLeft, charges, id)
		if not has then return n end
		n = n + 1
		enchantHands[n], enchantIds[n], enchantTimes[n], enchantCharges[n] = hand, id, timeLeft, charges
		return n
	end
	function ReadWeaponEnchants()
		local hasMainHandEnchant, mainHandExpiration, mainHandCharges, mainHandEnchantId,
			hasOffHandEnchant, offHandExpiration, offHandCharges, offHandEnchantId,
			hasRangedEnchant, rangedExpiration, rangedCharges, rangedEnchantId = GetWeaponEnchantInfo()
		local n = Add(0, 1, hasMainHandEnchant, mainHandExpiration, mainHandCharges, mainHandEnchantId)
		n = Add(n, 2, hasOffHandEnchant, offHandExpiration, offHandCharges, offHandEnchantId)
		return Add(n, 3, hasRangedEnchant, rangedExpiration, rangedCharges, rangedEnchantId)
	end
end

-- Weapon pip states, from least to most telling; no state means no weapon in that hand.
local PIP_OTHER, PIP_MATCH = 1, 2
addon.PIP_OTHER, addon.PIP_MATCH = PIP_OTHER, PIP_MATCH

local GetInventoryItemID = _G.GetInventoryItemID
local GetItemInfoInstant = _G.C_Item and _G.C_Item.GetItemInfoInstant or _G.GetItemInfoInstant
local WEAPON_CLASS = _G.Enum.ItemClass and _G.Enum.ItemClass.Weapon or 2
local HAND_INVENTORY_SLOTS = { _G.INVSLOT_MAINHAND or 16, _G.INVSLOT_OFFHAND or 17 }

-- Shields and held-in-off-hand items can't carry these enchants, so they get no pip.
local function HoldsWeapon(hand)
	local itemId = GetInventoryItemID("player", HAND_INVENTORY_SLOTS[hand])
	if not itemId then return false end
	local _, _, _, _, _, classId = GetItemInfoInstant(itemId)
	return classId == WEAPON_CLASS
end

-- Find a temporary weapon enchant by id. When both hands have the same enchant, the one that runs out first wins.
-- Returns the remaining time in milliseconds and the charges, or nothing.
-- With a model, also records on model.mainHandPip and model.offHandPip whether each weapon carries it,
-- unless the pips are turned off.
local function FindWeaponEnchant(enchantId, model)
	local n = ReadWeaponEnchants()
	local timeLeft, charges
	for i = 1, n do
		if enchantIds[i] == enchantId and (not timeLeft or enchantTimes[i] < timeLeft) then
			timeLeft, charges = enchantTimes[i], enchantCharges[i]
		end
	end
	if model and addon.db.profile.weaponPips then
		for hand = 1, 2 do
			if HoldsWeapon(hand) then
				-- another enchant or none at all: either way, not this one
				local state = PIP_OTHER
				for i = 1, n do
					if enchantHands[i] == hand and enchantIds[i] == enchantId then
						state = PIP_MATCH
					end
				end
				-- several enchants can share a button: keep the most telling state
				if hand == 1 then
					if state > (model.mainHandPip or 0) then model.mainHandPip = state end
				elseif state > (model.offHandPip or 0) then
					model.offHandPip = state
				end
			end
		end
	end
	return timeLeft, charges
end

addon.FindWeaponEnchant = FindWeaponEnchant -- also used by Items.lua for stones, oils and poisons

-- debuffs: the debuffs a weapon enchant puts on the target. While one of them is on the target, it owns the
-- border and the texts, so the coating stays on the pips.
-- In combat the enchant text and weapon pips are hidden in favor of the debuff border.
local function BuildTemporaryWeaponEnchantHandler(enchantId, highlight, debuffs)
	local GetDebuff = debuffs and addon.GetAuraGetter("HARMFUL PLAYER")
	return function (units, model)
		local quiet = InCombatLockdown()
		local timeLeft, charges = FindWeaponEnchant(enchantId, not quiet and model or nil)
		if not timeLeft then return end
		if debuffs then
			if AurasAreSecret() then return end
			local enemy = units.enemy
			if enemy and enemy ~= '' then
				for _, debuff in ipairs(debuffs) do
					if GetDebuff(enemy, debuff) then return end
				end
			end
		end
		model.highlight = highlight
		if not quiet then
			model.expiration = GetTime() + timeLeft / 1000
			model.count = charges or 0
		end

		return true
	end
end

-- Totem slots turn secret in combat on clients with secret values.
local issecretvalue = addon.issecretvalue
local GetTotemDuration = _G.GetTotemDuration
local totemCache = {} -- [texture] = { expiration = number when read while readable, castTime = number when cast under restrictions }
local totemSpells = {} -- [spellId] = texture
local totemSlots = {} -- [texture] = slot
local TOTEM_SLOTS = { fire = 1, earth = 2, water = 3, air = 4 }

-- The icon is the one return of GetTotemInfo that tells an empty slot from a used one.
local function IsTotemSlotEmpty(slot)
	local _, _, _, _, icon = GetTotemInfo(slot)
	return not issecretvalue(icon) and icon == nil
end

if addon.hasSecrets then
	local ShouldTotemSlotBeSecret = _G.C_Secrets.ShouldTotemSlotBeSecret
	-- A slot update right after the cast that filled it.
	local CAST_WINDOW = 0.5

	local function ForgetSlot(slot, exceptTexture)
		for texture in pairs(totemCache) do
			if totemSlots[texture] == slot and texture ~= exceptTexture then
				totemCache[texture] = nil
			end
		end
	end

	local watcher = _G.CreateFrame("Frame")
	watcher:RegisterEvent("PLAYER_TOTEM_UPDATE")
	watcher:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
	watcher:SetScript("OnEvent", function(_, event, arg1, _, spellId)
		if event == "UNIT_SPELLCAST_SUCCEEDED" then
			-- The player's own casts stay readable, so this is how we learn what fills a secret slot.
			local texture = not issecretvalue(spellId) and totemSpells[spellId]
			if texture then
				ForgetSlot(totemSlots[texture], texture)
				totemCache[texture] = { castTime = GetTime() }
			end
			return
		end

		local slot = arg1
		if issecretvalue(slot) then
			-- no telling which slot changed, distrust everything
			wipe(totemCache)
			return
		end
		if not ShouldTotemSlotBeSecret(slot) then
			-- readable, the handlers see the real thing
			return
		end
		-- The slot changed: only a totem just cast into it is still known.
		local now = GetTime()
		for texture, seen in pairs(totemCache) do
			if totemSlots[texture] == slot and not (seen.castTime and now - seen.castTime <= CAST_WINDOW) then
				totemCache[texture] = nil
			end
		end
	end)
end

-- Cast or channel of a unit, safe under secret values.
-- Returns: isCasting, end time in seconds, the engine duration object, and notInterruptible.
-- A unit that is not casting returns nothing at all.
local GetUnitCast
do
	local UnitCastingInfo, UnitChannelInfo = _G.UnitCastingInfo, _G.UnitChannelInfo
	local UnitCastingDuration, UnitChannelDuration = _G.UnitCastingDuration, _G.UnitChannelDuration

	local function Read(unit, GetInfo, GetDuration, isChannel)
		local name, _, _, _, endTime, _, arg7, arg8 = GetInfo(unit)
		if not issecretvalue(name) and name == nil then
			return false
		end
		local notInterruptible = arg8
		if isChannel then
			notInterruptible = arg7
		end
		if issecretvalue(endTime) or not endTime then
			endTime = nil
		else
			endTime = endTime / 1000
		end
		return true, endTime, GetDuration and GetDuration(unit) or nil, notInterruptible
	end

	function GetUnitCast(unit)
		local casting, endTime, duration, notInterruptible = Read(unit, UnitCastingInfo, UnitCastingDuration, false)
		if casting then
			return casting, endTime, duration, notInterruptible
		end
		return Read(unit, UnitChannelInfo, UnitChannelDuration, true)
	end
end

local function InCombatOnly(handler, maxDuration)
	local info = auraHandlerInfo[handler]
	if not addon.hasSecrets or not info then
		return function() end
	end
	info.combatOnly = true
	info.maxDuration = maxDuration
	return handler
end

local function BuildTotemHandler(totemTexture, slot, highlight, spells)
	if addon.hasSecrets then
		totemSlots[totemTexture] = slot
		for _, spell in ipairs(AsList(spells)) do
			local spellId = tonumber(spell)
			if spellId then
				totemSpells[spellId] = totemTexture
			end
		end
	end

	return function (_, model)
		-- The totem's own aura on a unit is the more useful timer.
		if model.expiration > GetTime() then return end

		local found, _, start, duration, texture = GetTotemInfo(slot)
		if not issecretvalue(found) then
			if found and texture == totemTexture then
				local expiration = start + duration
				totemCache[totemTexture] = { expiration = expiration }
				model.expiration = expiration
				model.highlight = highlight

				return true
			end
			-- readable and not ours
			totemCache[totemTexture] = nil
			return
		end

		local seen = totemCache[totemTexture]
		if not seen then return end
		if IsTotemSlotEmpty(slot) then
			-- recalled, killed or expired while secret
			totemCache[totemTexture] = nil
			return
		end
		if seen.expiration then
			-- dropped while readable, the numbers are still good
			if seen.expiration > GetTime() then
				model.expiration = seen.expiration
				model.highlight = highlight

				return true
			end
		else
			-- cast under restrictions, only the engine knows the remaining time
			model.duration = GetTotemDuration and GetTotemDuration(slot) or nil
			model.highlight = highlight

			return true
		end
	end
end

------------------------------------------------------------------------------
-- High-callLevel helpers
------------------------------------------------------------------------------

local function Auras(filter, highlight, unit, spells)
	local funcs = {}
	local key = BuildKey('Auras', filter, highlight, unit)
	local desc = BuildDesc(filter, highlight, unit, '@NAME')
	for _, spell in ipairs(AsList(spells, "number", 2)) do
		tinsert(funcs, Configure(key, desc, spell, unit, "UNIT_AURA", BuildAuraHandler_Single(filter, highlight, unit, spell, 2), nil, 2))
	end
	return (#funcs > 1) and funcs or funcs[1]
end

local function PassiveModifier(passive, spell, buff, unit, highlight)
	unit = unit or "player"
	highlight = highlight or "good"
	local handler = BuildAuraHandler_Single("HELPFUL PLAYER", highlight, unit, buff, 3)
	local key = BuildKey("PassiveModifier", passive, spell, buff, unit, highlight)
	local desc = BuildDesc("HELPFUL PLAYER", highlight, unit, buff)
	return Configure(key, desc, spell, unit, "UNIT_AURA", handler, passive, 3)
end

local function AuraAliases(filter, highlight, unit, spells, buffs, providers)
	buffs = AsList(buffs or spells, "number", 3)
	local key = BuildKey("AuraAliases", filter, highlight, unit, spells, buffs)
	local desc = BuildDesc(filter, highlight, unit, buffs)
	return Configure(key, desc, spells, unit, "UNIT_AURA", BuildAuraHandler_FirstOf(filter, highlight, unit, buffs, 3), providers, 3)
end

local function ShowCountAndHighlight(key, spells, unit, events, handler, highlight, desc, descWhat, getValue, getMax, providers)
	if type(handler) == "function" then
		-- User-supplied handler
		local wrappedHandler = function(units, model)
			local actualUnit = units[unit]
			if not actualUnit then return end
			local maxi = getMax(actualUnit)
			if not maxi then return end
			model.maxCount = maxi
			if maxi == 0 then return end
			local value = getValue(actualUnit)
			if value == nil then return end
			return handler(value, maxi, model, highlight)
		end
		return Configure(key, desc, spells, unit, events, wrappedHandler, providers, 4)
	end

	local showHandler = function(units, model)
		local actualUnit = units[unit]
		if not actualUnit then return end
		local count = getValue(actualUnit)
		if not count or count == 0 then return end
		model.count = count
		model.maxCount = getMax(actualUnit) or 0
		return true
	end
	local showRule = Configure(key..'Display', format(L["Show %s."], descWhat), spells, unit, events, showHandler, providers, 4)
	if not handler or not highlight then
		return showRule
	end

	local showHighlight = GetHighlightHandler(highlight)
	local highlightDesc = DescribeHighlight(highlight)
	local test

	if handler == 1 then
		desc = format(L["%s when your %s reaches its maximum."], highlightDesc, descWhat)
		test = function(current, maxi) return current >= maxi end

	elseif handler == -1 then
		desc = format(L["%s when your %s is less than its maximum."], highlightDesc, descWhat)
		test = function(current, maxi) return current < maxi end

	elseif type(handler) ~= "number" then
		error("Invalid handler type, expected function, number or nil, got "..type(handler), 4)

	elseif handler < -1.0 then
		desc = format(L["%s when your %s is below %s."], highlightDesc, descWhat, handler)
		test = function(current) return -current > handler end

	elseif handler < 0 then
		desc = format(L["%s when your %s is less than %s."], highlightDesc, descWhat, floor(-100 * handler)..'%')
		test = function(current, maxi) return -current / maxi > handler end

	elseif handler < 1.0 then
		desc = format(L["%s when your %s is greater than or equal to %s."], highlightDesc, descWhat, floor(100 * handler)..'%')
		test = function(current, maxi) return current / maxi >= handler end

	else
		desc = format(L["%s when your %s is greater than or equal to %s."], highlightDesc, descWhat, handler)
		test = function(current) return current >= handler end
	end

	local highlightHandler = function(units, model)
		local actualUnit = units[unit]
		if not actualUnit then return end
		local maxi = getMax(actualUnit)
		if not maxi then return end
		model.maxCount = maxi
		local value = getValue(actualUnit)
		if maxi == 0 or value == nil or not test(value, maxi) then return end
		showHighlight(model)
		return true
	end

	return {
		showRule,
		Configure(key..'Threshold', desc, spells, unit, events, highlightHandler, providers, 4)
	}
end

local function ShowDispellable(spells, unit, canDispel, providers, highlight, desc)
	local filter = unit == 'enemy' and 'HELPFUL' or 'HARMFUL'
	local key = BuildKey('Dispel', unit, highlight)
	local handler = BuildDispelHandler(filter, highlight, unit, AsSet(canDispel, 'string', 4))
	highlight = highlight or 'hint'
	desc = desc or BuildDesc(filter == 'HELPFUL' and L['a buff you can dispel'] or L['a debuff you can dispel'], highlight, unit)

	return Configure(key, desc, spells, unit, 'UNIT_AURA', handler, providers, 4)
end

local function ShowPower(spells, powerType, handler, highlight, providers, desc)
	local events, powerLoc, powerIndex
	if type(powerType) == "string" then
		powerIndex = PowerType[powerType]
		if not powerIndex then
			error("Unknown power "..powerType, 3)
        end
		local powerKey = powerType:gsub('(%S)(%u)', '%1_%2'):upper()
		powerLoc = _G[powerKey] or _G['POWER_TYPE_'..powerKey]
		events = { "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER" }
	else
		error("Invalid power type value, expected string, got "..type(powerType), 3)
	end

	local key = BuildKey("ShowPower", powerType, highlight)

	return ShowCountAndHighlight(
		key,
		spells,
		"player",
		events,
		handler or 1,
		highlight or "hint",
		desc,
		powerLoc,
		function() return scrubsecretvalues(UnitPower("player", powerIndex)) end,
		function() return scrubsecretvalues(UnitPowerMax("player", powerIndex)) end,
		providers
	)
end

local function ShowHealth(spells, unit, handler, highlight, providers, desc)
	return ShowCountAndHighlight(
		BuildKey("ShowHealth", unit, highlight),
		spells,
		unit,
		{ "UNIT_HEALTH", "UNIT_MAXHEALTH" },
		handler or 1,
		highlight or "hint",
		desc,
		_G.HEALTH,
		function(actualUnit) return scrubsecretvalues(UnitHealth(actualUnit)) end,
		function(actualUnit) return scrubsecretvalues(UnitHealthMax(actualUnit)) end,
		providers
	)
end

local function ShowStacks(spells, aura, maxi, unit, handler, highlight, providers, desc)
	unit = unit or "player"
	local key = BuildKey("ShowStacks", aura, unit, highlight)

	local getMax
	if type(maxi) == "number" then
		getMax = function() return maxi end
	elseif type(maxi) == "function" then
		getMax = maxi
	elseif not maxi then
		getMax = function() return math.huge end
	end

	local GetPlayerAura = unit == "enemy" and GetPlayerDebuff or GetPlayerBuff

	return ShowCountAndHighlight(
		key,
		spells,
		unit,
		"UNIT_AURA",
		handler,
		highlight or (handler and "hint"),
		desc,
		format(L["stacks of %s"], DescribeAllSpells(aura)),
		function(unit)
			if not unit or unit == '' then return 0 end
			local _, count = GetPlayerAura(unit, aura)
			return count or 0
		end,
		getMax,
		providers
	)
end

local function ShowReactive(spells, desc)
	local funcs = {}
	for _, spell in ipairs(AsList(spells, "number", 3)) do
		local handler = function(_, model)
			local usable, noPower = IsSpellUsable(spell)
			if usable or noPower then
				model.flash = true
			end
		end
		timerlessHandlers[handler] = true
		tinsert(funcs, Configure(
			BuildKey("ShowReactive", spell),
			desc or L["Flash when @NAME becomes usable."],
			spell,
			"player",
			"SPELL_UPDATE_USABLE",
			handler,
			nil,
			3
		))
	end
	return funcs
end

local function ShowTempPet(spells, guid, highlight, providers, description)
	highlight = highlight or 'good'
	description = description or L['Show the duration of @NAME']
	local key = BuildKey('TempPet', guid, highlight)
	local handler = BuildTemporaryPetHandler(guid, highlight)

	return Configure(key, description, spells, 'player', 'UNIT_PET', handler, providers, 4)
end

local WEAPON_ENCHANT_EVENTS = {
	'WEAPON_ENCHANT_CHANGED', 'WEAPON_SLOT_CHANGED', 'PLAYER_EQUIPMENT_CHANGED',
	'PLAYER_REGEN_DISABLED', 'PLAYER_REGEN_ENABLED',
}
addon.WEAPON_ENCHANT_EVENTS = WEAPON_ENCHANT_EVENTS

local function ShowTempWeaponEnchant(spells, enchant, highlight, providers, description)
	highlight = highlight or 'good'
	description = description or L['Show the duration of @NAME']
	local key = BuildKey('WeaponEnchant', enchant, highlight)
	local handler = BuildTemporaryWeaponEnchantHandler(enchant, highlight)

	return Configure(key, description, spells, 'player', WEAPON_ENCHANT_EVENTS, handler, providers, 4)
end

-- A weapon poison: the coating, and the debuffs it leaves on the target.
local function ShowWeaponPoison(spells, enchant, debuffs, providers)
	local key, desc = BuildKey('WeaponEnchant', enchant, 'good'), L['Show the duration of @NAME']
	local plain = BuildTemporaryWeaponEnchantHandler(enchant, 'good')
	if not debuffs then
		return Configure(key, desc, spells, 'player', WEAPON_ENCHANT_EVENTS, plain, providers, 4)
	end
	debuffs = AsList(debuffs, "number", 4)
	local debuffRule = AuraAliases("HARMFUL PLAYER", "bad", "enemy", spells, debuffs, providers)
	-- same key as AuraAliases builds: with that rule turned off, the coating has the button to itself
	local debuffKey = BuildKey("AuraAliases", "HARMFUL PLAYER", "bad", "enemy", spells, debuffs)
	local yielding = BuildTemporaryWeaponEnchantHandler(enchant, 'good', debuffs)
	local handler = function(units, model)
		if addon.db.profile.rules[debuffKey] then
			return yielding(units, model)
		end
		return plain(units, model)
	end
	-- its timer never shares the button with the debuff's, which the engine can then draw in the usual place
	timerlessHandlers[handler] = true

	local coatingRule = Configure(key, desc, spells, 'player', WEAPON_ENCHANT_EVENTS, handler, providers, 4)
	return { coatingRule, debuffRule }
end

-- slot: the totem slot, as a number or one of "fire", "earth", "water" and "air"
local function ShowTotem(spells, totemTexture, slot, highlight, providers, description)
	slot = TOTEM_SLOTS[slot] or slot
	if type(slot) ~= "number" or slot < 1 or slot > 6 then
		error("Invalid totem slot, expected an element name or a slot number, got "..tostring(slot), 3)
	end
	highlight = highlight or 'good'
	description = description or L['Show the duration of @NAME']
	local key = BuildKey('Totem', totemTexture, highlight)
	local handler = BuildTotemHandler(totemTexture, slot, highlight, spells)

	return Configure(key, description, spells, 'player', 'PLAYER_TOTEM_UPDATE', handler, providers, 4)
end

local function FilterOut(spells, exclude)
	local result = {}
	for _, spell in ipairs(spells) do
		if not exclude[spell] then
			tinsert(result, spell)
		end
	end
	return result
end

local ImportPlayerSpells
do
	local band = bit.band
	local bxor = bit.bxor
	local UNIQUE_AURA = LibPlayerSpells.constants.UNIQUE_AURA
	local INVERT_AURA = LibPlayerSpells.constants.INVERT_AURA
	local TARGETING = LibPlayerSpells.masks.TARGETING
	local HARMFUL = LibPlayerSpells.constants.HARMFUL
	local PERSONAL = LibPlayerSpells.constants.PERSONAL
	local PET = LibPlayerSpells.constants.PET
	local IMPORTANT = LibPlayerSpells.constants.IMPORTANT
	local SOURCE = LibPlayerSpells.masks.SOURCE

	local function WarnOnStaleData(category)
		local _, patch = LibPlayerSpells:GetVersionInfo(category)
		local _, _, _, build = _G.GetBuildInfo()

		if math.floor(patch / 1e4) < math.floor(build / 1e4) then
			print(
				format(
					'%s |cffe7c82aThe spell data for %s is for the previous expansion and is inaccurate.|r',
					format('|cff00ccff%s:|r', addonName),
					category
				)
			)
		end
	end

	function ImportPlayerSpells(category, ...)
		if not LibPlayerSpells.__categories[category] then
			error(format("Invalid category for ImportPlayerSpells: %s", category))
		end

		WarnOnStaleData(category)

		local categoryMask = LibPlayerSpells.constants[category]
		local exceptions = AsSet({...}, "number", 3)
		local builders = {}
		for buff, flags, provider, modified in LibPlayerSpells:IterateSpells(category, "AURA", "CROWD_CTRL DISPEL RAIDBUFF") do
			local providers = provider ~= buff and FilterOut(AsList(provider, "number"), exceptions)
			local spells = FilterOut(AsList(modified, "number"), exceptions)
			if not exceptions[buff] and #spells > 0 and (not providers or #providers > 0) then
				local filter, highlight, token = "HELPFUL", "good", "ally"
				local targeting = band(flags, TARGETING)
				local source = band(flags, SOURCE)
				if targeting == HARMFUL then
					filter, highlight, token = "HARMFUL", "bad", "enemy"
				elseif targeting == PERSONAL then
					token = "player"
				elseif targeting == PET then
					token = "pet"
				end
				if band(flags, INVERT_AURA) ~= 0 then
					filter = (filter == "HARMFUL") and "HELPFUL" or "HARMFUL"
				end
				if band(flags, UNIQUE_AURA) == 0 and bxor(source, categoryMask) == 0 then
					filter = filter.." PLAYER"
				end
				if band(flags, IMPORTANT) ~= 0 then
					highlight = "flash"
				end
				local key = BuildKey('LibPlayerSpell', provider, modified, filter, highlight, token, buff)
				local desc = BuildDesc(filter, highlight, token, buff).." ["..DescribeLPSSource(category).."]"
				local handler = BuildAuraHandler_Longest(filter, highlight, token, buff, 3)
				tinsert(builders, Configure(key, desc, spells, token, "UNIT_AURA", handler, provider, 3))
			end
		end
		return (#builders > 1) and builders or builders[1]
	end
end

------------------------------------------------------------------------------
-- Environment setup
------------------------------------------------------------------------------

-- Wrap an existing function to accept all its arguments in a table
local function WrapTableArgFunc(func)
	return function(args)
		return func(unpack(args))
	end
end

-- Base "globals"
local baseEnv = {
	-- Common functions and constatns
	L            = addon.L,
	Debug        = Debug,
	PLAYER_CLASS = PLAYER_CLASS,

	-- Game flavor
	flavor     = addon.flavor,
	expansion  = addon.expansion,
	isFlavor   = addon.isFlavor,
	hasSecrets = addon.hasSecrets,
	issecretvalue = issecretvalue,
	GetUnitCast = GetUnitCast,

	LE_EXPANSION_CLASSIC                = _G.LE_EXPANSION_CLASSIC,
	LE_EXPANSION_BURNING_CRUSADE        = _G.LE_EXPANSION_BURNING_CRUSADE,
	LE_EXPANSION_WRATH_OF_THE_LICH_KING = _G.LE_EXPANSION_WRATH_OF_THE_LICH_KING,
	LE_EXPANSION_CATACLYSM              = _G.LE_EXPANSION_CATACLYSM,

	-- Intended to be used un Lua
	AddRuleFor               = AddRuleFor,
	BuildAuraHandler_Single  = BuildAuraHandler_Single,
	BuildAuraHandler_Longest = BuildAuraHandler_Longest,
	BuildAuraHandler_FirstOf = BuildAuraHandler_FirstOf,
	BuildDispelHandler       = BuildDispelHandler,
	InCombatOnly             = InCombatOnly,
	BuildTemporaryPetHandler = BuildTemporaryPetHandler,
	BuildTotemHandler        = BuildTotemHandler,

	-- Description helpers
	BuildDesc         = addon.BuildDesc,
	BuildKey          = addon.BuildKey,
	DescribeHighlight = addon.DescribeHighlight,
	DescribeFilter    = addon.DescribeFilter,
	DescribeAllTokens = addon.DescribeAllTokens,
	DescribeAllSpells = addon.DescribeAllSpells,
	DescribeLPSSource = addon.DescribeLPSSource,

	-- Basic functions
	Configure = WrapTableArgFunc(Configure),
	ImportPlayerSpells = WrapTableArgFunc(ImportPlayerSpells),
	PassiveModifier = WrapTableArgFunc(PassiveModifier),
	ShowDispellable = WrapTableArgFunc(ShowDispellable),
	ShowHealth = WrapTableArgFunc(ShowHealth),
	ShowPower = WrapTableArgFunc(ShowPower),
	ShowReactive = WrapTableArgFunc(ShowReactive),
	ShowStacks = WrapTableArgFunc(ShowStacks),
	ShowTempPet = WrapTableArgFunc(ShowTempPet),
	ShowTempWeaponEnchant = WrapTableArgFunc(ShowTempWeaponEnchant),
	ShowWeaponPoison = WrapTableArgFunc(ShowWeaponPoison),
	ShowTotem = WrapTableArgFunc(ShowTotem),

	-- High-level functions
	SimpleDebuffs = function(spells)
		return Auras("HARMFUL PLAYER", "bad", "enemy", spells)
	end,

	SharedSimpleDebuffs = function(spells)
		return Auras("HARMFUL", "bad", "enemy", spells)
	end,

	SimpleBuffs = function(spells)
		return Auras("HELPFUL PLAYER", "good", "ally", spells)
	end,

	SharedSimpleBuffs = function(spells)
		return Auras("HELPFUL", "good", "ally", spells)
	end,

	LongestDebuffOf = function(spells, buffs)
		local key = BuildKey('LongestDebuffOf', spells, buffs)
		local desc =  BuildDesc("HARMFUL", "bad", "enemy", buffs)
		return Configure(key, desc, spells, "enemy", "UNIT_AURA", BuildAuraHandler_Longest("HARMFUL", "bad", "enemy", buffs or spells, 2), nil, 2)
	end,

	SelfBuffs = function(spells)
		return Auras("HELPFUL PLAYER", "good", "player", spells)
	end,

	PetBuffs = function(spells)
		return Auras("HELPFUL PLAYER", "good", "pet", spells)
	end,

	BuffAliases = function(args)
		return AuraAliases("HELPFUL PLAYER", "good", "ally", unpack(args))
	end,

	DebuffAliases = function(args)
		return AuraAliases("HARMFUL PLAYER", "bad", "enemy", unpack(args))
	end,

	SelfBuffAliases = function(args)
		return AuraAliases("HELPFUL PLAYER", "good", "player", unpack(args))
	end,
}
for name, func in pairs(addon.AuraTools) do
	baseEnv[name] = func
end

local RULES_ENV = addon.BuildSafeEnv(
	baseEnv,
	-- Allowed Libraries
	{
		"LibPlayerSpells-1.0", "LibSpellbook-1.0", "LibItemBuffs-1.0"
	},
	-- Allowed globals
	{
		-- lua
		"bit", "ceil", "floor", "format", "ipairs", "math", "max", "min", "next", "pairs", "print",
		"select", "string", "table", "tinsert", "type",
		-- WoW API
		"GetNumGroupMembers", "GetPetTimeRemaining", "GetRuneCooldown", "GetShapeshiftFormID", "GetSpellBonusHealing",
		"GetSpellCharges", "GetSpellCount", "GetSpellInfo", "GetTime", "GetTotemInfo", "GetWeaponEnchantInfo",
		"HasPetSpells", "IsPlayerSpell", "UnitCanAttack", "UnitCastingInfo", "UnitChannelInfo", "UnitClass", "UnitGUID",
		"UnitHealth", "UnitHealthMax", "UnitIsDeadOrGhost", "UnitIsPlayer", "UnitName", "UnitPower", "UnitPowerMax",
		"UnitStagger",
	}
)

-- Under secret value restrictions these read as nil instead of erroring on the first comparison in a rule.
-- Only functions whose nil already means "nothing" are scrubbed: UnitCastingInfo, UnitChannelInfo, GetTotemInfo
-- and GetSpellCharges are handed over as they are, and a rule has to check their returns with issecretvalue, or
-- use GetUnitCast.
if addon.hasSecrets then
	for _, name in ipairs({
		"UnitHealth", "UnitHealthMax", "UnitPower", "UnitPowerMax", "UnitGUID", "GetSpellCount",
	}) do
		local func = rawget(baseEnv, name)
		if func then
			baseEnv[name] = function(...) return scrubsecretvalues(func(...)) end
		end
	end
end

function addon.Restricted(func)
	return setfenv(func, RULES_ENV)
end
