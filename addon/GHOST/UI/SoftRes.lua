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

local PICK_MAX = 20

function UI.ReserveMatches(text, raid)
    local want = strtrim(text or ""):lower()
    if want == "" then return {} end
    local words = {}
    for w in want:gmatch("%S+") do words[#words + 1] = w end
    local found, seen = {}, {}
    for _, r in ipairs(ns.RAIDS or {}) do
        if not raid or r.name == raid then
            for _, entry in ipairs(ns.RaidLoot and ns.RaidLoot(r.name) or {}) do
                for _, it in ipairs(entry[2]) do
                    local name = (GetItemInfo and GetItemInfo(it.id)) or it.name
                    local lower = name and name:lower()
                    if lower == want then return { { id = it.id, name = name } } end
                    if lower and not seen[it.id] then
                        local all = true
                        for _, w in ipairs(words) do
                            if not lower:find(w, 1, true) then all = false end
                        end
                        if all then
                            seen[it.id] = true
                            found[#found + 1] = { id = it.id, name = name }
                        end
                    end
                end
            end
        end
    end
    table.sort(found, function(a, b) return a.name < b.name end)
    return found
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
                or tonumber(text:match("^(%d+)$"))
            if not id and text ~= "" then
                local had = box.heldId and ((GetItemInfo and GetItemInfo(box.heldId))
                    or (ns.RaidItemName and ns.RaidItemName(box.heldId)))
                if had and had == text then id = box.heldId end
            end
            if not id and text ~= "" then
                local found = UI.ReserveMatches(text, raid)
                if #found == 1 then
                    id = found[1].id
                    box:SetText(found[1].name)
                elseif #found > 1 then
                    local picks = { { #found .. " drops match", nil, title = true } }
                    for i = 1, math.min(#found, PICK_MAX) do
                        local f = found[i]
                        picks[#picks + 1] = { f.name, function()
                            box:SetText(f.name)
                            box.ghostLink = "item:" .. f.id
                            UI:DialogError(dlg, "")
                        end }
                    end
                    UI:Menu(box, picks)
                    return UI:DialogError(dlg, "Pick one of the drops matching " .. text)
                end
            end
            if text ~= "" and not id then return UI:DialogError(dlg, "No drop matches " .. text) end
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

function UI.GroupReserveState()
    local SR = ns.SoftRes
    if not SR or not (IsInGroup and IsInGroup()) then return nil end
    local s = SR.session
    local me = ns:PlayerKey()
    local mayHost = ns.Roll and ns.Roll:MayRun(me) or false
    if not s and not mayHost then return nil end
    return { session = s, mine = s ~= nil and s.host == me, mayHost = mayHost, me = me }
end

function UI.GroupReserveWaiting()
    local st = UI.GroupReserveState()
    local s = st and st.session
    return s ~= nil and not s.locked and not s.picks[st.me] and not s.forfeit[st.me]
end

function UI.GroupReserveBar(parent)
    local SR = function() return ns.SoftRes end
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(26)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    UI.Paint(bg, "bar")
    bar.title = UI:Text(bar, "GameFontNormal", "Group soft reserve")
    bar.title:SetPoint("LEFT", 8, 0)
    bar.state = UI:Text(bar, "GameFontHighlight")
    bar.state:SetPoint("LEFT", bar.title, "RIGHT", 14, 0)
    bar.host = UI:Text(bar, "GameFontHighlightSmall")
    bar.host:SetPoint("LEFT", bar.state, "RIGHT", 14, 0)
    bar.picked = UI:Text(bar, "GameFontDisableSmall")
    bar.picked:SetPoint("LEFT", bar.host, "RIGHT", 14, 0)
    bar.picked:SetWordWrap(false)

    bar.open = UI:Button(bar, "Open soft reserve", 120, function(self)
        local items = { { "Reserves each", nil, title = true } }
        for n = 1, 3 do items[#items + 1] = { tostring(n), function() SR():Open(n) end } end
        UI:Menu(self, items)
    end)
    bar.pick = UI:Button(bar, "Pick reserves", 100, function() SR():Slash("") end)
    bar.remind = UI:Button(bar, "Remind", 70, function() SR():Remind() end)
    bar.lock = UI:Button(bar, "Lock", 60, function()
        local s = SR().session
        if s then SR():Lock(not s.locked) end
    end)
    bar.close = UI:Button(bar, "End soft reserve", 120, function()
        UI:Confirm("End soft reserve", "End the group soft reserve for every player in the group?", "End",
            function() SR():Close() end)
    end)
    bar.take = UI:Button(bar, "Take over", 80, function() SR():Take() end)
    bar.order = { bar.take, bar.close, bar.lock, bar.remind, bar.pick, bar.open }

    function bar:Refresh()
        local st = UI.GroupReserveState()
        self:SetShown(st ~= nil)
        if not st then return false end
        local s = st.session
        self.open:SetShown(s == nil and st.mayHost)
        self.pick:SetShown(s ~= nil and not s.locked and not s.forfeit[st.me])
        self.remind:SetShown(st.mine and not s.locked)
        self.lock:SetShown(st.mine)
        if st.mine then self.lock:SetText(s.locked and "Unlock" or "Lock") end
        self.close:SetShown(st.mine)
        self.take:SetShown(s ~= nil and not st.mine and st.mayHost)
        local prev
        for _, b in ipairs(self.order) do
            b:ClearAllPoints()
            if b:IsShown() then
                if prev then b:SetPoint("RIGHT", prev, "LEFT", -6, 0) else b:SetPoint("RIGHT", -4, 0) end
                prev = b
            end
        end
        if not s then
            self.state:SetText(UI.Hex("dim") .. "Not open|r")
            self.host:SetText("")
            self.picked:SetText("")
        else
            self.state:SetText(s.locked and (UI.Hex("warn") .. "Locked|r") or "Open")
            self.host:SetText(UI.Hex("dim") .. "Run by|r " .. UI.ColoredName(s.host))
            local group = ns.Roll and ns.Roll:Group() or {}
            local total, picked = 0, 0
            for key in pairs(group) do
                total = total + 1
                if s.picks[key] then picked = picked + 1 end
            end
            self.picked:SetText(picked .. " of " .. total .. " picked")
        end
        if prev then self.picked:SetPoint("RIGHT", prev, "LEFT", -10, 0) end
        return true
    end

    local function update()
        if parent:IsVisible() then parent:Refresh() end
    end
    ns.RegisterCallback(bar, "SOFTRES_CHANGED", update)
    ns:On("GROUP_ROSTER_UPDATE", update)
    ns:On("GROUP_LEFT", update)
    return bar
end
