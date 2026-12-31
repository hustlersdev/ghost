std = "lua51"
max_line_length = 120

ignore = { "211/ADDON", "212/self", "432/self" }

exclude_files = {
    "addon/GHOST/Libs/",
    "reference/",
    ".lua/",
    ".luarocks/",
    "lua_modules/",
    "internal/",
}

local wow_read_globals = {
    "LibStub",

    "strtrim", "strsplit", "tinsert", "wipe", "time", "date",

    "geterrorhandler", "issecretvalue",

    "GetTime", "GetServerTime", "C_Timer", "C_DateAndTime", "GetCurrentRegion",

    "CreateFrame", "CreateFont", "UIParent", "Minimap", "GameTooltip", "UISpecialFrames", "DEFAULT_CHAT_FRAME",
    "CommunitiesFrame", "C_Club", "GameTooltip_Hide", "RaidNotice_AddMessage", "RaidWarningFrame", "ChatTypeInfo", "GetBindingKey", "GetBindingAction", "ClearOverrideBindings", "SetOverrideBindingClick",
    "InCombatLockdown", "hooksecurefunc", "MenuUtil", "UIDropDownMenu_Initialize", "UIDropDownMenu_CreateInfo", "UIDropDownMenu_AddButton", "ToggleDropDownMenu", "UnitPopup_OpenMenu", "GetNumGroupMembers", "UnitName", "CreateColor", "GetFileIDFromPath", "SetLargeGuildTabardTextures", "SetSmallGuildTabardTextures", "GetGuildTabardFiles", "GetItemQualityColor", "GetItemIcon", "RANDOM_ROLL_RESULT", "SetLootMethod", "GuildInvite", "LoggingCombat", "JoinTemporaryChannel", "GetChannelName", "ChatFrame_RemoveChannel", "LeaveChannelByName", "GetChannelList", "NUM_CHAT_WINDOWS", "WorldMapFrame", "C_Map", "IsInInstance", "STANDARD_TEXT_FONT", "ITEM_QUALITY_COLORS", "UnitGUID", "UnitPlayerControlled", "strsplit", "InviteUnit", "LeaveParty", "AcceptGroup", "StaticPopup_Hide", "HandleModifiedItemClick", "IsAltKeyDown", "IsControlKeyDown", "GetTargetTradeMoney", "GetPlayerTradeMoney", "ERR_TRADE_COMPLETE", "GetContainerNumSlots", "C_Container", "GetContainerItemInfo", "GetMoney", "GetNumGuildBankTabs", "GetGuildBankTabInfo", "GetGuildBankItemLink", "GetGuildBankItemInfo", "GetGuildBankMoney", "GetNumGuildBankTransactions", "GetGuildBankTransaction", "GetNumGuildBankMoneyTransactions", "GetGuildBankMoneyTransaction", "QueryGuildBankTab", "QueryGuildBankLog", "MAX_GUILDBANK_SLOTS_PER_TAB", "MAX_GUILDBANK_TABS", "GetCurrentGuildBankTab", "GetTradeSkillLine", "DepositGuildBankMoney", "GetNumTradeSkills", "GetTradeSkillInfo", "GetTradeSkillItemLink", "GetCraftDisplaySkillLine", "GetNumCrafts", "GetCraftInfo", "GetCraftItemLink", "GetCraftRecipeLink", "C_TradeSkillUI", "GetSpellInfo", "GetSpellLink", "ChatEdit_InsertLink", "GetCurrentKeyBoardFocus", "RandomRoll", "C_RandomRoll", "SendChatMessage", "IsInGroup", "GetItemCount", "UnitClass", "LOOT_ITEM", "LOOT_ITEM_SELF", "LOOT_ITEM_MULTIPLE", "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ROLL_ROLLED_NEED", "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS", "LOOT_ROLL_ROLLED_GREED", "LOOT_ROLL_WON", "LOOT_ROLL_YOU_WON", "GetItemInfo", "GetLootMethod", "UnitIsUnit", "GetInstanceInfo", "GetRealZoneText", "CanEditMOTD", "GetNumLootItems", "GetLootSlotLink", "GetLootThreshold", "GetLootSourceInfo", "CanEditGuildInfo", "GetGuildRosterMOTD", "GetGuildInfoText", "GuildSetMOTD", "SetGuildInfoText", "IsShiftKeyDown", "GetGuildLogoInfo", "IsInRaid", "GetRaidRosterInfo", "UnitIsGroupLeader", "UnitIsGroupAssistant", "PromoteToLeader", "IsMouseButtonDown", "C_RecentAllies", "GetClassInfo", "GetTexCoordsForRole", "ReloadUI", "ChatFrame_SendTell", "C_PartyInfo", "CLASS_ICON_TCOORDS", "GetSpellTexture", "C_Spell", "UnitFactionGroup", "ToggleGuildFrame", "ToggleCommunitiesFrame",
    "PanelTemplates_TabResize", "PanelTemplates_SelectTab", "PanelTemplates_DeselectTab",
    "SetPortraitToTexture", "GetCursorPosition", "GetPhysicalScreenSize", "PlaySound", "GetCVar", "SOUNDKIT",
    "ScrollUtil", "ScrollBoxConstants", "CreateScrollBoxListLinearView", "CreateDataProvider",
    "C_XMLUtil", "NORMAL_FONT_COLOR", "RAID_CLASS_COLORS", "LOCALIZED_CLASS_NAMES_MALE", "UNKNOWNOBJECT", "CLOSE",

    "C_EventUtils", "C_AddOns", "GetAddOnMetadata",

    "C_ChatInfo", "IsEncounterInProgress",

    "UnitFullName", "UnitClass", "UnitLevel", "GetNormalizedRealmName", "GetRealmName",
    "GetInventoryItemLink", "GetAverageItemLevel", "GetDetailedItemLevelInfo", "C_Item",
    "GetProfessions", "GetProfessionInfo", "GetNumSkillLines", "GetSkillLineInfo",

    "IsInGuild", "GetGuildInfo", "GetNumGuildMembers", "GetGuildRosterInfo", "GetGuildRosterLastOnline",
    "GuildRoster", "C_GuildInfo", "GuildUninvite", "CanViewOfficerNote",
    "Menu",
    "QueryGuildEventLog", "GetNumGuildEvents", "GetGuildEventInfo",
    "CanGuildPromote", "CanGuildDemote", "GuildControlGetNumRanks", "GuildControlGetRankName",
    "ChatFrame_AddMessageEventFilter", "ERR_CHAT_PLAYER_NOT_FOUND_S",
    "ERR_GUILD_PROMOTE_SSS", "ERR_GUILD_DEMOTE_SSS", "ERR_GUILD_JOIN_S", "ERR_GUILD_INVITE_S",
    "ERR_GUILD_LEAVE_S", "ERR_GUILD_REMOVE_SS",
    "UnitGroupRolesAssigned",
    "C_Reputation", "GetFactionInfoByID",
    "UiMapPoint", "C_SuperTrack", "TomTom", "ToggleWorldMap", "OpenMapAPI", "ChatFrame_ContainsMessageGroup",
    "GetTalentTabInfo",
    "EJ_GetNumTiers", "EJ_SelectTier", "EJ_GetCurrentTier", "EJ_GetInstanceByIndex", "EJ_SelectInstance",
    "EJ_GetEncounterInfoByIndex", "EJ_GetCreatureInfo", "EncounterJournal",
    "EJ_GetEncounterInfo", "EJ_GetSectionInfo", "C_EncounterJournal",
    "CanEditPublicNote", "CanEditOfficerNote", "GuildRosterSetPublicNote", "GuildRosterSetOfficerNote",
    "Settings", "SettingsPanel", "HideUIPanel",
    "UnitRace", "UnitSex", "UnitOnTaxi", "UnitIsVisible", "UnitIsConnected", "IsUnitModelReadyForUI", "UnitIsPlayer", "GetSpellDescription", "ITEM_CLASSES_ALLOWED",
    "debugprofilestop", "SetPortraitTexture",
    "C_InstanceEncounter", "C_CVar", "C_UI", "C_LootHistory",
    "GiveMasterLoot", "GetMasterLootCandidate", "InitiateTrade", "ClickTradeButton", "GetTradePlayerItemLink", "CursorHasItem", "ClearCursor", "C_TooltipInfo", "BIND_TRADE_TIME_REMAINING", "UnitClassification", "DoMasterLootRoll",
}

files["addon/GHOST/"] = {
    globals = { "GHOSTDB", "GHOSTCharDB", "GHOST_INBOX", "GHOST", "SLASH_GHOST1", "SLASH_GHOSTDR1", "SLASH_GHOSTDR2", "SLASH_GHOSTMINES1",
        "SLASH_GHOSTMINES2", "SLASH_GHOSTSOLITAIRE1", "SLASH_GHOSTFREECELL1", "SLASH_GHOSTWORD1", "SLASH_GHOSTCRYPT1",
        "SLASH_GHOSTPINBALL1", "SLASH_GHOSTSUDOKU1",
        "SlashCmdList", "BINDING_HEADER_GHOST",
        "BINDING_NAME_GHOST_SCRATCHPAD", "BINDING_NAME_GHOST_PINNED", "GHOST_ToggleScratchpad", "GHOST_TogglePinned",
        "BINDING_NAME_GHOST_DEATHROLL", "GHOST_ToggleDeathroll", "BINDING_NAME_GHOST_TOGGLE", "GHOST_Toggle",
        "BINDING_CATEGORY_GHOST" },
    read_globals = wow_read_globals,
}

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

files["tests/"] = {
    std = "+busted",
}
