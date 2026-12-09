-- The reserve dialog, shared by a guild night's soft reserve and a group's: one box for each reserve allowed. A
-- shift-clicked item goes into the box with the focus, and an item id typed by hand works too. Saving an empty set
-- takes the reserves back. onSave(ids) returns true when the reserves were taken.

local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo
local UI = ns.UI

function UI.ReserveDialog(title, count, held, onSave)
    local WIDTH = 420
    local dlg = UI:Dialog(title, WIDTH, 200)
    local form = UI:Panel(dlg.body, "Shift-click an item · or its id", WIDTH - 28)
    form:SetPoint("TOPLEFT")
    local boxes = {}
    for i = 1, count do
        local box = UI:EditBox(nil, nil, 250)
        box.ghostTarget = true
        local id = held[i]
        if id then box:SetText((GetItemInfo and GetItemInfo(id)) or tostring(id)) end
        box.heldId = id
        box:SetScript("OnTextChanged", function(self, user)
            if user then self.ghostLink = nil end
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
