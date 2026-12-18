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

local _, addon = ...

if not addon.isClass('ROGUE') then return end
if not addon.isFlavor('forever') then return end

AdiButtonAuras:RegisterRules(function()
	Debug('Rules', 'Adding forever rogue rules')

	-- The poisons sit on the action bar as items. The debuff, when a poison has one,
	-- takes over the border and the texts while it is on the target.
	local poisons = { -- { item, enchant id, target debuff }
		{ 'item:2892', 7, 2818 }, -- Begin Deadly Poison
		{ 'item:2893', 8, 2819 },
		{ 'item:8984', 626, 11353 },
		{ 'item:8985', 627, 11354 },
		{ 'item:20844', 2630, 25349 }, -- End Deadly Poison
		{ 'item:6947', 323 }, -- Begin Instant Poison
		{ 'item:6949', 324 },
		{ 'item:6950', 325 },
		{ 'item:8926', 623 },
		{ 'item:8927', 624 },
		{ 'item:8928', 625 }, -- End Instant Poison
		{ 'item:10918', 703, 13218 }, -- Begin Wound Poison
		{ 'item:10920', 704, 13222 },
		{ 'item:10921', 705, 13223 },
		{ 'item:10922', 706, 13224 }, -- End Wound Poison
		{ 'item:3775', 22, 3409 }, -- Begin Crippling Poison
		{ 'item:3776', 603, 11201 }, -- End Crippling Poison
		{ 'item:5237', 35, 5760 }, -- Begin Mind-numbing Poison
		{ 'item:6951', 23, 8692 },
		{ 'item:9186', 643, 11398 }, -- End Mind-numbing Poison
	}

	local rules = {
		ImportPlayerSpells { 'ROGUE' },

		ShowReactive {
			14251, -- Riposte
			L['Flash when @NAME is usable after you parry.'],
		},

		-- REVIEW: Ghostly Strike's second buff lets the next Ambush or Garrote skip Stealth
		PassiveModifier {
			14278, -- Ghostly Strike
			{
				8676, -- Begin Ambush
				8724,
				8725,
				11267,
				11268,
				11269, -- End Ambush
				703, -- Begin Garrote
				8631,
				8632,
				8633,
				11289,
				11290, -- End Garrote
			},
			1329326, -- Ghostly Strike (no Stealth needed)
		},

		ShowPower {
			{
				408, -- Begin Kidney Shot
				8643, -- End Kidney Shot
				1943, -- Begin Rupture
				8639,
				8640,
				11273,
				11274,
				11275, -- End Rupture
				5171, -- Begin Slice and Dice
				6774, -- End Slice and Dice
				2098, -- Begin Eviscerate
				6760,
				6761,
				6762,
				8623,
				8624,
				11299,
				11300,
				31016, -- End Eviscerate
				8647, -- Begin Expose Armor
				8649,
				8650,
				11197,
				11198, -- End Expose Armor
				1316709, -- Begin Death Mark
				1325756,
				1325757,
				1325758, -- End Death Mark
			},
			'ComboPoints',
		},
	}

	for _, poison in ipairs(poisons) do
		tinsert(rules, ShowWeaponPoison { poison[1], poison[2], poison[3] })
	end

	return rules
end)
