-- The reserve dialog, shared by a guild night's soft reserve and a group's: one box for each reserve allowed. A
-- shift-clicked item goes into the box with the focus, and an item id typed by hand works too. Saving an empty set
-- takes the reserves back. onSave(ids) returns true when the reserves were taken.

local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo
local UI = ns.UI

-- The arrow beside each box picks from a raid's known drops (Data/RaidLoot.lua and the guild's own Loot history):
-- the raid's bosses first, then that boss's items. Without a raid it asks for the raid first.
local function lootMenu(owner, raid, onPick)
    if not raid then
        local items = { { "Raid", nil, title = true } }
        for _, r in ipairs(ns.RAIDS or {}) do
            items[#items + 1] = { r.name, function() lootMenu(owner, r.name, onPick) end }
        end
        return UI:Menu(owner, items)
    end
    local items = { { raid, nil, title = true } }
    for _, entry in ipairs(ns.RaidLoot and ns.RaidLoot(raid) or {}) do
        local boss, list = entry[1], entry[2]
        items[#items + 1] = { boss .. " · " .. #list, function()
            local picks = { { boss, nil, title = true } }
            for _, it in ipairs(list) do
                local name = it.name or (ns.GetItemInfo and ns.GetItemInfo(it.id)) or ("Item " .. it.id)
                picks[#picks + 1] = { name .. (it.unconfirmed and " (unconfirmed)" or ""),
                    function() onPick(it.id, name) end }
            end
            UI:Menu(owner, picks)
        end }
    end
    if #items == 1 then items[#items + 1] = { "No drops known yet", nil, title = true } end
    UI:Menu(owner, items)
end

function UI.ReserveDialog(title, count, held, onSave, raid)
    local WIDTH = 420
    local dlg = UI:Dialog(title, WIDTH, 200)
    local form = UI:Panel(dlg.body, "Shift-click an item · its id · or pick from the list", WIDTH - 28)
    form:SetPoint("TOPLEFT")
    local boxes = {}
    for i = 1, count do
        local box = UI:EditBox(nil, nil, 250)
        box.ghostTarget = true
        local id = held[i]
        if id then box:SetText((GetItemInfo and GetItemInfo(id)) or (ns.RaidItemName and ns.RaidItemName(id))
            or tostring(id)) end
        box.heldId = id
        box:SetScript("OnTextChanged", function(self, user)
            if user then self.ghostLink = nil end
        end)
        local arrow = CreateFrame("Button", nil, box)
        arrow:SetSize(16, 16)
        arrow:SetPoint("LEFT", box, "RIGHT", 4, 0)
        local tex = arrow:CreateTexture(nil, "ARTWORK")
        tex:SetAllPoints()
        tex:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
        tex:SetRotation(-math.pi / 2)
        arrow:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
        arrow:SetScript("OnClick", function(self)
            lootMenu(self, raid, function(pickId, name)
                box:SetText(name)
                box.ghostLink = "item:" .. pickId
            end)
        end)
        boxes[i] = box
        form:AddRow("Reserve " .. i, box)
    end
    dlg:SetHeight(34 + form:GetHeight() + 56)
    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Save", function()
        local ids = {}
        for _, box in ipairs(boxes) do
            local text = strtrim(box:GetText() or "")
            local id = box.ghostLink and tonumber(box.ghostLink:match("item:(%d+)"))
                or tonumber(text:match("^(%d+)$")) or (text ~= "" and box.heldId) or nil
            if text ~= "" and not id then return UI:DialogError(dlg, "Shift-click the item into the box") end
            if id then ids[#ids + 1] = id end
        end
        if onSave(ids) then
            UI:CloseDialog()
        else
            UI:DialogError(dlg, "Reserves locked or not open")
        end
    end)
    return dlg
end
