-- Modals share a single mouse shield. All values are drafts until Apply.
local _, A = ...
local S,tr = A.skin,A.t
local c = S.c
local cache,build,shield = {},{},nil
local floor = math.floor

function A.dialogOpen()
    return A.dialog~=nil
end

function A.closeDialog()
    local d=A.dialog
    if not d then return end
    A.dialog=nil
    for _,field in ipairs(d.order) do field:ClearFocus() end
    d.frame:Hide()
    shield:Hide()
    d.owner=nil
end

local function label(d,x,y,w,h,title,color,size,align)
    return S.text(d.frame,x,y,w,h,title,color or c.text,size or 13,align)
end
local function button(d,key,x,y,w,h,title,action,style,tip)
    local function click()
        if d~=A.dialog then return end
        action()
    end
    local btn=S.button(d.frame,x,y,w,h,title,click,style,tip)
    d.buttons[key]=btn
    return btn
end
-- Cancel, × and Escape return to the dialog this one was opened from.
local function leave(d)
    local back=d.returnTo
    d.returnTo=nil
    A.closeDialog()
    if back then back() end
end
-- Escape on the main window acts like Cancel on the open dialog.
function A.leaveDialog()
    if A.dialog then leave(A.dialog) end
end
local function field(d,key,x,y,w,placeholder,numeric,change)
    local box=S.input(d.frame,x,y,w,32,placeholder,numeric)
    box:SetMaxLetters(80)
    d.fields[key]=box
    d.order[#d.order+1]=box
    local index=#d.order
    box:SetScript("OnTabPressed",function()
        local delta=IsShiftKeyDown and IsShiftKeyDown() and -1 or 1
        local nextBox=d.order[(index-1+delta)%#d.order+1]
        nextBox:SetFocus()
        nextBox:HighlightText()
    end)
    box:SetScript("OnEscapePressed",function() leave(d) end)
    box:SetScript("OnEnterPressed",function(self)
        self:ClearFocus()
        if d.apply then d.apply() end
    end)
    -- Preserve the skin's placeholder behaviour when validating a draft.
    box:SetScript("OnTextChanged",function(self)
        self:UpdateHint()
        if d~=A.dialog or d.loading then return end
        if d.error then d.error:SetText("") end
        if change then change() end
    end)
    return box
end
local function fail(d,msg,key)
    d.error:SetText(msg)
    if key then
        local box=d.fields[key]
        box:SetFocus()
        box:HighlightText()
    end
end
local function finish(d,rescan)
    local back=d.returnTo
    d.returnTo=nil
    A.closeDialog()
    if rescan then A.scan(false) else A.refresh() end
    if back then back() end
end
local function canSave(d)
    if d~=A.dialog then return false end
    if A.p~=d.owner or A.p.market~=d.initialMarket then
        return fail(d,tr("Profil geändert. Bitte erneut öffnen.","Profile changed. Reopen this dialog."))
    end
    if A.p.incompatible then
        return fail(d,tr("Änderungen gesperrt. Prüfe die Spielversion in der Diagnose.",
                         "Changes are locked. Check the game version in Diagnostics."))
    end
    return true
end

local function modal(w,h,title,description,applyTitle,withoutFooter)
    local frame=S.box(shield,0,0,w,h,c.panel,c.line)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER",shield,"CENTER",0,0)
    local rim=S.widget("Frame",nil,frame,"DialogBorderDarkTemplate")
    rim:SetAllPoints(frame)
    rim:EnableMouse(false)
    frame:EnableMouse(true)
    local d={frame=frame,height=h,fields={},buttons={},order={}}
    label(d,26,15,w-90,28,title,c.gold,20)
    d.mode=label(d,w-272,18,212,22,"",c.gold,12,"RIGHT")
    d.description=label(d,26,44,w-52,20,description,c.muted,13)
    button(d,"close",w-44,10,26,26,"×",function() leave(d) end,"close",tr("Schließen","Close"))
    S.fill(frame,1,77,w-2,1,c.line)
    if withoutFooter then return d end
    S.fill(frame,1,h-66,w-2,1,c.line)
    d.error=label(d,26,h-97,w-52,26,"",c.red,13)
    button(d,"cancel",w-(applyTitle and 300 or 150),h-50,124,34,
        applyTitle and tr("Abbrechen","Cancel") or tr("Schließen","Close"),function() leave(d) end,"plain")
    if applyTitle then
        d.apply=function()
            if canSave(d) then d.save() end
        end
        button(d,"apply",w-166,h-50,140,34,applyTitle,d.apply,"gold")
    end
    return d
end

-- Blank amounts mean 'unset'. An explicit zero remains a real limit.
local coins={{"Gold",10000,"Gold"},{"Silver",100,tr("Silber","Silver")},{"Copper",1,tr("Kupfer","Copper")}}
local function coinFields(d,key,x,y,widths,titles)
    for i,coin in ipairs(coins) do
        if titles then label(d,x,y-23,widths[i],20,coin[3],i==1 and c.gold or c.muted,12) end
        field(d,key..coin[1],x,y,widths[i],"—",true)
        x=x+widths[i]+7
    end
end
local function setMoney(d,key,amt)
    for i,coin in ipairs(coins) do
        local n=amt and floor(amt/coin[2])
        if n and i>1 then n=n%100 end
        -- Clearing the only filled denomination must also clear the filter.
        if n==0 and not (i==1 and amt==0) then n=nil end
        d.fields[key..coin[1]]:SetText(n and tostring(n) or "")
    end
end
local function readMoney(d,key)
    local sum
    for i,coin in ipairs(coins) do
        local fieldName=key..coin[1]
        local text=d.fields[fieldName]:GetText()
        if text~="" then
            local value=text:match("^%d+$") and tonumber(text)
            if not value or value>(i==1 and 1000000 or 99) then return nil,fieldName end
            sum=(sum or 0)+value*coin[2]
        end
    end
    if sum and sum>10000000000 then return nil,key.."Gold" end
    return sum
end
local badMoney=tr("Nur ganze Beträge. Bis 1 Mio. Gold und je 0 bis 99 Silber oder Kupfer.",
                  "Use whole amounts. Up to 1 million gold and 0 to 99 silver or copper.")
local function decimal(n)
    return A.decimal(n,6)
end
local function parseNumber(text,digits)
    if text:match("^%d+$") then return tonumber(text) end
    if not digits then return end
    local fraction=text:match("^%d+[.,](%d+)$")
    if fraction and #fraction<=digits then return tonumber((text:gsub(",","."))) end
end

local amounts={
    {"budget",tr("Budget","Budget")},
    {"minProfit",tr("Gewinn / Vorgang","Profit / craft")},
    {"minUnit",tr("Gewinn / Stück","Profit / unit")}
}
local filters={
    {"minROI",tr("Rendite ab (%)","Min. ROI (%)"),10000000000},
    {"minDaily",tr("Lokaler Absatz/Tag ab","Min. local sales/day"),10000000000},
    {"minConfidence",tr("Konfidenz ab (%)","Min. confidence (%)"),100},
    {"maxHours",tr("Kapitalbindung bis (h)","Max. lockup (h)"),10000000000},
    {"maxAge",tr("Datenalter bis (h)","Max. data age (h)"),10000000000,3600},
    {"seconds",tr("Zeitbudget (Sek.)","Time limit (sec)"),10000000000},
    {"trial",tr("Testcharge (Vorgänge)","Trial lot (crafts)"),10000000000,nil,1}
}
local switches={
    {"known",tr("Nur gelernte Rezepte","Learned recipes only"),true},
    {"available",tr("Nur aus Vorräten","In stock only"),false},
    {"stock",tr("Taschenbestand nutzen","Use bag inventory"),true},
    {"chain",tr("Zwischenware planen","Plan intermediates"),true}
}
-- Options without a control here (e.g. 'filter direct on') survive Apply.
local managed={}
for _,list in ipairs({amounts,filters,switches}) do
    for _,info in ipairs(list) do managed[info[1]]=true end
end

function build.filter()
    local d=modal(730,610,tr("Filter & Budget","Filters & budget"),
        tr("Leere Felder lassen den Wert offen. Gewinne sind Mindestbeträge.",
           "Leave fields blank to omit a limit. Profit fields are minimum amounts."),
        tr("Übernehmen","Apply"))
    local function toggle(key,checked)
        d.enabled[key]=checked
        local b=d.buttons[key]
        b:Style(checked and "active" or "plain")
        b:Label(checked and tr("An","On") or tr("Aus","Off"))
    end
    local function load(options)
        d.loading=true
        d.error:SetText("")
        for _,info in ipairs(amounts) do setMoney(d,info[1],options[info[1]]) end
        for _,info in ipairs(filters) do
            local n=options[info[1]]
            d.fields[info[1]]:SetText(n and decimal(n/(info[4] or 1)) or "")
        end
        -- Reset and the preset start from scratch, as /ci reset and preset do.
        d.extra={}
        for k,v in pairs(options) do
            if not managed[k] then d.extra[k]=v end
        end
        d.enabled={}
        for _,info in ipairs(switches) do
            local on=options[info[1]]
            if on==nil then on=info[3] end
            toggle(info[1],on)
        end
        d.loading=false
    end
    d.load=function() load(A.p.options) end
    label(d,26,97,128,20,tr("GELD","MONEY"),c.gold,12)
    for i,info in ipairs(amounts) do
        local y=121+(i-1)*43
        label(d,26,y,140,32,info[2])
        coinFields(d,info[1],164,y,{86,55,55},i==1)
    end
    S.fill(d.frame,397,99,1,174,c.line)
    for i,info in ipairs(switches) do
        local y=99+(i-1)*46
        local key=info[1]
        label(d,422,y,204,29,info[2])
        button(d,key,635,y,69,29,"",function()
            local value=not d.enabled[key]
            toggle(key,value)
            -- Using only inventory and ignoring all inventory cannot coexist.
            if key=="available" and value then toggle("stock",true) end
            if key=="stock" and not value then toggle("available",false) end
        end,"segment")
    end
    label(d,26,246,352,34,tr("Ohne Budget gilt das Gold deiner Figur.","A blank budget uses your character’s gold."),c.muted,12)
    S.fill(d.frame,26,289,678,1,c.line)
    for i,info in ipairs(filters) do
        local x=26+((i-1)%4)*172
        local y=308+floor((i-1)/4)*69
        label(d,x,y,163,19,info[2],c.muted,12)
        field(d,info[1],x,y+23,160,"—",not info[4])
    end
    label(d,26,451,680,39,
        tr("Bei aktiven Grenzwerten bleiben Ergebnisse ohne passende Daten ausgeblendet.",
           "An active limit excludes results without the required data."),c.muted,13)
    button(d,"preset",26,560,170,34,tr("Hoher Durchsatz","High throughput"),function() load(A.preset()) end)
    button(d,"reset",205,560,143,34,tr("Zurücksetzen","Reset"),function() load({}) end,"flat")
    d.save=function()
        local result=A.copy(d.extra)
        for _,info in ipairs(amounts) do
            local value,bad=readMoney(d,info[1])
            if bad then return fail(d,badMoney,bad) end
            result[info[1]]=value
        end
        for _,info in ipairs(filters) do
            local text=d.fields[info[1]]:GetText()
            if text~="" then
                local val=parseNumber(text,info[4] and 6)
                if val and info[4] then val=floor(val*info[4]+.5) end
                if not val or val>info[3] or (info[5] and val<info[5]) then
                    return fail(d,info[2].." || "..tr("Wert prüfen","Check value"),info[1])
                end
                result[info[1]]=val
            end
        end
        for _,info in ipairs(switches) do
            if d.enabled[info[1]]~=info[3] then result[info[1]]=d.enabled[info[1]] end
        end
        A.p.options=result
        finish(d)
    end
    return d
end

local regions={[1]="us",[2]="kr",[3]="eu",[4]="tw"}
local rules={{"normal","Normal / PvE"},{"pvp","PvP"},{"rp","RP"},{"rppvp","RP-PvP"},{"hardcore","Hardcore"}}
function build.market()
    local d=modal(620,564,tr("Auktionshaus wählen","Choose auction house"),
        tr("Vergleiche die Angaben mit dem Fraktions-AH deiner Figur.",
           "Check these settings against your character’s faction auction house."),
        tr("Speichern","Save"))
    local scope=label(d,26,91,568,24,"",c.text,16)
    label(d,26,133,568,18,tr("REGELTYP","RULESET"),c.gold,12)
    label(d,26,214,320,20,tr("AH-Profilname","AH profile name"),c.text)
    label(d,382,214,220,20,tr("Verkaufsgebühr (%)","Sale fee (%)"),c.text)
    local preview=label(d,26,281,568,22,"",c.muted)
    local notice=label(d,26,404,568,52,"",c.gold)
    notice:SetWordWrap(true)
    local function auction(on)
        d.auction=on
        d.buttons.auction:Style(on and "good" or "plain")
        d.buttons.auction:Label(tr("Optional fehlende Preise aus Auctionator ergänzen","Fill missing prices from Auctionator (optional)"))
    end
    local function confirm(on)
        d.confirmed=on
        d.buttons.confirm:Style(on and "active" or "plain")
        d.buttons.confirm:Label(tr("Ich habe Markt und Gebühr im Spiel geprüft.","I checked this auction house and fee in the game."))
        d.error:SetText("")
    end
    local function marketKey()
        local slug=(d.fields.profile:GetText():match("^%s*(.-)%s*$") or ""):lower()
        if #slug>32 or not slug:match("^[a-z0-9%-]+$") then return end
        return table.concat({"live",d.region,d.rule,d.faction,slug},":")
    end
    local function update()
        confirm(false)
        local key=marketKey()
        -- An existing opt-in belongs to the confirmed market only.
        if d.initialMarket and d.marketKey~=key then
            auction(key==d.initialMarket and A.p.auctionator or false)
        end
        d.marketKey=key
        preview:SetText(key or tr("1 bis 32 Zeichen, nur a–z, 0–9 und Bindestrich.","Use 1 to 32 characters, a–z, 0–9 or hyphen."))
        if A.p.market and key~=A.p.market then
            notice:SetText(tr("Ein Marktwechsel setzt die Freigaben für Auctionator und den Export zurück. Das Journal wird archiviert.",
                              "Changing markets resets your Auctionator and export permissions. Your ledger will be archived."))
        else
            notice:SetText(tr("Nutze für die Synchronisierung den gleichen Profilnamen wie auf der VM. Das neutrale AH wird nicht unterstützt.",
                              "Use the same profile name as on your server for sync. Neutral auction houses are unsupported."))
        end
    end
    local function selectRule(rule)
        d.rule=rule
        for _,info in ipairs(rules) do d.buttons[info[1]]:Style(info[1]==rule and "active" or "plain") end
        update()
    end
    local x=26
    for i,info in ipairs(rules) do
        local rule=info[1]
        local w=({145,82,82,103,124})[i]
        button(d,rule,x,158,w,34,info[2],function() selectRule(rule) end,"segment")
        x=x+w+8
    end
    field(d,"profile",26,239,342,tr("z. B. meinprofil","e.g. myprofile"),false,update)
    field(d,"fee",382,239,212,tr("z. B. 5,00","e.g. 5,00"),false,update)
    button(d,"confirm",26,315,568,34,"",function() confirm(not d.confirmed) end,"check")
    button(d,"auction",26,357,568,34,"",function()
        if not A.auctionAPI() then d.buttons.auction:Hide() return end
        d.error:SetText("")
        auction(not d.auction)
    end,"check",tr("Crafting Intelligence scannt selbst. Auctionator kann fehlende Preise ergänzen.",
                   "Crafting Intelligence has its own scanner. Auctionator can supply missing prices."))
    d.load=function(request)
        local p=A.p
        local mode,profile
        if p.market then mode,profile=p.market:match("^live:%a+:(%a+):%a+:(.+)$") end
        d.region=regions[p.region] or "?"
        d.faction=(p.faction or "?"):lower()
        local faction=d.faction=="alliance" and tr("Allianz","Alliance") or p.faction or "?"
        local realm=p.realm
        if realm=="" then realm=p.realmID and ("Realm "..p.realmID) or tr("AH-Profil","AH profile") end
        scope:SetText(d.region:upper().."   /   "..(realm or "?").."   /   "..faction)
        d.fields.profile:SetText(profile or "")
        d.fields.fee:SetText(p.fee and decimal(p.fee/100) or "")
        d.marketKey=p.market
        local available=A.auctionAPI()~=nil
        if available then d.buttons.auction:Show() else d.buttons.auction:Hide() end
        auction(p.auctionator or request=="auctionator" and available)
        selectRule(mode or "normal")
    end
    d.save=function()
        local key=marketKey()
        if not key then return fail(d,tr("Profilnamen prüfen.","Check the profile name."),"profile") end
        if not A.validMarket(A.p,key) then
            return fail(d,tr("Region, Realm oder Fraktion ungeklärt.","Region, realm or faction unknown."))
        end
        local feeText=d.fields.fee:GetText():match("^%s*(.-)%s*$") or ""
        local fee=parseNumber(feeText,2)
        if not fee or fee>=100 then
            return fail(d,tr("Gebühr von 0 bis 99,99 % eingeben.","Enter a fee from 0 to 99,99%."),"fee")
        end
        if not d.confirmed then return fail(d,tr("Bitte die Zuordnung bestätigen.","Confirm the market assignment.")) end
        if A.common("market",key.." "..floor(fee*100+.5)) then
            -- The optional source can disappear while this dialog is open.
            -- Never let that block the built-in scanner or grant a new opt-in.
            if d.auction and A.auctionAPI() then A.common("auctionator","on")
            elseif not d.auction and A.p.auctionator then A.common("auctionator","off") end
            return finish(d,true)
        end
        fail(d,tr("Markt konnte nicht übernommen werden.","Could not save this market."))
    end
    return d
end

function build.settings()
    local d=modal(526,370,tr("Crafting Intelligence || Einstellungen","Crafting Intelligence || Settings"),
        tr("Anzeige und Auktionshaus","Display and auction house"),tr("Speichern","Save"))
    label(d,26,99,276,32,tr("Symbol an der Minikarte","Minimap icon"),c.text,15)
    local function toggle(enabled)
        d.enabled=enabled
        d.buttons.minimap:Style(enabled and "good" or "plain")
        d.buttons.minimap:Label(enabled and tr("Ein","On") or tr("Aus","Off"))
    end
    button(d,"minimap",372,99,128,32,"",function() toggle(not d.enabled) end,"segment")
    label(d,26,144,472,64,tr("Linksklick öffnet Crafting Intelligence. Rechtsklick öffnet die Einstellungen. Ziehe das Symbol an den gewünschten Platz. Zum Einblenden nutze /",
        "Left-click to open Crafting Intelligence. Right-click for settings. Drag the icon to move it. To show it again, use /")..A.cmd.." settings.",c.muted,13)
    label(d,26,220,172,32,tr("Auktionshaus","Auction house"),c.text,15)
    button(d,"market",202,220,298,32,"",function()
        -- Keep the unsaved minimap choice and come back to it afterwards.
        local owner,draft=A.p,{minimap=d.enabled}
        if A.openDialog("market") and A.dialog then
            A.dialog.returnTo=function()
                if A.p==owner then A.openDialog("settings",draft) end
            end
        end
    end,"plain")
    d.load=function(draft)
        if type(draft)=="table" then toggle(draft.minimap) else toggle(not A.p.minimapHidden) end
        d.buttons.market:Label(A.marketLabel(A.p.market))
    end
    d.save=function()
        A.p.minimapHidden=not d.enabled
        A.updateMinimap()
        finish(d,false)
    end
    return d
end

function build.help()
    local d=modal(632,526,tr("Schnelleinstieg","Quick start"),
        tr("Von deinem Rezept zur ersten Kalkulation.","From your recipe to your first quote."))
    local steps={
        {tr("Berufe scannen","Scan Professions"),
         tr("Bestätige weitere Berufe mit Weiter. Rechtsklick beendet den Scan. Fehlen Rezepte, prüfe den Filter im Berufsfenster.",
            "Click Next for each remaining profession. Right-click to stop. If recipes are missing, check the filters in your profession window.")},
        {tr("Markt auswählen","Select a market"),
         tr("Wähle unter Einstellungen das Auktionshaus. Prüfe Regeltyp und Fraktion. Gib Profilnamen und Gebühr in Prozent ein.",
            "Open Settings and select your auction house. Check your faction AH and ruleset. Enter a profile name and the sale fee as a percentage.")},
        {tr("Preise einlesen","Load prices"),
         tr("Öffne dein Fraktions-AH und klicke auf CI Scan. Wähle Vollscan starten. Lass das AH bis zum Abschluss offen.",
            "Open your faction AH, click CI Scan and choose Start full scan. Keep the AH open until the scan finishes.")},
        {tr("Ergebnis prüfen","Review the estimate"),
         tr("Wähle ein Rezept und gib rechts die Anzahl der Herstellungen ein. Prüfe darunter die Zutaten für die gesamte Menge.",
            "Choose a recipe and enter the number of crafts on the right. Check the ingredients for the full quantity below.")}
    }
    for i,step in ipairs(steps) do
        local y=91+79*(i-1)
        label(d,26,y,36,22,"0"..i,c.gold,16)
        label(d,64,y,540,22,step[1],c.text,16)
        label(d,64,y+23,540,42,step[2],c.muted,13)
    end
    label(d,26,404,580,22,"Pricing data from TradeSkillMaster"..A.fieldSeparator.."https://tradeskillmaster.com",c.muted,12)
    button(d,"diag",26,476,148,34,tr("Diagnose","Diagnostics"),function() A.openDialog("diag") end)
    button(d,"market",184,476,148,34,tr("Markt","Market"),function() A.openDialog("market") end)
    button(d,"filter",342,476,122,34,tr("Filter","Filters"),function() A.openDialog("filter") end)
    d.load=function()
        for _,key in ipairs({"market","filter"}) do
            if A.p then d.buttons[key]:Show() else d.buttons[key]:Hide() end
        end
    end
    return d
end

function build.diag()
    local d=modal(660,248,tr("Diagnose","Diagnostics"),
        tr("Der Bericht enthält weder Namen noch die ID deiner Figur.",
           "The report omits character names and IDs."),nil,true)
    local status=label(d,26,91,606,46,"",c.gold)
    local box=field(d,"report",26,150,608,"",false)
    box:SetMaxLetters(4096)
    -- Only an explicit request selects the report. A refresh never moves
    -- keyboard focus or replaces text the player is currently selecting.
    local function report(select)
        if not select and box:HasFocus() then return end
        local text=A.diagnostic()
        if box:GetText()~=text then box:SetText(text) end
        if select then
            box:SetFocus()
            box:HighlightText()
        end
    end
    local function heading()
        local version,buildID,_,iface=A.call(GetBuildInfo)
        status:SetText("WoW "..(version or "?")..A.fieldSeparator.."Build "..(buildID or "?")..A.fieldSeparator.."Interface "..(iface or "?")..
            "\n"..(A.state or A.openHint))
    end
    button(d,"select",26,194,206,34,tr("Bericht markieren","Select report"),function() report(true) end,"active")
    d.load=function()
        heading()
        report(true)
    end
    d.update=function()
        heading()
        report(false)
    end
    return d
end

function A.resizeDialog()
    local d=A.dialog
    if d then d.frame:SetScale(S.auctionDocked() and math.min(1,510/d.height) or 1) end
end
function A.openDialog(kind,request)
    if not build[kind] or not A.window then return end
    if not A.p and kind~="diag" and kind~="help" then return end
    A.closeDialog()
    if not shield then
        shield=CreateFrame("Frame",nil,A.window)
        shield:SetAllPoints(A.window)
        shield:SetFrameLevel(550)
        shield:EnableMouse(true)
        shield:EnableMouseWheel(true)
        shield:SetScript("OnMouseDown",A.closeDialog)
        shield:SetScript("OnMouseWheel",function() end)
        local shade=shield:CreateTexture(nil,"BACKGROUND")
        shade:SetAllPoints(shield)
        S.paint(shade,c.shade)
    end
    local d=cache[kind] or build[kind]()
    cache[kind]=d
    d.kind=kind
    d.returnTo=nil
    d.owner=A.p
    d.mode:SetText(not A.p and tr("Profil fehlt","No profile") or
        A.p.incompatible and tr("Version prüfen","Check version") or "")
    d.initialMarket=A.p and A.p.market
    A.dialog=d
    A.resizeDialog()
    shield:Show()
    d.frame:Show()
    if d.error then d.error:SetText("") end
    d.loading=true
    if d.load then d.load(request) end
    d.loading=false
    return true
end
