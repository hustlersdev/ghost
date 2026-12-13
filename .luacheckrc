-- Luacheck settings for GHOST. The game runs Lua 5.1, so that is the standard library allowed everywhere, and
-- every game global the addon touches is listed by name below. Listing them means a misspelt API name or a
-- forgotten `local` shows up as an error instead of a silent nil in game.

std = "lua51"
max_line_length = 120

-- Every GHOST file starts with `local ADDON, ns = ...` whether it needs the name or not, methods take self by
-- convention even when they ignore it, and frame scripts often name their own self inside a method.
ignore = { "211/ADDON", "212/self", "432/self" }

-- The bundled libraries are other people's code, kept exactly as released, and the reference clone is not part
-- of the repository at all. The CI actions install Lua and LuaRocks into .lua and .luarocks in the checkout.
exclude_files = {
    "addon/GHOST/Libs/",
    "reference/",
    ".lua/",
    ".luarocks/",
    "lua_modules/",
    "internal/",
}

-- These are the game's functions, tables and constants that the addon reads. When a file starts using a new
-- one, it is added here on purpose rather than allowed wholesale.
local wow_read_globals = {
    -- Libraries loaded before the addon's own files
    "LibStub",

    -- Lua helpers the game adds to the global table
    "strtrim", "strsplit", "tinsert", "wipe", "time", "date",

    -- Error handling and secret values
    "geterrorhandler", "issecretvalue",

    -- Time and timers
    "GetTime", "GetServerTime", "C_Timer", "C_DateAndTime", "GetCurrentRegion",

    -- Frames, templates and the interface
    "CreateFrame", "UIParent", "Minimap", "GameTooltip", "UISpecialFrames", "DEFAULT_CHAT_FRAME",
    "CommunitiesFrame", "C_Club", "GameTooltip_Hide", "RaidNotice_AddMessage", "RaidWarningFrame", "ChatTypeInfo", "GetBindingKey", "GetBindingAction", "ClearOverrideBindings", "SetOverrideBindingClick",
    "InCombatLockdown", "hooksecurefunc", "MenuUtil", "UIDropDownMenu_Initialize", "UIDropDownMenu_CreateInfo", "UIDropDownMenu_AddButton", "ToggleDropDownMenu", "UnitPopup_OpenMenu", "GetNumGroupMembers", "UnitName", "CreateColor", "GetFileIDFromPath", "SetLargeGuildTabardTextures", "SetSmallGuildTabardTextures", "GetGuildTabardFiles", "GetItemQualityColor", "GetItemIcon", "RANDOM_ROLL_RESULT", "SetLootMethod", "GuildInvite", "LoggingCombat", "JoinTemporaryChannel", "GetChannelName", "ChatFrame_RemoveChannel", "LeaveChannelByName", "NUM_CHAT_WINDOWS", "WorldMapFrame", "C_Map", "IsInInstance", "STANDARD_TEXT_FONT", "ITEM_QUALITY_COLORS", "UnitGUID", "UnitPlayerControlled", "strsplit", "InviteUnit", "LeaveParty", "AcceptGroup", "StaticPopup_Hide", "HandleModifiedItemClick", "IsAltKeyDown", "IsControlKeyDown", "GetTargetTradeMoney", "GetPlayerTradeMoney", "ERR_TRADE_COMPLETE", "GetContainerNumSlots", "C_Container", "GetContainerItemInfo", "GetMoney", "GetNumGuildBankTabs", "GetGuildBankTabInfo", "GetGuildBankItemLink", "GetGuildBankItemInfo", "GetGuildBankMoney", "GetNumGuildBankTransactions", "GetGuildBankTransaction", "GetNumGuildBankMoneyTransactions", "GetGuildBankMoneyTransaction", "QueryGuildBankTab", "QueryGuildBankLog", "MAX_GUILDBANK_SLOTS_PER_TAB", "MAX_GUILDBANK_TABS", "GetCurrentGuildBankTab", "GetTradeSkillLine", "GetNumTradeSkills", "GetTradeSkillInfo", "GetTradeSkillItemLink", "GetCraftDisplaySkillLine", "GetNumCrafts", "GetCraftInfo", "GetCraftItemLink", "GetCraftRecipeLink", "C_TradeSkillUI", "GetSpellInfo", "ChatEdit_InsertLink", "GetCurrentKeyBoardFocus", "RandomRoll", "C_RandomRoll", "SendChatMessage", "IsInGroup", "GetItemCount", "UnitClass", "LOOT_ITEM", "LOOT_ITEM_SELF", "LOOT_ITEM_MULTIPLE", "LOOT_ITEM_SELF_MULTIPLE", "GetItemInfo", "GetLootMethod", "UnitIsUnit", "GetInstanceInfo", "GetRealZoneText", "CanEditMOTD", "CanEditGuildInfo", "GetGuildRosterMOTD", "GetGuildInfoText", "GuildSetMOTD", "SetGuildInfoText", "IsShiftKeyDown", "GetGuildLogoInfo", "IsInRaid", "GetRaidRosterInfo", "UnitIsGroupLeader", "UnitIsGroupAssistant", "PromoteToLeader", "GetTexCoordsForRole", "ReloadUI", "ChatFrame_SendTell", "C_PartyInfo", "CLASS_ICON_TCOORDS", "GetSpellTexture", "C_Spell", "UnitFactionGroup", "ToggleGuildFrame", "ToggleCommunitiesFrame",
    "PanelTemplates_TabResize", "PanelTemplates_SelectTab", "PanelTemplates_DeselectTab",
    "SetPortraitToTexture", "GetCursorPosition", "PlaySound", "SOUNDKIT",
    "ScrollUtil", "ScrollBoxConstants", "CreateScrollBoxListLinearView", "CreateDataProvider",
    "C_XMLUtil", "NORMAL_FONT_COLOR", "RAID_CLASS_COLORS", "LOCALIZED_CLASS_NAMES_MALE", "CLOSE",

    -- Events and addon metadata
    "C_EventUtils", "C_AddOns", "GetAddOnMetadata",

    -- Addon messages and encounters
    "C_ChatInfo", "IsEncounterInProgress",

    -- The player and their character
    "UnitFullName", "UnitClass", "UnitLevel", "GetNormalizedRealmName", "GetRealmName",
    "GetInventoryItemLink", "GetAverageItemLevel", "GetDetailedItemLevelInfo", "C_Item",
    "GetProfessions", "GetProfessionInfo", "GetNumSkillLines", "GetSkillLineInfo",

    -- The guild
    "IsInGuild", "GetGuildInfo", "GetNumGuildMembers", "GetGuildRosterInfo", "GetGuildRosterLastOnline",
    "GuildRoster", "C_GuildInfo", "GuildUninvite", "CanViewOfficerNote",
    "Menu",
    "QueryGuildEventLog", "GetNumGuildEvents", "GetGuildEventInfo",
    "CanGuildPromote", "CanGuildDemote", "GuildControlGetNumRanks", "GuildControlGetRankName",
    "ChatFrame_AddMessageEventFilter", "ERR_GUILD_PROMOTE_SSS", "ERR_GUILD_DEMOTE_SSS",
}

files["addon/GHOST/"] = {
    -- The addon defines its saved variables, its slash command and the GHOST global that /run and the tests use.
    globals = { "GHOSTDB", "GHOSTCharDB", "GHOST_INBOX", "GHOST", "SLASH_GHOST1", "SLASH_GHOSTDR1", "SLASH_GHOSTDR2", "SlashCmdList", "BINDING_HEADER_GHOST",
        "BINDING_NAME_GHOST_SCRATCHPAD", "BINDING_NAME_GHOST_PINNED", "GHOST_ToggleScratchpad", "GHOST_TogglePinned",
        "BINDING_NAME_GHOST_DEATHROLL", "GHOST_ToggleDeathroll" },
    read_globals = wow_read_globals,
}

-- The probe is a throwaway addon for checks in game, so it gets its own short list instead of the addon's, and
-- its long diagnostic lines are allowed.
files["tools/probe/"] = {
    max_line_length = false,
    globals = { "GHOSTProbeDB", "SLASH_GHOSTPROBE1", "SlashCmdList" },
    read_globals = {
        "strsplit", "strtrim", "wipe", "time", "date", "debugprofilestop", "issecretvalue",
        "Enum", "LoggingCombat", "C_ChatInfo", "C_RestrictedActions", "C_Map", "C_Timer", "C_AddOns",
        "CreateFrame", "UIParent", "DEFAULT_CHAT_FRAME", "GetServerTime", "GetBuildInfo", "GetAddOnInfo",
        "IsInGuild", "IsEncounterInProgress", "GetNumGuildBankTabs", "UnitName", "UnitGUID",
        "IsInRaid", "IsInInstance", "IsInGroup", "InCombatLockdown",
    },
}

-- The specs run under busted, and the stub builds a game environment out of the standard library by hand.
files["tests/"] = {
    std = "+busted",
}
