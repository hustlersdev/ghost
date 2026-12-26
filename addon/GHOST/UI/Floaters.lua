local ADDON, ns = ...
local UI = ns.UI

local floaters = {}
UI.floaters = floaters
local byId = {}
local SNAP = 14

local LOCKED = "Interface\\Buttons\\LockButton-Locked-Up"
local UNLOCKED = "Interface\\Buttons\\LockButton-Unlocked-Up"
local RESET = "Interface\\Buttons\\UI-RefreshButton"
local LINK = "Interface\\AddOns\\GHOST\\Media\\Link"
local ICON = 14

local function spot(f, n)
    local col, row = n % 4, math.floor(n / 4) % 3
    f:SetPoint("CENTER", UIParent, "CENTER", (col - 1.5) * 230, 160 - row * 150)
end

local function iconButton(f, texture, tip, onClick)
    local b = UI:IconButton(f, texture, ICON, nil, onClick)
    b.tip = tip
    b:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText(self.tip)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = deepCopy(x) end
    return out
end

local function widgetSpots(floats)
    local out = {}
    for id, saved in pairs(floats or {}) do
        if id:find("^w_") then out[id] = deepCopy(saved) end
    end
    return out
end

local function hasWidgets(from)
    return from and from.widgets and from.widgets.on and next(from.widgets.on) ~= nil
end

local function copyLayout(from, to)
    to.widgets = deepCopy(from.widgets)
    to.floatLook = deepCopy(from.floatLook)
    to.floats = to.floats or {}
    for id in pairs(widgetSpots(to.floats)) do to.floats[id] = nil end
    for id, saved in pairs(widgetSpots(from.floats)) do to.floats[id] = saved end
end

function UI.WidgetLayout()
    ns.char = ns.char or {}
    if ns.char.ownWidgets or not ns.db then return ns.char end
    ns.db.layout = ns.db.layout or {}
    local shared = ns.db.layout
    if not shared.seeded and hasWidgets(ns.char) then
        copyLayout(ns.char, shared)
        shared.seeded = true
    end
    return shared
end

local function store(id)
    local at = id:find("^w_") and UI.WidgetLayout() or ns.char
    at.floats = at.floats or {}
    return at.floats
end

function UI.FloatLook()
    local at = UI.WidgetLayout()
    at.floatLook = at.floatLook or deepCopy(ns.char.floatLook) or { bg = 0.6, combat = "show", shown = true }
    return at.floatLook
end

local function fontHeight(fs, least, pad)
    local _, size = fs:GetFont()
    return math.max(least, math.ceil((size or 0) + pad))
end
UI._fontHeight = fontHeight

local function rect(f)
    local l, b, w, h = f:GetRect()
    if not l then return nil end
    local s = f:GetEffectiveScale()
    return l * s, b * s, (l + w) * s, (b + h) * s
end

local function partnerOf(f)
    local snap = f.saved.snap
    return snap and byId[snap.to] or nil
end

local function rootOf(f)
    local seen = {}
    while partnerOf(f) and not seen[f] do
        seen[f] = true
        f = partnerOf(f)
    end
    return f
end

local function groupOf(f)
    local root, out = rootOf(f), {}
    for _, o in ipairs(floaters) do
        if o.snaps and rootOf(o) == root then out[#out + 1] = o end
    end
    return out, root
end

local function inGroup(group, f)
    for _, m in ipairs(group) do
        if m == f then return true end
    end
    return false
end

local function corner(l, b, r, t, point)
    local x = point:find("RIGHT") and r or l
    local y = point:find("BOTTOM") and b or t
    return x, y
end

local function pinAbsolute(f)
    local left, top = f:GetLeft(), f:GetTop()
    if not left then return end
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
end

local function remember(f)
    local left, top = f:GetLeft(), f:GetTop()
    if not left then return end
    f.saved.point, f.saved.rel, f.saved.x, f.saved.y = "TOPLEFT", "BOTTOMLEFT", left, top
end

local function rememberAll()
    for _, f in ipairs(floaters) do remember(f) end
end

local function placeAbsolute(f)
    f:ClearAllPoints()
    if f.saved.point then
        f:SetPoint(f.saved.point, UIParent, f.saved.rel or f.saved.point, f.saved.x or 0, f.saved.y or 0)
        return true
    end
    return false
end

local function attach(f, partner, point, rel)
    local fl, fb, fr, ft = rect(f)
    local pl, pb, pr, pt = rect(partner)
    if not (fl and pl) then return false end
    local fx, fy = corner(fl, fb, fr, ft, point)
    local px, py = corner(pl, pb, pr, pt, rel)
    local s = f:GetEffectiveScale()
    f.saved.snap = { to = partner.id, point = point, rel = rel,
        x = math.floor((fx - px) / s + 0.5), y = math.floor((fy - py) / s + 0.5) }
    f:ClearAllPoints()
    f:SetPoint(point, partner, rel, f.saved.snap.x, f.saved.snap.y)
    return true
end

local function relink()
    for _, f in ipairs(floaters) do
        local snap, partner = f.saved.snap, partnerOf(f)
        if partner and rootOf(partner) ~= f then
            f:ClearAllPoints()
            f:SetPoint(snap.point, partner, snap.rel, snap.x or 0, snap.y or 0)
        end
    end
end

local function snapped(f)
    return f.snaps and #groupOf(f) > 1
end

local function showLinks()
    for _, o in ipairs(floaters) do
        if o.unsnap then o.unsnap:SetShown(not o.saved.locked and snapped(o)) end
    end
end

local function detach(f)
    local partner = partnerOf(f)
    for _, o in ipairs(floaters) do
        if o ~= f and partnerOf(o) == f then
            pinAbsolute(o)
            o.saved.snap = nil
            if partner then
                attach(o, partner, "TOPLEFT", "TOPLEFT")
            else
                partner = o
            end
        end
    end
    pinAbsolute(f)
    f.saved.snap = nil
    rememberAll()
    showLinks()
end

local function scaleOf(f) return f:GetScale() or 1 end

local function setGroupScale(f, scale)
    local group, root = groupOf(f)
    local left, top = root:GetLeft(), root:GetTop()
    local old = scaleOf(root)
    for _, m in ipairs(group) do
        m:SetScale(scale)
        m.saved.scale = scale ~= 1 and scale or nil
    end
    if left and top then
        root:ClearAllPoints()
        root:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / scale, top * old / scale)
    end
end

local function near(a, b) return math.abs(a - b) < SNAP end

local function align(a1, a2, b1, b2)
    if near(a1, b1) then return b1 - a1 end
    if near(a2, b2) then return b2 - a2 end
    return 0
end

local function findSnap(group, only, reach)
    local best
    reach = reach or SNAP
    for _, m in ipairs(group) do
        local ml, mb, mr, mt = rect(m)
        for _, o in ipairs(floaters) do
            if ml and o.snaps and o:IsShown() and not inGroup(group, o) and (not only or o == only) then
                local ol, ob, or_, ot = rect(o)
                local overY = math.min(mt, ot) - math.max(mb, ob)
                local overX = math.min(mr, or_) - math.max(ml, ol)
                local tries = {}
                if overY > -SNAP then
                    tries[#tries + 1] = { math.abs(ml - or_), or_ - ml, align(mt, mb, ot, ob), "TOPLEFT", "TOPRIGHT" }
                    tries[#tries + 1] = { math.abs(mr - ol), ol - mr, align(mt, mb, ot, ob), "TOPRIGHT", "TOPLEFT" }
                end
                if overX > -SNAP then
                    tries[#tries + 1] = { math.abs(mt - ob), align(ml, mr, ol, or_), ob - mt, "TOPLEFT", "BOTTOMLEFT" }
                    tries[#tries + 1] = { math.abs(mb - ot), align(ml, mr, ol, or_), ot - mb, "BOTTOMLEFT", "TOPLEFT" }
                end
                for _, t in ipairs(tries) do
                    if t[1] < reach and (not best or t[1] < best.d) then
                        best = { d = t[1], dx = t[2], dy = t[3], point = t[4], rel = t[5], m = m, o = o }
                    end
                end
            end
        end
    end
    return best
end

local function moveGroup(root, dx, dy)
    local left, top = root:GetLeft(), root:GetTop()
    if not left then return end
    local s = root:GetEffectiveScale()
    root:ClearAllPoints()
    root:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left + dx / s, top + dy / s)
end

local function snapGroup(f)
    local group, root = groupOf(f)
    local hit = findSnap(group)
    if hit and math.abs(scaleOf(hit.o) - scaleOf(root)) > 0.001 then
        setGroupScale(root, scaleOf(hit.o))
        hit = findSnap(group, hit.o, SNAP * 6)
    end
    if hit then
        moveGroup(root, hit.dx, hit.dy)
        attach(root, hit.o, hit.point, hit.rel)
    end
    rememberAll()
    showLinks()
end
UI._snapGroup = snapGroup
UI._groupOf = groupOf

local fighting = false
local function inCombat()
    return fighting or (InCombatLockdown and InCombatLockdown()) or false
end

local function showControls(f, on)
    local alpha = on and 1 or 0
    f.outline:SetAlpha(alpha)
    for _, b in ipairs({ f.lock, f.close, f.reset or f.lock, f.unsnap or f.lock, f.grip or f.lock }) do
        b:SetAlpha(alpha)
    end
    for _, e in pairs(f.edges or {}) do e:SetAlpha(alpha) end
end

local function applyLock(f)
    local locked = f.saved.locked and true or false
    f.outline:SetShown(not locked)
    if f.grip then
        f.grip:SetShown(not locked)
        f.reset:SetShown(not locked)
    end
    for _, e in pairs(f.edges or {}) do e:SetShown(not locked) end
    if f.unsnap then f.unsnap:SetShown(not locked and snapped(f)) end
    if f.titleBar then
        if f.titleBar.SetMouseClickEnabled then
            f.titleBar:SetMouseClickEnabled(not locked)
        else
            f.titleBar:EnableMouse(not locked)
        end
    end
    f.lock:SetNormalTexture(locked and LOCKED or UNLOCKED)
    f.lock.tip = locked and "Unlock" or "Lock"
    f:SetMovable(not locked)
    showControls(f, f:IsMouseOver())
    if f.SetMouseClickEnabled then
        f:SetMouseClickEnabled(not locked)
        f:SetMouseMotionEnabled(true)
    else
        f:EnableMouse(not locked)
    end
end

local function applyLook(f)
    local look = UI.FloatLook()
    local alpha = (f.opacity or look.bg or 0.6)
    UI.Paint(f.bg, "bg", alpha)
    for _, t in ipairs(f.border) do t:SetColorTexture(0, 0, 0, alpha) end
    local gold = UI.Palette().gold
    for _, t in ipairs(f.lines) do t:SetColorTexture(gold[1], gold[2], gold[3], 0.6) end
    local shown = look.shown and f.wanted and not (f.empty and look.locked)
    if shown and inCombat() then
        if look.combat == "hide" then shown = false end
        f:SetAlpha(look.combat == "fade" and 0.35 or 1)
    else
        f:SetAlpha(1)
    end
    f:SetShown(shown and true or false)
end

local function fitHead(f)
    f.headH = fontHeight(f.title, 20, 6)
    f.body:SetPoint("TOPLEFT", 4, -f.headH)
    if f.titleBar then f.titleBar:SetHeight(f.headH) end
end

local function frameLines(f, layer)
    local out = {}
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
        local t = f:CreateTexture(nil, layer)
        t:SetPoint(side[1])
        t:SetPoint(side[2])
        if side[3] then t:SetHeight(1) else t:SetWidth(1) end
        out[#out + 1] = t
    end
    return out
end

function UI:Floater(id, title, width, height, onClose)
    local f = CreateFrame("Frame", "GHOSTFloat_" .. id:gsub("[^%w]", ""), UIParent)
    f.id, f.wanted, f.onClose = id, false, onClose
    f.saved = store(id)[id] or {}
    store(id)[id] = f.saved
    if UI.FloatLook().locked then f.saved.locked = true end
    f.baseW = width
    f:SetSize(f.saved.w or width, f.saved.h or height)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if self.saved.locked then return end
        local mover = self
        if self.snaps then
            if IsShiftKeyDown and IsShiftKeyDown() then
                detach(self)
            else
                mover = rootOf(self)
            end
        end
        self.mover = mover
        mover:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        local mover = self.mover or self
        self.mover = nil
        mover:StopMovingOrSizing()
        if self.snaps then
            snapGroup(mover)
        else
            local point, _, rel, x, y = mover:GetPoint(1)
            mover.saved.point, mover.saved.rel, mover.saved.x, mover.saved.y = point, rel, x, y
        end
    end)
    if not placeAbsolute(f) then spot(f, #floaters) end
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.outline = CreateFrame("Frame", nil, f)
    f.outline:SetAllPoints()
    f.lines = frameLines(f.outline, "BORDER")
    f.border = frameLines(f, "BORDER")
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetSize(20, 20)
    f.close:SetPoint("TOPRIGHT", 2, 2)
    f.close:SetScript("OnClick", function()
        f.wanted = false
        if f.snaps then detach(f) end
        f:Hide()
        if f.onClose then f.onClose() end
    end)
    f.lock = iconButton(f, UNLOCKED, "Lock", function()
        f.saved.locked = not f.saved.locked
        if not f.saved.locked then UI.FloatLook().locked = false end
        applyLock(f)
        UI:RefreshFloaters()
    end)
    f.lock:SetPoint("RIGHT", f.close, "LEFT", 0, 0)
    f.title = UI:Text(f, "GameFontNormalSmall", title)
    f.title:SetPoint("TOPLEFT", 6, -4)
    f.title:SetPoint("RIGHT", f.lock, "LEFT", -38, 0)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)
    f.body = CreateFrame("Frame", nil, f)
    f.body:SetPoint("TOPLEFT", 4, -20)
    f.body:SetPoint("BOTTOMRIGHT", -4, 4)
    fitHead(f)
    f.watch = CreateFrame("Frame", nil, f)
    f.watch:Hide()
    f.watch:SetScript("OnUpdate", function(self)
        if f:IsMouseOver() then return end
        self:Hide()
        showControls(f, false)
    end)
    function f:Hover()
        showControls(self, true)
        self.watch:Show()
    end
    for _, w in ipairs({ f, f.lock, f.close }) do
        w:HookScript("OnEnter", function() f:Hover() end)
    end
    local function grip(onDown, onUp, onReset)
        local g = CreateFrame("Button", nil, f)
        g:SetSize(16, 16)
        g:SetPoint("BOTTOMRIGHT", -1, 1)
        g:SetFrameLevel(f:GetFrameLevel() + 10)
        g:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
        g:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
        g:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
        g:SetScript("OnMouseDown", function()
            if not f.saved.locked then onDown() end
        end)
        g:SetScript("OnMouseUp", function()
            onUp()
            if f.snaps then return rememberAll() end
            local point, _, rel, x, y = f:GetPoint(1)
            f.saved.point, f.saved.rel, f.saved.x, f.saved.y = point, rel, x, y
        end)
        f.grip = g
        f.reset = iconButton(f, RESET, "Reset size", onReset)
        f.reset:SetPoint("RIGHT", f.lock, "LEFT", -2, 0)
        f.reset:HookScript("OnEnter", function() f:Hover() end)
        if f.unsnap then
            f.unsnap:ClearAllPoints()
            f.unsnap:SetPoint("RIGHT", f.reset, "LEFT", -2, 0)
        end
        applyLock(f)
    end

    function f:EnableResize(minW, minH, maxW, maxH)
        if self.grip then return end
        self:SetResizable(true)
        if self.SetResizeBounds then
            self:SetResizeBounds(minW, minH, maxW, maxH)
        elseif self.SetMinResize then
            self:SetMinResize(minW, minH)
            if self.SetMaxResize then self:SetMaxResize(maxW, maxH) end
        end
        grip(function() self:StartSizing("BOTTOMRIGHT") end, function()
            self:StopMovingOrSizing()
            self.saved.w, self.saved.h = math.floor(self:GetWidth() + 0.5), math.floor(self:GetHeight() + 0.5)
        end, function()
            self.saved.w, self.saved.h = nil, nil
            self:SetSize(width, height)
        end)
    end

    function f:EnableScale(minScale, maxScale, edges)
        if self.grip then return end
        self.snaps = true
        self.unsnap = iconButton(self, LINK, "Unsnap from the group", function() detach(self) end)
        self.unsnap:SetPoint("RIGHT", self.lock, "LEFT", -2, 0)
        self.unsnap:Hide()
        local bar = CreateFrame("Frame", nil, self)
        bar:SetPoint("TOPLEFT")
        bar:SetPoint("RIGHT", self.lock, "LEFT", -40, 0)
        bar:SetHeight(self.headH)
        bar:RegisterForDrag("LeftButton")
        bar:SetScript("OnDragStart", function() self:GetScript("OnDragStart")(self) end)
        bar:SetScript("OnDragStop", function() self:GetScript("OnDragStop")(self) end)
        bar:SetScript("OnEnter", function(b)
            self:Hover()
            if self.saved.locked or not snapped(self) then return end
            ns.TipOwner(b)
            GameTooltip:SetText("Drag to move the group")
            GameTooltip:AddLine("Shift-drag to move this one alone", 1, 1, 1)
            GameTooltip:Show()
        end)
        bar:SetScript("OnLeave", GameTooltip_Hide)
        self.titleBar = bar
        local startX, startScale, startW
        grip(function()
            startX = GetCursorPosition()
            startScale, startW = self:GetScale(), self:GetWidth()
            self:SetScript("OnUpdate", function()
                local x = GetCursorPosition()
                local ui = UIParent:GetEffectiveScale()
                local grown = (startW * startScale + (x - startX) / ui) / (startW * startScale)
                setGroupScale(self, math.max(minScale, math.min(maxScale, startScale * grown)))
            end)
        end, function()
            self:SetScript("OnUpdate", nil)
        end, function()
            setGroupScale(self, 1)
            self.saved.w, self.saved.h = nil, nil
            self:SetWidth(width)
            if self.onResize then self.onResize() end
            rememberAll()
        end)
        if self.saved.scale then self:SetScale(self.saved.scale) end
        if edges then self:EnableEdges(edges) end
    end

    function f:EnableEdges(b)
        self.edges = {}
        for _, axis in ipairs({ "x", "y" }) do
            local e = CreateFrame("Button", nil, self)
            e:SetFrameLevel(self:GetFrameLevel() + 9)
            if axis == "x" then
                e:SetWidth(8)
                e:SetPoint("TOPRIGHT", 0, -20)
                e:SetPoint("BOTTOMRIGHT", 0, 18)
            else
                e:SetHeight(8)
                e:SetPoint("BOTTOMLEFT", 0, 0)
                e:SetPoint("BOTTOMRIGHT", -18, 0)
            end
            local lit = UI.GripDots(e, axis == "x" and "x" or "y")
            e:SetScript("OnEnter", function(btn)
                lit(true)
                ns.TipOwner(btn)
                GameTooltip:SetText(axis == "x" and "Drag for more width" or "Drag for more height")
                GameTooltip:Show()
            end)
            e:SetScript("OnLeave", function()
                lit(false)
                GameTooltip_Hide()
            end)
            e:SetScript("OnMouseDown", function()
                if self.saved.locked then return end
                local cx, cy = GetCursorPosition()
                local w, h = self:GetWidth(), self:GetHeight()
                e:SetScript("OnUpdate", function()
                    local x, y = GetCursorPosition()
                    local s = self:GetEffectiveScale()
                    if axis == "x" then
                        local nw = math.max(b.minW, math.min(b.maxW, w + (x - cx) / s))
                        self.saved.w = math.floor(nw + 0.5)
                        self:SetWidth(self.saved.w)
                    else
                        local nh = math.max(b.minH, math.min(b.maxH, h + (cy - y) / s))
                        self.saved.h = math.floor(nh + 0.5)
                    end
                    if self.onResize then self.onResize() end
                end)
            end)
            e:SetScript("OnMouseUp", function()
                e:SetScript("OnUpdate", nil)
                rememberAll()
            end)
            self.edges[axis] = e
        end
        applyLock(self)
    end

    function f:Want(on)
        if not on and self.wanted and self.snaps then detach(self) end
        self.wanted = on and true or false
        applyLook(self)
        applyLock(self)
    end
    floaters[#floaters + 1] = f
    byId[id] = f
    relink()
    applyLock(f)
    showLinks()
    UI:ApplyFonts(f)
    fitHead(f)
    f:Hide()
    return f
end

function UI:LockFloaters(locked)
    UI.FloatLook().locked = locked and true or false
    for _, f in ipairs(floaters) do
        f.saved.locked = locked and true or false
        applyLock(f)
        applyLook(f)
    end
end

function UI:FloatersLocked()
    return UI.FloatLook().locked == true
end

function UI:ResetFloaters()
    for i, f in ipairs(floaters) do
        f.saved.snap = nil
        f.saved.point, f.saved.rel, f.saved.x, f.saved.y = nil, nil, nil, nil
        f:ClearAllPoints()
        spot(f, i - 1)
    end
    showLinks()
end

function UI:RefreshFloaters()
    for _, f in ipairs(floaters) do applyLook(f) end
    if not fighting and UI.RefreshScreenWidgets then UI.RefreshScreenWidgets() end
end

function UI:SetFloaterEmpty(f, empty)
    if f.empty == empty then return end
    f.empty = empty
    applyLook(f)
end

function UI:UseOwnLayout(on)
    if (ns.char.ownWidgets == true) == (on == true) then return end
    local shared = UI.WidgetLayout()
    if on and not hasWidgets(ns.char) then copyLayout(shared, ns.char) end
    ns.char.ownWidgets = on and true or nil
    for i, f in ipairs(floaters) do
        if f.snaps then
            local at = store(f.id)
            at[f.id] = at[f.id] or {}
            f.saved = at[f.id]
            f.wanted = false
            f:SetScale(f.saved.scale or 1)
            f:SetSize(f.saved.w or f.baseW, f.saved.h or f:GetHeight())
            if not placeAbsolute(f) then spot(f, i - 1) end
        end
        if UI.FloatLook().locked then f.saved.locked = true end
    end
    relink()
    for _, f in ipairs(floaters) do
        applyLock(f)
        applyLook(f)
    end
    showLinks()
end

local fontOwner = {}
ns.RegisterCallback(fontOwner, "LOOK_CHANGED", function()
    for _, f in ipairs(floaters) do
        UI:ApplyFonts(f)
        fitHead(f)
        applyLook(f)
    end
end)

function UI:ToggleFloaters()
    local look = UI.FloatLook()
    look.shown = not look.shown
    UI:RefreshFloaters()
end

ns:On("PLAYER_REGEN_DISABLED", function()
    fighting = true
    UI:RefreshFloaters()
end)
ns:On("PLAYER_REGEN_ENABLED", function()
    fighting = false
    UI:RefreshFloaters()
end)
