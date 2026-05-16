-------------------------------------------------------------------------------
-- AHAutoBuyer v8.1 (TBC Anniversary)
--
-- Custom dropdown — no UIDropDownMenuTemplate dependency.
-- A button opens a popup list panel with saved searches.
-- Searches are auto-saved on every SEARCH click.
--
-- GetAuctionItemInfo confirmed field order:
--   1=name 2=tex 3=count 4=qual 5=canUse 6=level
--   7=levelColHeader 8=minBid 9=minIncrement 10=buyoutPrice
--   11=bidAmount 12=highBidder 13=owner
-------------------------------------------------------------------------------

AHAutoBuyerDB = AHAutoBuyerDB or
    { itemName="", maxPrice=0, saves={}, winX=nil, winY=nil }

local VERSION     = "8.1"
local pending     = nil
local pollTimer   = nil
local pollTimeout = 0

local mainFrame, statusLabel, nameBox, priceBox, searchBtn
local dropBtn, listPanel  -- custom dropdown parts

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function PRINT(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ccff[AH AutoBuyer]|r " .. msg)
end

local function ParsePrice(str)
    if not str or str == "" then return 0 end
    local g = tonumber(str:match("(%d+)g")) or 0
    local s = tonumber(str:match("(%d+)s")) or 0
    local c = tonumber(str:match("(%d+)c")) or 0
    if g == 0 and s == 0 and c == 0 then
        local n = tonumber(str); if n then g = n end
    end
    return g * 10000 + s * 100 + c
end

local function FmtPrice(copper)
    if not copper or copper == 0 then return "0c" end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local t = {}
    if g > 0 then t[#t+1] = g .. "g" end
    if s > 0 then t[#t+1] = s .. "s" end
    if c > 0 then t[#t+1] = c .. "c" end
    return table.concat(t, " ")
end

local function SetStatus(text)
    if statusLabel then statusLabel:SetText(text) end
end

-------------------------------------------------------------------------------
-- Custom dropdown list
-------------------------------------------------------------------------------
local ROW_H     = 22
local LIST_W    = 270
local MAX_ROWS  = 8
local rowFrames = {}

local function HideList()
    if listPanel then listPanel:Hide() end
end

local function RefreshList()
    if not listPanel then return end
    local saves = AHAutoBuyerDB.saves
    local n     = #saves

    -- Resize panel
    local h = math.max(n, 1) * ROW_H + 4
    listPanel:SetHeight(h)

    -- Hide all rows first
    for _, r in ipairs(rowFrames) do r:Hide() end

    if n == 0 then
        -- Show placeholder
        if not listPanel.empty then
            local t = listPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            t:SetPoint("CENTER", listPanel, "CENTER", 0, 0)
            t:SetText("|cff888888No saved searches yet|r")
            listPanel.empty = t
        end
        listPanel.empty:Show()
        return
    end

    if listPanel.empty then listPanel.empty:Hide() end

    for i, s in ipairs(saves) do
        local row = rowFrames[i]
        if not row then
            -- Create row
            row = CreateFrame("Frame", nil, listPanel)
            row:SetHeight(ROW_H)
            row:SetPoint("TOPLEFT",  listPanel, "TOPLEFT",  2, -2 - (i-1)*ROW_H)
            row:SetPoint("TOPRIGHT", listPanel, "TOPRIGHT", -2, -2 - (i-1)*ROW_H)

            -- Hover highlight
            local hl = row:CreateTexture(nil, "BACKGROUND")
            hl:SetAllPoints(); hl:SetColorTexture(0.3, 0.25, 0.05, 0); row.hl = hl
            row:EnableMouse(true)
            row:SetScript("OnEnter", function() hl:SetColorTexture(0.3,0.25,0.05,1) end)
            row:SetScript("OnLeave", function() hl:SetColorTexture(0.3,0.25,0.05,0) end)

            -- Label
            local lbl = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            lbl:SetPoint("LEFT",  row, "LEFT",  6, 0)
            lbl:SetPoint("RIGHT", row, "RIGHT", -26, 0)
            lbl:SetJustifyH("LEFT")
            lbl:SetWordWrap(false)
            row.lbl = lbl

            -- Delete X button
            local del = CreateFrame("Button", nil, row)
            del:SetSize(18, 18)
            del:SetPoint("RIGHT", row, "RIGHT", -2, 0)
            local dt = del:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            dt:SetAllPoints(); dt:SetJustifyH("CENTER")
            dt:SetText("|cffff4444x|r")
            del.lbl = dt
            row.del = del

            rowFrames[i] = row
        end

        -- Position (in case list grew)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT",  listPanel, "TOPLEFT",  2, -2 - (i-1)*ROW_H)
        row:SetPoint("TOPRIGHT", listPanel, "TOPRIGHT", -2, -2 - (i-1)*ROW_H)

        -- Fill data
        local idx = i  -- capture
        row.lbl:SetText(s.name .. "  |cff888888" .. FmtPrice(s.price) .. "|r")

        row:SetScript("OnMouseDown", function(self, btn)
            if btn == "LeftButton" then
                -- Load this search
                AHAutoBuyerDB.itemName = s.name
                AHAutoBuyerDB.maxPrice = s.price
                if nameBox  then nameBox:SetText(s.name)              end
                if priceBox then priceBox:SetText(FmtPrice(s.price))  end
                if dropBtn  then dropBtn:SetText(s.name .. " ▲")      end
                HideList()
            end
        end)

        row.del:SetScript("OnClick", function()
            table.remove(AHAutoBuyerDB.saves, idx)
            RefreshList()
        end)

        row:Show()
    end

    -- Reposition any extra rows that were created for longer lists
    for i = n+1, #rowFrames do
        rowFrames[i]:Hide()
    end
end

local function ToggleList()
    if not listPanel then return end
    if listPanel:IsShown() then
        HideList()
    else
        RefreshList()
        listPanel:Show()
        listPanel:SetFrameLevel(mainFrame:GetFrameLevel() + 50)
    end
end

-------------------------------------------------------------------------------
-- Auto-save on search
-------------------------------------------------------------------------------
local function AutoSave()
    local name  = AHAutoBuyerDB.itemName
    local price = AHAutoBuyerDB.maxPrice
    if not name or name == "" or not price or price == 0 then return end
    local saves = AHAutoBuyerDB.saves
    for _, s in ipairs(saves) do
        if s.name:lower() == name:lower() then
            s.price = price
            return
        end
    end
    table.insert(saves, { name=name, price=price })
end

-------------------------------------------------------------------------------
-- Scan control
-------------------------------------------------------------------------------
local function StopPolling()
    if pollTimer then
        if type(pollTimer) == "table" and pollTimer.Cancel then
            pollTimer:Cancel()
        end
        pollTimer = nil
    end
end

local function ResetSearch()
    pending     = nil
    pollTimeout = 0
    StopPolling()
    if searchBtn then searchBtn:SetText("SEARCH") end
end

local function ReadResults(total, count)
    local target       = AHAutoBuyerDB.itemName:lower()
    local maxPrice     = AHAutoBuyerDB.maxPrice
    local cheapestOver = nil
    local found        = false

    for i = 1, count do
        local name, _, stackCount, _, _, _, _,
              minBid, _, buyoutPrice =
                GetAuctionItemInfo("list", i)
        stackCount = stackCount or 1

        if name and name:lower() == target then
            local price = (buyoutPrice and buyoutPrice > 0)
                          and buyoutPrice or minBid
            if price and price > 0 then
                local perItem = math.floor(price / stackCount)
                local isBid   = not (buyoutPrice and buyoutPrice > 0)
                if perItem <= maxPrice then
                    pending = { index=i, price=price,
                                count=stackCount, isBid=isBid }
                    local kind = isBid and "BID" or "BUY"
                    SetStatus(string.format(
                        "|cff00ff00Found x%d for %s (%s/ea) — click %s|r",
                        stackCount, FmtPrice(price), FmtPrice(perItem), kind))
                    if searchBtn then
                        searchBtn:SetText("|cff00ff00" .. kind .. "|r")
                    end
                    PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
                    found = true
                    break
                else
                    if not cheapestOver or perItem < cheapestOver then
                        cheapestOver = perItem
                    end
                end
            end
        end
    end

    if not found then
        if cheapestOver then
            SetStatus(string.format(
                "|cffffff00Found — cheapest %s/ea, need <= %s/ea|r",
                FmtPrice(cheapestOver), FmtPrice(maxPrice)))
        else
            SetStatus("|cffff4444Not found on AH.|r")
        end
        if searchBtn then searchBtn:SetText("SEARCH") end
    end
end

local function StartPolling()
    StopPolling()
    pollTimeout = 0

    local function Poll()
        pollTimeout = pollTimeout + 0.2
        local total, count = GetNumAuctionItems("list")
        if total and total > 0 then
            ReadResults(total, count)
            return
        end
        if pollTimeout >= 10 then
            if searchBtn then searchBtn:SetText("SEARCH") end
            SetStatus("|cffff4444Search timed out — try again.|r")
            return
        end
        pollTimer = C_Timer.After(0.2, Poll)
    end

    pollTimer = C_Timer.After(0.2, Poll)
end

local function DoSearch()
    local name  = AHAutoBuyerDB.itemName
    local price = AHAutoBuyerDB.maxPrice
    if not name or name == "" then
        SetStatus("|cffff4444Enter an item name.|r"); return
    end
    if not price or price == 0 then
        SetStatus("|cffff4444Enter a max price.|r"); return
    end
    if not AuctionFrame or not AuctionFrame:IsShown() then
        SetStatus("|cffff4444Open the Auction House first.|r"); return
    end

    HideList()
    ResetSearch()
    AutoSave()
    if searchBtn then searchBtn:SetText("...") end
    SetStatus("|cffaaaaaa● Searching for: " .. name .. "...|r")

    if BrowseName then BrowseName:SetText(name) end
    if AuctionFrameTab1 then AuctionFrameTab1:Click() end

    C_Timer.After(0.1, function()
        if AuctionFrameBrowse_Search then AuctionFrameBrowse_Search() end
        StartPolling()
    end)
end

-------------------------------------------------------------------------------
-- Build UI
-------------------------------------------------------------------------------
local uiBuilt = false
local function BuildUI()
    if uiBuilt then return end
    uiBuilt = true

    local f = CreateFrame("Frame", "AHAutoBuyerFrame", UIParent)
    f:SetSize(300, 178)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(200)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local _, _, _, x, y = f:GetPoint()
        AHAutoBuyerDB.winX = x
        AHAutoBuyerDB.winY = y
    end)
    -- Close list when clicking elsewhere
    f:SetScript("OnMouseDown", function() HideList() end)
    mainFrame = f

    local bd = f:CreateTexture(nil, "BACKGROUND")
    bd:SetAllPoints(); bd:SetColorTexture(0.8, 0.6, 0.0, 1)
    local bg = f:CreateTexture(nil, "BORDER")
    bg:SetPoint("TOPLEFT",     f, "TOPLEFT",      2, -2)
    bg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2,  2)
    bg:SetColorTexture(0.05, 0.05, 0.10, 0.98)
    local tb = f:CreateTexture(nil, "ARTWORK")
    tb:SetHeight(20)
    tb:SetPoint("TOPLEFT",  f, "TOPLEFT",  2, -2)
    tb:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
    tb:SetColorTexture(0.2, 0.15, 0.0, 1)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -4)
    title:SetText("|cffd4aa00AH AutoBuyer v" .. VERSION .. "|r")

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetSize(20, 20)
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
    closeBtn:SetScript("OnClick", function() f:Hide(); HideList() end)

    -- ── Saved searches dropdown button ────────────────────────────────────────
    local savedLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    savedLabel:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -28)
    savedLabel:SetText("|cffccccccSaved searches:|r")

    -- The dropdown trigger button
    dropBtn = CreateFrame("Button", nil, f)
    dropBtn:SetSize(280, 22)
    dropBtn:SetPoint("TOPLEFT", savedLabel, "BOTTOMLEFT", 0, -2)

    local dbBd = dropBtn:CreateTexture(nil, "BACKGROUND")
    dbBd:SetAllPoints(); dbBd:SetColorTexture(0.6, 0.5, 0.1, 1)
    local dbBg = dropBtn:CreateTexture(nil, "BORDER")
    dbBg:SetPoint("TOPLEFT",     dropBtn, "TOPLEFT",      1, -1)
    dbBg:SetPoint("BOTTOMRIGHT", dropBtn, "BOTTOMRIGHT", -1,  1)
    dbBg:SetColorTexture(0.08, 0.08, 0.14, 1)
    local dbHl = dropBtn:CreateTexture(nil, "HIGHLIGHT")
    dbHl:SetAllPoints(); dbHl:SetColorTexture(0.3, 0.25, 0.05, 0.5)
    dropBtn:SetHighlightTexture(dbHl)

    local dbText = dropBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dbText:SetPoint("LEFT",  dropBtn, "LEFT",  6, 0)
    dbText:SetPoint("RIGHT", dropBtn, "RIGHT", -20, 0)
    dbText:SetJustifyH("LEFT")
    dbText:SetWordWrap(false)
    dbText:SetText("|cff888888▼  Select a saved search...|r")
    dropBtn.textObj = dbText

    local dbArrow = dropBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dbArrow:SetPoint("RIGHT", dropBtn, "RIGHT", -4, 0)
    dbArrow:SetText("|cff888888▼|r")

    dropBtn:SetScript("OnClick", function(self)
        ToggleList()
    end)
    -- Store ref so LoadSave can update the text
    dropBtn.SetText = function(self, txt)
        dbText:SetText(txt)
    end

    -- ── The popup list panel ──────────────────────────────────────────────────
    listPanel = CreateFrame("Frame", "AHABListPanel", UIParent)
    listPanel:SetWidth(LIST_W)
    listPanel:SetPoint("TOPLEFT", dropBtn, "BOTTOMLEFT", 0, -2)
    listPanel:SetFrameStrata("FULLSCREEN_DIALOG")

    local lBd = listPanel:CreateTexture(nil, "BACKGROUND")
    lBd:SetAllPoints(); lBd:SetColorTexture(0.6, 0.5, 0.1, 1)
    local lBg = listPanel:CreateTexture(nil, "BORDER")
    lBg:SetPoint("TOPLEFT",     listPanel, "TOPLEFT",      1, -1)
    lBg:SetPoint("BOTTOMRIGHT", listPanel, "BOTTOMRIGHT", -1,  1)
    lBg:SetColorTexture(0.06, 0.06, 0.10, 0.98)

    listPanel:Hide()

    -- ── Divider ───────────────────────────────────────────────────────────────
    local div = f:CreateTexture(nil, "ARTWORK")
    div:SetHeight(1)
    div:SetColorTexture(0.4, 0.35, 0.1, 0.7)
    div:SetPoint("TOPLEFT",  f, "TOPLEFT",  4, -76)
    div:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -76)

    -- ── Item name ─────────────────────────────────────────────────────────────
    local nameLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    nameLabel:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -82)
    nameLabel:SetText("|cffccccccItem Name:|r")

    nameBox = CreateFrame("EditBox", "AHABNameBox", f, "InputBoxTemplate")
    nameBox:SetSize(278, 20)
    nameBox:SetPoint("TOPLEFT", nameLabel, "BOTTOMLEFT", 2, -2)
    nameBox:SetAutoFocus(false)
    nameBox:SetMaxLetters(64)
    nameBox:SetText(AHAutoBuyerDB.itemName or "")
    nameBox:SetScript("OnTextChanged", function(self)
        AHAutoBuyerDB.itemName = self:GetText():match("^%s*(.-)%s*$")
    end)
    nameBox:SetScript("OnEnterPressed", DoSearch)

    -- ── Max price ─────────────────────────────────────────────────────────────
    local priceLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    priceLabel:SetPoint("TOPLEFT", nameBox, "BOTTOMLEFT", 0, -8)
    priceLabel:SetText("|cffccccccMax Price:|r")

    priceBox = CreateFrame("EditBox", "AHABPriceBox", f, "InputBoxTemplate")
    priceBox:SetSize(130, 20)
    priceBox:SetPoint("TOPLEFT", priceLabel, "BOTTOMLEFT", 2, -2)
    priceBox:SetAutoFocus(false)
    priceBox:SetMaxLetters(20)
    if AHAutoBuyerDB.maxPrice and AHAutoBuyerDB.maxPrice > 0 then
        priceBox:SetText(FmtPrice(AHAutoBuyerDB.maxPrice))
    end
    priceBox:SetScript("OnTextChanged", function(self)
        AHAutoBuyerDB.maxPrice = ParsePrice(self:GetText())
    end)
    priceBox:SetScript("OnEnterPressed", DoSearch)

    -- ── Action button ─────────────────────────────────────────────────────────
    local actionBtn = CreateFrame("Button", "AHABActionBtn", f, "GameMenuButtonTemplate")
    actionBtn:SetSize(100, 24)
    actionBtn:SetPoint("LEFT", priceBox, "RIGHT", 8, 0)
    actionBtn:SetText("SEARCH")
    actionBtn:SetScript("OnClick", function()
        if pending then
            local name = GetAuctionItemInfo("list", pending.index)
            if not name then
                SetStatus("|cffffff00Listing gone — searching again...|r")
                ResetSearch()
                return
            end
            PlaceAuctionBid("list", pending.index, pending.price)
            PRINT(string.format("Placed %s on %s x%d for %s",
                pending.isBid and "bid" or "buyout",
                AHAutoBuyerDB.itemName, pending.count,
                FmtPrice(pending.price)))
            SetStatus(string.format(
                "|cff00ff00Bought x%d for %s — searching again...|r",
                pending.count, FmtPrice(pending.price)))
            ResetSearch()
            C_Timer.After(0.5, DoSearch)
        elseif pollTimer then
            ResetSearch()
            SetStatus("|cffaaaaaa● Cancelled.|r")
        else
            DoSearch()
        end
    end)
    searchBtn = actionBtn

    -- ── Status ────────────────────────────────────────────────────────────────
    statusLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    statusLabel:SetPoint("BOTTOMLEFT",  f, "BOTTOMLEFT",  6, 6)
    statusLabel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6)
    statusLabel:SetJustifyH("LEFT")
    statusLabel:SetWordWrap(false)
    statusLabel:SetText("|cffaaaaaa● Open AH, enter item and price, SEARCH.|r")

    -- ── Position ──────────────────────────────────────────────────────────────
    f:ClearAllPoints()
    if AHAutoBuyerDB.winX and AHAutoBuyerDB.winY then
        f:SetPoint("CENTER", UIParent, "CENTER",
            AHAutoBuyerDB.winX, AHAutoBuyerDB.winY)
    else
        f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -20, -200)
    end
    f:Show()
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("AUCTION_HOUSE_SHOW")
ev:RegisterEvent("AUCTION_HOUSE_CLOSED")

ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == "AHAutoBuyer" then
            AHAutoBuyerDB = AHAutoBuyerDB or
                { itemName="", maxPrice=0, saves={}, winX=nil, winY=nil }
            if not AHAutoBuyerDB.saves then AHAutoBuyerDB.saves = {} end
        end
    elseif event == "PLAYER_LOGIN" then
        PRINT("v" .. VERSION .. " loaded — open AH or type /ahbuy.")
    elseif event == "AUCTION_HOUSE_SHOW" then
        BuildUI()
    elseif event == "AUCTION_HOUSE_CLOSED" then
        ResetSearch()
        HideList()
    end
end)

-------------------------------------------------------------------------------
-- Slash command
-------------------------------------------------------------------------------
SLASH_AHAB1 = "/ahbuy"
SlashCmdList["AHAB"] = function()
    BuildUI()
    if mainFrame then
        if mainFrame:IsShown() then
            mainFrame:Hide(); HideList()
        else
            mainFrame:Show()
        end
    end
end
