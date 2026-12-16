local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo
local UI = ns.UI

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
        items[#items + 1] = { boss .. " (" .. #list .. ")", function()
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

local function byName(text, raid)
    local want = text:lower()
    for _, r in ipairs(ns.RAIDS or {}) do
        if not raid or r.name == raid then
            for _, entry in ipairs(ns.RaidLoot and ns.RaidLoot(r.name) or {}) do
                for _, it in ipairs(entry[2]) do
                    local name = (GetItemInfo and GetItemInfo(it.id)) or it.name
                    if name and name:lower() == want then return it.id end
                end
            end
        end
    end
    return nil
end

function UI.ReserveDialog(title, count, held, onSave, raid)
    local FIELD = 250
    local dlg = UI:Dialog(title, 360, 200)
    local form = UI:Panel(dlg.body, "Reserves", 300)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(FIELD)
    local boxes = {}
    for i = 1, count do
        local box = UI:EditBox(nil, nil, FIELD)
        box.ghostTarget = true
        if box.SetTextInsets then box:SetTextInsets(6, 22, 0, 0) end
        local id = held[i]
        if id then box:SetText((GetItemInfo and GetItemInfo(id)) or (ns.RaidItemName and ns.RaidItemName(id))
            or tostring(id)) end
        box.heldId = id
        UI.Hint(box, "Shift-click an item or type its name")
        box.hint:SetPoint("RIGHT", -22, 0)
        box:SetScript("OnTextChanged", function(self, user)
            if user then self.ghostLink = nil end
        end)
        local arrow = CreateFrame("Button", nil, box)
        arrow:SetSize(16, 16)
        arrow:SetPoint("RIGHT", box, "RIGHT", -3, 0)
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
    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Save", function()
        local ids = {}
        for _, box in ipairs(boxes) do
            local text = strtrim(box:GetText() or "")
            local id = box.ghostLink and tonumber(box.ghostLink:match("item:(%d+)"))
                or tonumber(text:match("^(%d+)$")) or (text ~= "" and byName(text, raid))
                or (text ~= "" and box.heldId) or nil
            if text ~= "" and not id then return UI:DialogError(dlg, "No such drop: " .. text) end
            if id then ids[#ids + 1] = id end
        end
        if onSave(ids) then
            UI:CloseDialog()
        else
            UI:DialogError(dlg, "Reserves locked or not open")
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    UI:FitDialog(dlg, form)
    return dlg
end
