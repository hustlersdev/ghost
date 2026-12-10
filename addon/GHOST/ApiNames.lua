-- ApiNames lists every game global GHOST reads, the same list as wow_read_globals in .luacheckrc (a spec keeps
-- the two equal). At login GHOST notes which of them this client lacks in GHOSTDB.apiCheck, and /ghost api prints
-- them, so a function Forever moved or removed shows up after one /reload instead of as an error on some page.

local ADDON, ns = ...

ns.API_NAMES = {
    "LibStub", "strtrim", "strsplit", "tinsert", "wipe", "time", "date", "geterrorhandler", "issecretvalue",
    "GetTime", "GetServerTime", "C_Timer", "C_DateAndTime", "CreateFrame", "UIParent", "Minimap", "GameTooltip",
    "UISpecialFrames", "DEFAULT_CHAT_FRAME", "CommunitiesFrame", "C_Club", "GameTooltip_Hide",
    "RaidNotice_AddMessage", "RaidWarningFrame", "ChatTypeInfo", "GetBindingKey", "GetBindingAction",
    "ClearOverrideBindings", "SetOverrideBindingClick", "InCombatLockdown", "hooksecurefunc", "MenuUtil",
    "UIDropDownMenu_Initialize", "UIDropDownMenu_CreateInfo", "UIDropDownMenu_AddButton", "ToggleDropDownMenu",
    "UnitPopup_OpenMenu", "GetNumGroupMembers", "UnitName", "CreateColor", "GetFileIDFromPath",
    "SetLargeGuildTabardTextures", "SetSmallGuildTabardTextures", "GetGuildTabardFiles", "GetItemQualityColor",
    "GetItemIcon", "RANDOM_ROLL_RESULT", "SetLootMethod", "GuildInvite", "LoggingCombat", "JoinTemporaryChannel",
    "GetChannelName", "ChatFrame_RemoveChannel", "LeaveChannelByName", "NUM_CHAT_WINDOWS", "WorldMapFrame", "C_Map",
    "IsInInstance", "STANDARD_TEXT_FONT", "ITEM_QUALITY_COLORS", "UnitGUID", "InviteUnit", "LeaveParty",
    "AcceptGroup", "StaticPopup_Hide", "HandleModifiedItemClick", "IsAltKeyDown", "IsControlKeyDown",
    "GetTargetTradeMoney", "GetPlayerTradeMoney", "ERR_TRADE_COMPLETE", "GetContainerNumSlots", "C_Container",
    "GetContainerItemInfo", "GetMoney", "GetNumGuildBankTabs", "GetGuildBankTabInfo", "GetGuildBankItemLink",
    "GetGuildBankItemInfo", "GetGuildBankMoney", "GetNumGuildBankTransactions", "GetGuildBankTransaction",
    "GetNumGuildBankMoneyTransactions", "GetGuildBankMoneyTransaction", "QueryGuildBankTab", "QueryGuildBankLog",
    "MAX_GUILDBANK_SLOTS_PER_TAB", "MAX_GUILDBANK_TABS", "GetCurrentGuildBankTab", "GetTradeSkillLine",
    "GetNumTradeSkills", "GetTradeSkillInfo", "GetTradeSkillItemLink", "GetCraftDisplaySkillLine", "GetNumCrafts",
    "GetCraftInfo", "GetCraftItemLink", "GetCraftRecipeLink", "C_TradeSkillUI", "GetSpellInfo",
    "ChatEdit_InsertLink", "GetCurrentKeyBoardFocus", "RandomRoll", "C_RandomRoll", "SendChatMessage", "IsInGroup",
    "GetItemCount", "UnitClass", "LOOT_ITEM", "LOOT_ITEM_SELF", "LOOT_ITEM_MULTIPLE", "LOOT_ITEM_SELF_MULTIPLE",
    "GetItemInfo", "GetLootMethod", "UnitIsUnit", "GetInstanceInfo", "GetRealZoneText", "CanEditMOTD",
    "CanEditGuildInfo", "GetGuildRosterMOTD", "GetGuildInfoText", "GuildSetMOTD", "SetGuildInfoText",
    "IsShiftKeyDown", "GetGuildLogoInfo", "IsInRaid", "GetRaidRosterInfo", "UnitIsGroupLeader", "PromoteToLeader",
    "GetTexCoordsForRole", "ReloadUI", "ChatFrame_SendTell", "C_PartyInfo", "CLASS_ICON_TCOORDS", "GetSpellTexture",
    "C_Spell", "UnitFactionGroup", "ToggleGuildFrame", "ToggleCommunitiesFrame", "PanelTemplates_TabResize",
    "PanelTemplates_SelectTab", "PanelTemplates_DeselectTab", "SetPortraitToTexture", "GetCursorPosition",
    "PlaySound", "SOUNDKIT", "ScrollUtil", "ScrollBoxConstants", "CreateScrollBoxListLinearView",
    "CreateDataProvider", "C_XMLUtil", "NORMAL_FONT_COLOR", "RAID_CLASS_COLORS", "LOCALIZED_CLASS_NAMES_MALE",
    "CLOSE", "C_EventUtils", "C_AddOns", "GetAddOnMetadata", "C_ChatInfo", "IsEncounterInProgress", "UnitFullName",
    "UnitLevel", "GetNormalizedRealmName", "GetRealmName", "GetInventoryItemLink", "GetAverageItemLevel",
    "GetDetailedItemLevelInfo", "C_Item", "GetProfessions", "GetProfessionInfo", "GetNumSkillLines",
    "GetSkillLineInfo", "IsInGuild", "GetGuildInfo", "GetNumGuildMembers", "GetGuildRosterInfo",
    "GetGuildRosterLastOnline", "GuildRoster", "C_GuildInfo", "GuildUninvite", "CanViewOfficerNote",
    "QueryGuildEventLog", "GetNumGuildEvents", "GetGuildEventInfo",
}
