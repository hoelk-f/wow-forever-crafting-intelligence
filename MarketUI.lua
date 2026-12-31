-- Crafting Intelligence workspace. Values are read from a disposable
-- calculation snapshot. The view state never contains SavedVariables references.
local name,A=...
local S,tr=A.skin,A.t
local c=S.c
local min,max,floor=math.min,math.max,math.floor
local controls={nav={},headers={},rows={},materials={}}
A.controls=controls
local state={rows={},list={},selected=1,offset=0,qty=1,detailPage=1,search="",sort=4,desc=true,version=0}
A.view=1
local choose,redraw,selectRow,inspect,updateList,closeMenu,resize
local function show(widget,enabled)
    if enabled then widget:Show() else widget:Hide() end
end
local fmtMoney=A.compactMoney
local function pct(n)
    if not n then return "—" end
    return A.decimal(n,1,true).."%"
end
local function age(s)
    if not s then return "—" end
    if s<60 then return tr("gerade eben","just now") end
    if s<3600 then return floor(s/60).." min" end
    if s<86400 then return floor(s/3600).." h" end
    return floor(s/86400).." d"
end
local function signed(n)
    return not n and c.dim or n<0 and c.red or n>0 and c.green or c.text
end
local function text(t) return t~=nil and t~="?" and t~="?%" and tostring(t) or "—" end
-- string.lower only maps ASCII. Also fold the two-byte UTF-8 capitals
-- À–Ö and Ø–Þ (Ä, Ö, Ü, É …) so that searches ignore their case as well.
local function fold(s)
    return (tostring(s or ""):lower():gsub("\195([\128-\150\152-\158])",function(ch)
        return "\195"..string.char(ch:byte()+32)
    end))
end
local function ft(label,str,tint)
    label:SetText(str or "")
    if tint then S.tint(label,tint) end
end
local function modal(kind,item)
    closeMenu()
    controls.search:ClearFocus() controls.materialQty:ClearFocus()
    A.openDialog(kind,item)
end
local function rowName(row)
    if not row then return "" end
    if row.recipe or row.scanItem or A.view==9 or not row.item then return row[1] end
    return A.itemLabel(state.profile,row.item)
end
local function provenance(key)
    return ({sync=tr("Datenmodul","Data pack")})[key] or key or tr("Unbekannt","Unknown")
end
local function rowSubtitle(row)
    local p=state.profile
    local r,v=row.recipe,row.quote
    if row.scanItem then
        local use=row.watchOnly and (row.expired and tr("Scan abgelaufen","Scan expired") or tr("Kein Angebot","Not listed"))
            or row.product and tr("Produkt","Product") or row.material and tr("Material","Material")
        return "#"..row.item..(use and "  ||  "..use or ""),row.tracked and c.gold or use and c.ice or c.dim
    end
    if v and v.reason=="limit" then return tr("Absatz- oder Testlimit","Sales or trial limit"),c.gold end
    if v and v.reason=="pending" then return tr("Itemdaten ausstehend","Awaiting item data"),c.gold end
    if v and v.reason then return A.reason(v.reason),v.reason=="profit" and c.red or c.gold end
    if r and p.professions[r.prof] then return p.professions[r.prof].name,c.dim end
    if row.entry then
        local at=row.entry.at
        return at and (date and date("%d.%m. %H:%M",at) or age(time()-at)) or "—",c.dim
    end
    if A.view==12 then return row[5],c.dim end
    return provenance(p.source[row.item]),c.dim
end
local function paintIcon(host,row)
    local item=row.item and A.items[row.item]
    host:Display(row.icon or item and item.icon or
        row.scanItem and A.call(C_Item and C_Item.GetItemIconByID,row.item) or nil)
end
local function itemTip(btn,row)
    if not row then return end
    if row.item and GameTooltip.SetItemByID then
        GameTooltip:SetOwner(btn,"ANCHOR_RIGHT")
        GameTooltip:SetItemByID(row.item)
        GameTooltip:Show()
    else S.hover(btn,rowName(row)) end
end

-- A fixed grid is scaled to fit. Zoom and movements are local to the character.
local function fit()
    return min(1.35,(UIParent:GetWidth()-14)/S.width,(UIParent:GetHeight()-14)/668)
end
resize=function(step)
    local p=A.p
    local desired=(p and p.marketZoom or 1)
    if step==0 then desired=1
    elseif step then desired=min(1.35,max(.55,min(fit(),desired)+step)) end
    if p and step then p.marketZoom=desired end
    local actual=min(fit(),desired)
    actual=S.auctionLayout(A.window,actual,step)
    controls.zoom:Label(floor(actual*100+.5).."%")
end
local function scanAgain() A.command("scan") end
local toggleJournal
local function updateIdentity(p)
    A.updateBalance(controls,p)
end
local function header(f)
    controls.brand=f.ciNative and f:GetTitleText() or f.ciTitle
    controls.close=f.CloseButton
    f=S.frame(f,0,0,S.width,67)
    controls.header=f
    local identity=S.frame(f,70,30,420,29,"Button")
    controls.identity=S.text(identity,0,0,420,29,"",c.gold,13)
    identity:SetScript("OnClick",function() GameTooltip:Hide() toggleJournal() end)
    A.bindBalance(controls,identity,function()
        return A.view==9 and tr("Zur Herstellung","Back to crafting") or tr("Journal öffnen","Open journal")
    end)
    controls.identity:SetWordWrap(false)
    controls.scanStatus=S.text(f,497,30,208,29,"",c.gold,12,"RIGHT")
    controls.scanStatus:SetWordWrap(false)
    controls.scanStatus:Hide()
    controls.settings=S.button(f,721,31,168,26,tr("Einstellungen","Settings"),function() modal("settings") end)
    controls.scan=S.button(f,902,31,156,26,tr("Berufe scannen","Scan Professions"),function(_,button)
        if button=="RightButton" then A.stopProfessionScan() else scanAgain() end
    end,"plain",function() return A.professionScanTip(state.prof) end)
    controls.scan:RegisterForClicks("LeftButtonUp","RightButtonUp")
    controls.help=S.button(f,1070,31,30,26,"?",function() modal("help") end,"plain",
        tr("Hilfe und Diagnose","Help and diagnostics"))
    S.fill(f,1118,33,1,22,c.line)
    controls.less=S.button(f,1135,31,28,26,"-",function() resize(-.1) end,"plain",tr("Verkleinern","Zoom out"))
    controls.zoom=S.button(f,1164,31,57,26,"",function() resize(0) end,"flat",tr("Größe zurücksetzen","Reset zoom"))
    controls.more=S.button(f,1222,31,28,26,"+",function() resize(.1) end,"plain",tr("Vergrößern","Zoom in"))
end
-- Auctionator's optional notification is local. It never starts an AH query.
local subscribed,pendingPrices
local function watchPrices(api)
    if subscribed==api or type(api.RegisterForDBUpdate)~="function" then return end
    local function onPrices()
        local p=A.p
        if subscribed~=api or pendingPrices or not p or not p.auctionator or not A.window:IsShown() then return end
        local stats=state.profile and state.profile.auctionStats
        if state.owner==p and stats and stats.asked==0 and A.nativeSnapshot(p) then return end
        pendingPrices=true
        C_Timer.After(.5,function()
            pendingPrices=nil
            if A.p==p and p.auctionator and A.auctionAPI()==api and A.window:IsShown()
                and A.view~=16 and A.view~=9 then A.refresh() end
        end)
    end
    if pcall(api.RegisterForDBUpdate,name,onPrices) then subscribed=api end
end
local function hits(stats)
    return stats.hits.."/"..stats.asked
end
function A.priceDiagnostic(p)
    local api=A.auctionAPI()
    local status=(p.market and "market=set" or "market=unset")..
        " realm="..(p.realm=="" and "profile" or p.realm and "known" or "missing")..
        " auctionator="..(not api and "unavailable" or p.auctionator and "on" or "off")
    local q=state.profile
    if api and p.auctionator and q and q.market==p.market and q.auctionStats then
        status=status.." hits="..hits(q.auctionStats).." lookupErrors="..q.auctionStats.errors
    end
    if q and q.market==p.market and A.view~=9 and state.coverage then
        status=status.." inAH="..state.coverage
    end
    local at,mode=A.fullScanStatus(p)
    local scanner,wait,err,_,last=A.nativeStatus(p)
    local ah=C_AuctionHouse or {}
    for _,method in ipairs({"ReplicateItems","GetNumReplicateItems","GetReplicateItemInfo"}) do
        status=status.." "..method..(type(ah[method])=="function" and "+" or "-")
    end
    return status.." refreshes="..(A.refreshCount or 0).." unchanged="..(A.unchanged or 0)..
        " ciScan="..(last and A.age(last.at) or "none").." ciState="..scanner..
        " ciPrices="..(last and last.priced or 0).." ciWait="..wait.." ciError="..(err or "-")..
        " "..A.nativeReadDiagnostic()..
        " fullScan="..(at and A.age(at) or "none").." scanState="..mode..
        " "..A.salesDiagnostic(p).." "..A.supplyDiagnostic(p).." "..A.browseDiagnostic(p)
end
local scanSep=A.fieldSeparator
local function scanTime(at)
    local elapsed=time()-at
    local relative=age(elapsed)
    if elapsed>=60 then relative=tr("vor "..relative,relative.." ago") end
    local stamp=date and date("%d.%m. %H:%M",at)
    return stamp and stamp..scanSep..relative or relative
end
local function scanLabel(p)
    A.watchFullScans(p)
    local at,mode=A.fullScanStatus(p)
    local title=tr("Vollscan","Full Scan")
    local body=at and scanTime(at) or tr("noch nicht erfasst","not recorded yet")
    if not at and mode=="unavailable" then body=tr("nicht verfügbar","unavailable") end
    if not at and mode=="scanning" then body=tr("läuft…","in progress…") end
    ft(controls.fullScan,title..scanSep..body,at and c.ice or c.muted)
    return mode
end
local function priceBar(p,stats)
    show(controls.scanFooter,A.view==16)
    if A.view==16 then
        for _,w in ipairs({controls.source,controls.auction,controls.auctionHint,controls.scanInfo}) do w:Hide() end
        return
    end
    local api=A.auctionAPI()
    local native=A.nativeSnapshot(p)
    local last=native or A.savedAuctionSnapshot(p)
    -- A full scan can be missing individual items. Watch only if the
    -- projection actually asked Auctionator for fallback prices.
    if native and api and p.auctionator and stats and stats.asked>0 then watchPrices(api) end
    local active=not p.incompatible and api and not native
    show(controls.source,not active)
    show(controls.auction,active)
    show(controls.auctionHint,active)
    local mode=scanLabel(p)
    show(controls.scanInfo,active and mode~="off")
    local stamp=A.dataTime(p)
    local status=A.priceStatus(p,true):gsub("manual",tr("Manuell","Manual")):gsub("^%-[+ |]*","")
    if not active then
        if native then
            ft(controls.source,tr("CI-Vollscan","CI Full Scan")..scanSep..scanTime(native.at)..
                scanSep..A.formatQuantity(native.priced)..tr(" Preise"," prices"),c.ice)
        elseif status~="" then
            ft(controls.source,tr("Preise","Prices")..scanSep..status..(stamp and scanSep..age(time()-stamp) or ""),c.muted)
        elseif last then
            ft(controls.source,tr("CI-Vollscan","CI Full Scan")..scanSep..scanTime(last.at)..
                scanSep..tr("Preise abgelaufen","Prices expired"),c.muted)
        else
            ft(controls.source,tr("Noch keine Preise","No prices yet"),c.muted)
        end
        return
    end
    local label,hint,style
    if not p.auctionator then
        label=tr("Auctionator (optional)","Auctionator (optional)")
        hint=p.market and tr("Lokale Preise","Local prices") or tr("Markt bestätigen","Confirm market")
        style=p.market and "gold" or "active"
    else
        watchPrices(api)
        label="Auctionator"..scanSep..(stats and hits(stats) or "…")
        if not stats then hint,style=tr("Lese Preise…","Reading prices…"),"plain"
        elseif stats.errors>0 then hint,style=tr("Abruffehler","Lookup failed"),"danger"
        elseif stats.asked==0 then hint,style=tr("Keine Abfragen","No lookups"),"plain"
        elseif stats.hits==0 then hint,style=tr("Vollscan im AH","Full Scan at AH"),"active"
        else hint,style=tr("Aktualisieren","Click to refresh"),"good" end
    end
    controls.auction:Label(label)
    controls.auction:Style(style)
    if status~="" and style~="danger" then hint=status..(stamp and "\n"..age(time()-stamp) or "") end
    local tint=style=="danger" and c.red or c.muted
    if mode=="scanning" then hint,tint=tr("Scan läuft…","Scanning…"),c.gold
    elseif mode=="failed" then hint,tint=tr("Scan abgebrochen","Scan failed"),c.red end
    ft(controls.auctionHint,hint,tint)
end
local function footer(f)
    f=S.frame(f,0,0,S.width,668)
    controls.footer=f
    S.fill(f,13,619,S.width-26,1,c.line)
    controls.scanFooter=S.text(f,18,628,955,31,tr("Scanpreise gelten 24 Stunden. „Im AH“ zeigt die zuletzt erfasste Menge mit ihrem Alter.",
        "Scan prices expire after 24 hours. In AH shows the last observed quantity and its age."),c.muted,13)
    controls.source=S.text(f,18,628,787,31,"",c.muted,13)
    controls.priceHint=S.text(f,675,628,S.width-693,31,A.startupHint(false,true),c.gold,12,"RIGHT")
    controls.priceHint:SetWordWrap(true)
    controls.priceHint:Hide()
    controls.auction=S.button(f,13,628,214,31,"",function()
        A.command("auctionator on")
    end,"plain",function()
        if not A.auctionAPI() then
            return tr("Die Preisfunktion von Auctionator v1 fehlt. Prüfe Version und Aktivierung.",
                      "Auctionator v1 price lookup is unavailable. Check the version and enable the add-on.")
        end
        if not A.p.auctionator then
            return tr("Lokale Preise für dein Fraktions-AH aktivieren. Passende Datenpakete haben Vorrang.",
                      "Enable local prices for your faction AH. Matching data packs take priority.")
        end
        return tr("Treffer / abgefragte Gegenstände. Für neue Preise in Auctionator einen Vollscan starten. Klicken zum erneuten Lesen. Im Marktfenster deaktivieren.",
                  "Matches / items queried. Run a Full Scan in Auctionator for new prices. Click to read again. Disable in market settings.")
    end)
    controls.scanInfo=S.frame(f,241,628,269,31)
    controls.scanInfo:EnableMouse(true)
    controls.fullScan=S.text(controls.scanInfo,0,0,269,31,"",c.muted,12)
    S.tip(controls.scanInfo,function()
        local at,mode=A.fullScanStatus(A.p)
        local stamp=at and date and date("%d.%m.%Y %H:%M:%S",at)
        local heading=tr("Letzter erfolgreicher Auctionator-Vollscan","Last successful Auctionator Full Scan")
        local detail=tr("Starte in Auctionator einen Vollscan am Fraktions-AH.","Run a Full Scan in Auctionator at your faction AH.")
        if mode=="unavailable" then
            detail=tr("Diese Auctionator-Version meldet keine erkennbaren Scanabschlüsse.",
                "This Auctionator version does not provide recognized scan notifications.")
        elseif at then
            detail=tr("Ortszeit für diesen Markt. Einzelne Preise können älter sein.",
                "Local time for this market. Individual prices can be older.")
        end
        return heading.."\n"..(stamp and stamp.."\n" or "")..detail
    end)
    controls.auctionHint=S.text(f,514,628,151,31,"",c.muted,12)
    local pager=S.frame(f,S.width-341,628,325,31)
    controls.pager=pager
    local function step(delta)
        local page=(A.p.page or 1)+delta
        local pages=state.profile and state.profile.pages or 0
        if page>0 and page<=pages and page<=300 then
            state.offset=0 state.key=nil
            A.command("page "..page)
        end
    end
    controls.packBack=S.button(pager,73,0,31,31,"<",function() step(-1) end)
    controls.packTitle=S.text(pager,104,0,190,31,"",c.muted,12,"CENTER")
    controls.packForward=S.button(pager,294,0,31,31,">",function() step(1) end)
    pager:Hide()
end

closeMenu=function()
    if controls.menu then controls.menu:Hide() end
end
local craftingTop,craftingSearchWidth=82,465
local professionWidth,professionX,menuRows=464,17+craftingSearchWidth+10,13
local function professionEntry(i)
    local menu=controls.menu
    local w=professionWidth-8
    local b=S.frame(menu,4,4+(i-1)*34,w,33,"Button")
    b.bg=S.fill(b,0,0,w,33,c.panel,"BACKGROUND")
    b.mark=S.fill(b,0,0,3,33,c.gold,"BORDER")
    b.label=S.text(b,14,0,w-120,33,"",c.text,13)
    b.label:SetWordWrap(false)
    b.rank=S.text(b,w-103,0,90,33,"",c.muted,12,"RIGHT")
    S.fill(b,0,0,w,33,c.gold,"HIGHLIGHT"):SetAlpha(.13)
    b:SetScript("OnClick",function(self)
        if not menu:IsShown() or not self:IsShown() then return end
        if menu.owner~=A.p or A.view~=1 then closeMenu() return end
        state.prof=self.profID>0 and self.profID or nil
        state.offset=0 state.key=nil
        closeMenu() A.refresh()
    end)
    controls.entries[i]=b
    return b
end
local function paintProfessions()
    local menu=controls.menu
    local p=A.p
    if not p or p.incompatible or p~=menu.owner or A.view~=1 then closeMenu() return end
    local available=p.professions
    local ids=A.calc.keys(available)
    table.insert(ids,1,0)
    local size=min(#ids,menuRows)
    local height=size*34+7
    menu:SetHeight(height)
    menu.edge:SetHeight(height)
    menu.surface:SetHeight(height-2)
    if type(menu.offset)~="number" then
        menu.offset=0
        for i,id in ipairs(ids) do
            if id==state.prof then menu.offset=max(0,i-size) break end
        end
    end
    menu.offset=min(max(0,menu.offset),#ids-size)
    for i=1,size do
        local id=ids[i+menu.offset]
        local e=controls.entries[i] or professionEntry(i)
        local pr=available[id]
        local selected=(state.prof or 0)==id
        e.profID=id
        ft(e.label,pr and (pr.name or tostring(id)) or tr("Alle Berufe","All professions"),selected and c.gold or c.text)
        ft(e.rank,pr and ((pr.skill or "?").." / "..(pr.cap or "?")) or "",selected and c.gold or c.muted)
        S.paint(e.bg,selected and c.selected or c.panel)
        show(e.mark,selected)
        e:Show()
    end
    for i=size+1,#controls.entries do controls.entries[i]:Hide() end
    menu:Show()
end
local function professionMenu()
    if controls.menu and controls.menu:IsShown() then closeMenu() return end
    if not A.p or A.p.incompatible then return end
    if not controls.menu then
        local menu=S.frame(A.window,professionX,craftingTop+36,professionWidth,3)
        controls.menu,controls.entries=menu,{}
        menu:SetFrameLevel((A.window:GetFrameLevel() or 0)+15)
        menu.edge=S.fill(menu,0,0,professionWidth,3,c.brass,"BACKGROUND")
        menu.surface=S.fill(menu,1,1,professionWidth-2,1,c.bg,"BORDER")
        menu:EnableMouse(true)
        menu:EnableMouseWheel(true)
        menu:SetScript("OnMouseWheel",function(self,delta)
            self.offset=self.offset-delta
            paintProfessions()
        end)
        menu:SetScript("OnEvent",function(self)
            if self:IsShown() and not self:IsMouseOver() and not controls.prof:IsMouseOver() then closeMenu() end
        end)
        menu:RegisterEvent("GLOBAL_MOUSE_DOWN")
    end
    controls.search:ClearFocus() controls.materialQty:ClearFocus()
    controls.menu.owner,controls.menu.offset=A.p,nil
    paintProfessions()
end
local syncingQuantity
local function setQuantity(n,source)
    if syncingQuantity then return end
    n=min(10000,max(1,floor(n or 1)))
    local text=tostring(n)
    syncingQuantity=true
    local field=controls.materialQty
    if field and field~=source and field:GetText()~=text then field:SetText(text) end
    syncingQuantity=nil
    if state.qty~=n then
        state.qty=n
        if not state.switching then A.refresh() end
    end
end
local function quantityField(parent,x,y)
    local edit=S.input(parent,x,y,60,34,"",true)
    edit:SetJustifyH("CENTER") edit:SetTextInsets(1,1,0,0) edit:SetMaxLetters(5)
    edit:SetText(tostring(state.qty))
    edit:SetScript("OnTextChanged",function(e)
        if syncingQuantity then return end
        local n=tonumber(e:GetText())
        if not n or n<1 or n%1~=0 then return end
        setQuantity(n,n<=10000 and e or nil)
    end)
    edit:SetScript("OnEditFocusLost",function(e)
        S.paint(e.host.edge,c.line)
        setQuantity(state.qty)
    end)
    return edit
end
function A.paintProfessionScan()
    if not controls.scan then return end
    local label,text,good=A.professionScanDisplay(state.prof)
    controls.scan:Label(label)
    ft(controls.scanStatus,text,good and c.green or c.gold)
    show(controls.scanStatus,text~="")
    if state.emptyAction==scanAgain then controls.emptyAction:Label(label) end
end
local function toolbar(f)
    controls.title=S.text(f,17,79,288,33,"",c.gold,20)
    controls.backToCrafting=S.button(f,756,82,200,32,tr("Zur Herstellung","Back to crafting"),function() toggleJournal() end)
    controls.backToCrafting:Hide()
    local search=S.input(f,17,craftingTop,craftingSearchWidth,34,tr("Name oder ID suchen","Search name or ID"))
    controls.search=search
    search:SetMaxLetters(80)
    local lens=S.atlas(search.host,"common-search-magnifyingglass","ARTWORK",9,10,14,14)
    local start=lens and 31 or 9
    search:SetTextInsets(start,31,0,0)
    search.placeholder:ClearAllPoints()
    S.place(search.placeholder,search.host,start,0,craftingSearchWidth-start-6,34)
    controls.clearSearch=S.button(search.host,craftingSearchWidth-31,2,28,30,"×",function() search:SetText("") search:ClearFocus() end,
        "flat",tr("Suche löschen","Clear search"))
    controls.clearSearch:Hide()
    if S.atlas(controls.clearSearch,"common-search-clearbutton","ARTWORK",7,8,14,14) then
        controls.clearSearch.label:Hide()
    end
    search:SetScript("OnTextChanged",function(e)
        e:UpdateHint()
        state.search=fold(e:GetText())
        show(controls.clearSearch,state.search~="")
        state.key=nil state.offset=0 state.detailPage=1
        if not state.loading then updateList() end
    end)
    search:SetScript("OnEscapePressed",function(e) e:SetText("") e:ClearFocus() end)
    controls.prof=S.button(f,professionX,craftingTop,professionWidth,34,"",professionMenu,"plain",tr("Beruf wählen","Select profession"))
    for i=0,4 do S.fill(controls.prof,professionWidth-26+i,15+i,10-2*i,1,c.gold,"OVERLAY") end
end

-- Virtual rows and headers. The search and ordering reuse the current snapshot.
local scanCopy={
    market=tr("Fraktions-AH und Gebühr bestätigen","Confirm your faction AH and the sale fee."),
    closed=tr("Öffne dein Fraktions-AH, um zu scannen.","Open your faction AH to scan."),
    unsupported=tr("Dieser Client stellt keinen Vollscan bereit.","Full scans are unavailable on this client."),
    busy=tr("Das AH ist beschäftigt. Warte auf die Freigabe.","The AH is busy. Wait until it is ready."),
    ready=tr("Bereit zum Scannen","Ready to scan"),
    waiting=tr("Warte auf die Auktionsliste …","Waiting for auctions…"),
    reading=tr("Lese Auktionen …","Reading auctions…"),
    cooldown=tr("Nächster Scan in ","Next scan in "),
    cancelled=tr("Scan abgebrochen. Das AH muss geöffnet bleiben.","Scan interrupted. Keep the AH open."),
    denied=tr("Das AH hat die Abfrage abgelehnt.","The AH declined the request."),
    incomplete=tr("Unvollständige Daten. Scan verworfen.","Incomplete scan discarded."),
    timeout=tr("Keine Antwort vom AH. Scan verworfen.","No response from the AH. Scan discarded."),
    version=tr("Version prüfen. Scannen gesperrt.","Check version. Scanning locked."),
    locked=tr("Änderungen sind gesperrt. Prüfe die Spielversion in der Diagnose.",
              "Changes are locked. Check the game version in Diagnostics.")
}
local function scannerPanel(f)
    local g={filters={}}
    controls.scanner=g
    g.filtersFrame=S.frame(f,493,130,463,34)
    for i,title in ipairs({tr("Alle","All items"),tr("Produkte","Products"),tr("Materialien","Materials"),tr("Merkliste","Watchlist")}) do
        local b=S.button(g.filtersFrame,(i-1)*116,0,114,34,title,function()
            state.scanFilter=i state.key=nil state.offset=0 updateList()
        end,"segment")
        g.filters[i]=b
    end
    g.subtitle=S.text(f,415,81,253,32,"",c.muted,12,"RIGHT")
    g.toggle=S.button(f,826,83,130,27,"",function()
        state.hideTrend=not state.hideTrend
        updateList()
    end,"segment")
    local side=S.inset(f,972,82,287,524,"auctionhouse-background-sell-right")
    g.side=side
    S.glyph(side,17,20,16,2,c.gold)
    S.text(side,48,13,220,32,tr("CI-Vollscan","CI Full Scan"),c.gold,18)
    g.state=S.text(side,16,48,255,48,"",c.muted,14)
    S.fill(side,16,101,255,4,c.line)
    g.progress=S.fill(side,16,101,1,4,c.green)
    local function requestScan()
        if not A.p or A.p.incompatible then return end
        if A.nativeStatus(A.p)=="market" then modal("market") return end
        A.startNativeScan()
        A.updateScanner()
    end
    local tip=tr("Ein Klick fragt die Auktionsliste einmal ab. Das AH geöffnet lassen.",
                 "Requests one auction list. Keep the auction house open.")
    g.start=S.button(side,16,122,255,32,"",requestScan,"gold",tip)
    g.note=S.text(side,16,164,255,67,"",c.muted,13)
    S.fill(side,16,238,255,1,c.line)
    S.text(side,16,249,255,26,tr("Letzter Vollscan","Last full scan"),c.gold,13)
    g.stamp=S.text(side,16,276,255,27,"",c.text,15)
    local function metric(y,title)
        S.text(side,16,y,144,26,title,c.muted,13)
        return S.text(side,154,y,117,26,"",c.ice,14,"RIGHT")
    end
    g.priced=metric(311,tr("Mit Sofortpreis","With buyout"))
    g.items=metric(341,tr("Gegenstände","Distinct items"))
    g.units=metric(371,tr("Stück im AH","Units listed"))
    S.fill(side,16,410,255,1,c.line)
    g.selected=S.text(side,16,419,255,38,"",c.muted,12)
    S.button(side,16,474,255,30,tr("Zur Herstellung","Go to crafting"),function() choose(1) end,"active")

    -- The AH layout shares search, filters, selected row, graph and pagination.
    -- Only its action bar differs. Both scan buttons use the very same request.
    local d={bar=S.frame(f,0,0,800,538)}
    g.dock=d
    d.start=S.button(d.bar,68,31,149,27,"",requestScan,"gold",tip)
    local info=S.frame(d.bar,225,24,280,39)
    info:EnableMouse(true)
    d.state=S.text(info,0,1,280,19,"",c.gold,13,"CENTER")
    d.stamp=S.text(info,0,19,280,17,"",c.muted,11,"CENTER")
    d.progress=S.fill(info,0,36,1,2,c.green)
    S.tip(info,function()
        return g.note:GetText().."\n"..tr("Letzter Vollscan   ","Last full scan   ")..g.stamp:GetText()..
            "\n"..tr("Mit Sofortpreis   ","With buyout   ")..g.priced:GetText()..
            "\n"..tr("Gegenstände   ","Distinct items   ")..g.items:GetText()..
            "\n"..tr("Stück im AH   ","Units listed   ")..g.units:GetText()
    end)
    d.expand=S.button(d.bar,19,502,140,26,tr("CI öffnen","Open CI"),function()
        A.returnFromScanner()
    end,"plain",tr("Zum Crafting-Intelligence-Hauptfenster wechseln","Return to the Crafting Intelligence window"))
    d.bar:Hide()
end
function A.updateScanner()
    if not controls.scanner or A.view~=16 or not A.window:IsShown() then return end
    local g=controls.scanner
    local mode,wait,err,job,last=A.nativeStatus(A.p)
    -- An incompatible client blocks every change, including a scan request.
    -- Do not offer the market dialog, which would refuse to open or save.
    if A.p and A.p.incompatible then mode,err,job="version","locked",nil end
    -- A progress update is independent of the list and the price graph.
    -- When idle even the labels need painting only if their values changed.
    local stamp=last and scanTime(last.at)
    local index=job and job.index
    local shownWait=mode=="cooldown" and wait
    if g.mode==mode and g.wait==shownWait and g.error==err and g.last==last and
        g.stampText==stamp and g.job==job and g.index==index then return end
    g.mode,g.wait,g.error,g.last,g.stampText,g.job,g.index=mode,shownWait,err,last,stamp,job,index
    local status=scanCopy[mode]
    local active=mode=="ready" or mode=="market"
    local working=mode=="reading" or mode=="waiting"
    if mode=="cooldown" then status=status..string.format("%02d:%02d",floor(wait/60),wait%60) end
    if job then status=status.."   "..floor(job.index*100/job.size).."%" end
    local tint=mode=="ready" and c.green or working and c.ice or c.gold
    ft(g.state,status,tint)
    show(g.progress,working or last~=nil)
    g.progress:SetWidth(job and max(1,255*job.index/job.size) or working and 2 or 255)
    local label=mode=="version" and tr("Version prüfen","Check version")
        or mode=="market" and tr("Markt einrichten","Set up market") or working and
        tr("Scan läuft …","Scanning…") or tr("Vollscan starten","Start full scan")
    local d=g.dock
    for _,button in ipairs({g.start,d.start}) do
        button:Style(active and "gold" or "plain")
        button:Label(label)
        button:SetEnabled(active) button:SetAlpha(active and 1 or .7)
    end
    local expired=last and time()-last.at>=86400
    local note=err and scanCopy[err] or working and tr("Bitte das Auktionshaus geöffnet lassen.","Please keep the auction house open.")
        or expired and tr("Die Preise sind älter als 24 Stunden. Bitte neu scannen.","Prices are over 24 hours old. Please scan again.")
        or tr("Crafting Intelligence speichert die günstigsten Sofortpreise pro Stück. Zwischen Scans liegen 15 Minuten.",
            "Crafting Intelligence saves the lowest buyout per unit. Allow 15 minutes between scans.")
    ft(g.note,note,err and c.red or expired and c.gold or c.muted)
    ft(g.stamp,stamp or tr("Noch kein Scan","No scan yet"))
    ft(d.state,status,tint)
    ft(d.stamp,err and scanCopy[err] or working and note or last and
        tr("Vollscan   ","Full scan   ")..g.stamp:GetText() or g.stamp:GetText(),err and c.red or c.muted)
    show(d.progress,working)
    d.progress:SetWidth(job and max(1,280*job.index/job.size) or 2)
    ft(g.items,A.formatQuantity(last and last.count))
    ft(g.priced,A.formatQuantity(last and last.priced))
    ft(g.units,A.formatQuantity(last and last.total))
    ft(g.subtitle,last and not expired and tr("Preisverlauf","Price history")
        or expired and tr("Scan abgelaufen","Scan expired") or tr("Direkt aus dem AH","Direct from the AH"))
end
local pageSize=0
local tableWidth,dockWidth=939,761
local centerInset=(tableWidth-dockWidth)/2
local cols={0,246,376,506,638,724,842,tableWidth}
local historyCols={0,320,460,550,743,tableWidth}
local scanCols={0,342,508,669,799,tableWidth}
local dockCols={0,254,394,526,640,dockWidth}
local chart={days=7,buttons={},pool={}}
local priceChart={days=7,buttons={},pool={},isPrice=true}
local function move(widget,parent,x,y,w,h)
    widget:ClearAllPoints()
    S.place(widget,parent,x,y,w,h)
end
local function stamp(at)
    return date and date("%d.%m. %H:%M",at) or age(time()-at)
end
local painter,plotArea,buildPrices,drawPrices=A.chartKit(S,c,fmtMoney,pct,signed,stamp)
local function pricePanel(f)
    controls.priceChart=priceChart
    buildPrices(f,priceChart,17+centerInset,178)
end
local function renderPrices(row)
    drawPrices(priceChart,row,A.view==16 and row~=nil and not state.hideTrend)
end
-- The last measured balance carries forward until a change is observed.
-- Never extend the graph to before the first measurement.
local function renderGold(p)
    local g=chart
    local allChars=A.journalScope~="char"
    for days,b in pairs(g.buttons) do b:Style(days==g.days and "active" or "plain") end
    if g.scopeButtons then
        g.scopeButtons.all:Style(allChars and "active" or "plain")
        g.scopeButtons.char:Style(not allChars and "active" or "plain")
    end
    if g.balanceLabel then
        ft(g.balanceLabel,allChars and tr("Gesamtgold","Total gold") or tr("Goldstand","Gold balance"),c.muted)
    end
    local draw=painter(g)
    local history,currentGold
    if allChars and A.accountGoldHistory then
        history,currentGold=A.accountGoldHistory(p)
    else
        history=p.goldHistory or {}
        currentGold=p.gold
    end
    local now=time()
    local cutoff=now-g.days*86400
    local first,last=1,#history
    while first<last and history[first+1].at<=cutoff do first=first+1 end
    g.history,g.first=history,first
    local a,b=history[first],history[last]
    local delta=a and b.gold-a.gold
    ft(g.current,fmtMoney(currentGold~=nil and currentGold or (b and b.gold)),c.gold)
    ft(g.delta,fmtMoney(delta,true),signed(delta))
    local trend=last>first
    show(g.empty,not trend) show(g.plot,trend)
    if not trend then
        ft(g.empty,not a and tr("Noch kein Goldstand erfasst.","No balance recorded yet.") or
            first>1 and tr("Keine Goldänderung im gewählten Zeitraum.","No balance changes in this period.") or
            tr("Startwert gespeichert. Der Verlauf erscheint bei der nächsten Goldänderung.",
               "Starting balance saved. The graph will appear after your next balance change."))
        return
    end
    g.start,g.finish=max(cutoff,a.at),now
    local duration=max(1,now-g.start)
    local low,high=a.gold,a.gold
    -- One step per six screen units at most. Preserve brief peaks and
    -- troughs within each interval even when many events share a pixel.
    local bins={}
    for i=first,last do
        local e=history[i]
        low,high=min(low,e.gold),max(high,e.gold)
        local x=6*floor(max(0,e.at-g.start)*100/duration)
        local bin=bins[#bins]
        if not bin or bin.x~=x then
            bin={x=x,low=e.gold,high=e.gold}
            bins[#bins+1]=bin
        end
        bin.gold=e.gold
        bin.low,bin.high=min(bin.low,e.gold),max(bin.high,e.gold)
    end
    ft(g.low,fmtMoney(low)) ft(g.high,fmtMoney(high))
    ft(g.from,stamp(g.start)) ft(g.to,stamp(now))
    ft(g.middle,stamp(g.start+floor(duration/2)))
    local function y(v)
        return high==low and 49 or 7+floor(84*(high-v)/(high-low)+.5)
    end
    local prev=a.gold
    for i,bin in ipairs(bins) do
        local width=(bins[i+1] and bins[i+1].x or 600)-bin.x
        local top=y(bin.gold)
        if width>0 then
            draw(bin.x,top+2,width,99-top,g.fill)
            draw(bin.x,top,width,2,c.gold)
        end
        local highY,lowY=y(max(prev,bin.high)),y(min(prev,bin.low))
        if lowY>highY then draw(bin.x,highY,2,lowY-highY+2,c.gold) end
        prev=bin.gold
    end
    draw(597,y(b.gold)-2,6,6,c.gold)
end
local function goldPanel(f)
    local g=chart
    controls.goldChart=g
    g.group=S.frame(f,17,130,tableWidth,219)
    g.scopeButtons={
        all=S.button(g.group,304,0,124,34,tr("Alle Chars","All chars"),function()
            if A.journalScope=="char" then A.journalScope="all" A.refresh() end
        end,"segment"),
        char=S.button(g.group,428,0,124,34,tr("Aktiver Char","This char"),function()
            if A.journalScope~="char" then A.journalScope="char" A.refresh() end
        end,"segment"),
    }
    for i,days in ipairs({1,7,30}) do
        local label=days==1 and "24 h" or days..tr(" Tage"," days")
        g.buttons[days]=S.button(g.group,tableWidth-258+(i-1)*86,0,86,34,label,function()
            g.days=days renderGold(A.p)
        end,"segment")
    end
    local panel=S.inset(g.group,0,48,tableWidth,171)
    g.balanceLabel=S.text(panel,16,6,126,29,tr("Gesamtgold","Total gold"),c.muted,14)
    g.current=S.text(panel,147,6,225,29,"",c.gold,17)
    S.text(panel,553,6,175,29,tr("Veränderung","Net change"),c.muted,13,"RIGHT")
    g.delta=S.text(panel,730,6,192,29,"",c.text,15,"RIGHT")
    -- Keep the shared chart canvas and its timed hover positions in sync.
    local area=S.frame(panel,centerInset,0,dockWidth,171)
    plotArea(g,area)
end
local function tableLayout(compact,force)
    local crafting=A.view==1
    local rows=crafting and 9 or compact and 4 or 8
    if rows==pageSize and not force then return end
    pageSize=rows
    local shift=(8-rows)*45
    local dock=S.auctionDocked()
    show(controls.title,not crafting and not dock)
    local search=controls.search
    local searchWidth=crafting and craftingSearchWidth or 288
    move(search.host,A.window,dock and 19 or 17,dock and 63 or crafting and craftingTop or 130,searchWidth,34)
    search.host.edge:SetWidth(searchWidth)
    search.host.surface:SetWidth(searchWidth-2)
    search:SetWidth(searchWidth-2)
    search.placeholder:SetWidth(searchWidth-37)
    move(controls.clearSearch,search.host,searchWidth-31,2,28,30)
    local width=dock and dockWidth or tableWidth
    local inset=dock and 0 or centerInset
    move(controls.tableFrame,A.window,dock and 19 or 17,(dock and 101 or 178)+shift,width,395-shift)
    controls.headerFill:SetWidth(width)
    for _,b in ipairs(controls.rows) do b:SetWidth(width) end
    local empty=controls.empty
    empty:SetSize(width,359-shift)
    empty.edge:SetSize(width,359-shift)
    empty.surface:SetSize(width-2,357-shift)
    move(controls.emptyMark,empty,361+inset,44,39,42)
    show(controls.emptyMark,not compact)
    move(controls.emptyHeading,empty,114+inset,compact and 12 or 102,533,30)
    move(controls.emptyReason,empty,136+inset,compact and 44 or 136,489,compact and 78 or 98)
    move(controls.emptyAction,empty,267+inset,compact and 128 or 250,227,35)
end
local quantity=A.formatQuantity
local function dailyLabel(source)
    if source=="manual" then return tr("Median 7 T.","7d median") end
    if source then return tr("Region Ø","Region avg") end
    return ""
end
local function numeric(row,j)
    if j==6 then return row.figures and row.figures.sold end
    if j==7 then return row.figures and row.figures.qty end
    if row.sort and row.sort[j]~=nil then return row.sort[j] end
    if type(row[j])=="number" then return row[j] end
    if A.view==12 and j==4 then return A.p.bankTime and time()-A.p.bankTime end
    return nil
end
local function cellValue(row,j)
    local n=numeric(row,j)
    local v=row.quote
    if row.scanItem then
        if j==2 then return fmtMoney(n),n and c.gold or c.dim end
        if j==3 then return fmtMoney(n,true),signed(n) end
        return quantity(n),j==5 and c.ice or c.muted
    end
    if j==6 then return quantity(n),n and c.ice or c.dim end
    if j==7 then
        local partial=row.figures and row.figures.partial
        return (partial and "≥" or "")..quantity(n),partial and c.gold or n and c.text or c.dim
    end
    if A.view==12 and j==4 then return age(n),c.muted end
    if A.view==9 and row.entry then
        if j==4 then return fmtMoney(row.entry.revenue),c.text end
        if j==5 then return fmtMoney(row.entry.profit,true),signed(row.entry.profit) end
    end
    if v then
        if j==4 then return fmtMoney(v.profit,true),signed(v.profit) end
        if j==5 then return pct(v.roi),signed(v.roi) end
        if j==2 or j==3 then return fmtMoney(n),n and c.text or c.dim end
    end
    if row.recipe and j==2 and row.cost then return fmtMoney(row.cost),c.text end
    return text(row[j]),c.muted
end
local function heading(j)
    local fields=A.views[A.view]
    if j==6 then return tr("Absatz/Tag (AH)","Sold/day (AH)") end
    if j==7 then return tr("Im AH","In AH") end
    if j==1 then return fields[2] end
    if A.view==9 and j==5 then return tr("Ertrag","Profit") end
    return fields[j+1]
end
local function scroll(dir)
    state.offset=min(max(0,#state.list-pageSize),max(0,state.offset-dir))
    redraw()
end
local function results(f)
    local tableFrame=S.frame(f,17,178,tableWidth,395)
    controls.tableFrame=tableFrame
    local backdrop=S.atlas(tableFrame,"auctionhouse-background-index","BACKGROUND",0,0,tableWidth,395)
    if backdrop then
        backdrop:ClearAllPoints()
        backdrop:SetAllPoints(tableFrame)
        backdrop:SetAlpha(.35)
    end
    controls.headerFill=S.fill(tableFrame,0,0,tableWidth,33,c.panel,"BORDER")
    tableFrame:EnableMouseWheel(true)
    tableFrame:SetScript("OnMouseWheel",function(_,d) scroll(d) end)
    for j=1,7 do
        local w=cols[j+1]-cols[j]
        local h=S.place(S.widget("Button",nil,tableFrame,"ColumnDisplayButtonShortTemplate"),tableFrame,cols[j],7,w,19)
        for _,piece in ipairs({h.Left,h.Middle,h.Right}) do
            if type(piece)~="function" then piece:SetAlpha(.25) end
        end
        h.caption=S.text(h,j==1 and 13 or 1,0,w-13,19,"",c.muted,12,j==1 and "LEFT" or "RIGHT")
        h.ascending=S.frame(h,w-10,8,7,4)
        h.descending=S.frame(h,w-10,8,7,4)
        for y=0,3 do
            S.fill(h.ascending,y,3-y,7-2*y,1,c.gold)
            S.fill(h.descending,y,y,7-2*y,1,c.gold)
        end
        h:SetScript("OnClick",function()
            if state.sort==j then state.desc=not state.desc else state.sort=j state.desc=j~=1 end
            state.offset=0 state.key=nil
            if A.view==16 then A.refresh() else updateList() end
        end)
        h:SetScript("OnEnter",function(self)
            S.tint(self.caption,c.gold)
            if A.view==16 and j==3 then
                S.hover(self,tr("Änderung des Stückpreises seit dem vorherigen CI-Scan. — bedeutet, dass ein Vergleichspreis fehlt.",
                    "Change per unit since the previous CI scan. — means no comparison is available."))
            elseif j==6 then
                S.hover(self,tr("Verkaufte Stück pro Tag. Region Ø gilt pro AH. Der 7-Tage-Median stammt aus eigenen Marktnachweisen. — bedeutet unbekannt.",
                                "Units sold daily. Regional averages are per AH. The 7-day median uses your market records. — means unknown."))
            elseif j==7 then
                S.hover(self,tr("Der letzte CI-Vollscan bleibt gespeichert. Suchergebnisse gelten eine Stunde. ≥ kennzeichnet eine Teilmenge.",
                                "Crafting Intelligence saves counts from the last full scan. Search results last one hour. ≥ marks a partial count."))
            else S.hover(self,heading(j).." || "..tr("Sortieren","Sort")) end
        end)
        h:SetScript("OnLeave",function(self)
            GameTooltip:Hide() S.tint(self.caption,j==state.sort and c.gold or c.muted)
        end)
        controls.headers[j]=h
    end
    for i=1,9 do
        local b=S.frame(tableFrame,0,34+(i-1)*45,tableWidth,44,"Button")
        S.row(b,tableWidth,44,i)
        b.portrait=S.portrait(b,11,6,32)
        b.star=A.watchStar(b,function()
            local row=b.row
            if A.view~=16 or not row or not row.scanItem or not b:IsShown() then return end
            local on=not row.tracked
            local ok,err=A.setTracked(A.p,row.item,on)
            if not ok then
                local message=err=="limit" and tr("Merkliste voll (100 Artikel)","Watchlist full (100 items)")
                    or tr("Bitte neu scannen.","Please scan again.")
                ft(controls.scanner.selected,message,c.gold)
                S.hover(b.star,message)
                return
            end
            row.tracked=on
            if not on and state.scanFilter==4 and state.key==row.key then state.key=nil end
            updateList()
        end)
        b.star:Hide()
        b.cells={S.text(b,53,3,141,20,"",c.text,13)}
        b.subtitle=S.text(b,53,22,141,17,"",c.dim,11)
        for j=2,7 do
            b.cells[j]=S.text(b,cols[j]+3,0,cols[j+1]-cols[j]-15,44,"",c.text,13,"RIGHT")
            b.cells[j]:SetWordWrap(false)
        end
        b.soldSource=S.text(b,cols[6]+3,22,cols[7]-cols[6]-15,17,"",c.dim,11,"RIGHT")
        b.supplyAge=S.text(b,cols[7]+3,22,cols[8]-cols[7]-15,17,"",c.dim,11,"RIGHT")
        function b:Paint(hover)
            local active=state.selected==state.offset+i
            self:HighlightRow(active,hover)
            S.tint(self.cells[1],active and c.gold or c.text)
        end
        b:SetScript("OnClick",function() selectRow(state.offset+i) end)
        b:RegisterForClicks("LeftButtonUp")
        b:SetScript("OnEnter",function(self) self:Paint(true) itemTip(self,self.row) end)
        b:SetScript("OnLeave",function(self) self:Paint(false) GameTooltip:Hide() end)
        b:EnableMouseWheel(true)
        b:SetScript("OnMouseWheel",function(_,d) scroll(d) end)
        controls.rows[i]=b
    end
    local empty=S.box(tableFrame,0,34,tableWidth,359,c.panel,c.rule)
    controls.empty=empty
    controls.emptyMark=S.frame(empty,361+centerInset,44,39,42)
    S.glyph(controls.emptyMark,0,0,"brand",3)
    controls.emptyHeading=S.text(empty,114+centerInset,102,533,30,"",c.text,20,"CENTER")
    controls.emptyReason=S.text(empty,136+centerInset,136,489,98,"",c.muted,14,"CENTER")
    controls.emptyAction=S.button(empty,267+centerInset,250,227,35,"",function()
        local action=state.emptyAction
        if action then action() end
    end,"gold")
    controls.range=S.text(f,17,578,430,32,"",c.muted,12)
    controls.prev=S.button(f,779,579,33,29,"<",function() scroll(pageSize) end,"plain",tr("Vorherige Zeilen","Previous rows"))
    controls.pages=S.text(f,815,579,103,29,"",c.muted,12,"CENTER")
    controls.next=S.button(f,923,579,33,29,">",function() scroll(-pageSize) end,"plain",tr("Nächste Zeilen","Next rows"))
end
local function setEmpty(title,reason,label,action)
    controls.empty:Show()
    ft(controls.emptyHeading,title)
    ft(controls.emptyReason,reason)
    show(controls.emptyAction,action~=nil)
    controls.emptyAction:Label(label)
    state.emptyAction=action
end
local function noResults()
    local p=A.p
    local view=A.view
    local scanTitle=controls.scan.label:GetText()
    if state.error then
        setEmpty(tr("Keine Auswertung","Analysis unavailable"),state.error,tr("Diagnose","Diagnostics"),function() modal("diag") end)
    elseif state.loading then
        setEmpty(tr("Berechnung läuft","Calculating"),tr("Die Preise werden verglichen.","Comparing prices."))
    elseif state.search~="" then
        setEmpty(tr("Keine Treffer","No matches"),tr("Versuche einen anderen Namen oder eine Item-ID.","Try another name or an item ID."),
            tr("Suche löschen","Clear search"),function() controls.search:SetText("") end)
    elseif view==16 then
        if state.scanFilter==4 then
            setEmpty(tr("Deine Merkliste ist leer","Your watchlist is empty"),
                tr("Klicke in der Scanliste auf den Stern vor einem Gegenstand.",
                    "Click the star next to an item in the scan results."),
                tr("Alle anzeigen","Show all items"),function() state.scanFilter=1 updateList() end)
        elseif A.nativeSnapshot(p) then
            setEmpty(tr("Keine passenden Angebote","No matching auctions"),
                tr("Scanne deine erlernten Berufe oder zeige alle Gegenstände im AH an.",
                   "Scan your learned professions or show all items at the AH."),
                tr("Alle anzeigen","Show all items"),function() state.scanFilter=1 updateList() end)
        else
            setEmpty(tr("Dein Auktionshaus","Your auction house"),
                tr("Starte am Fraktions-AH einen Vollscan. Hier siehst du danach die Preise und Mengen für Produkte und Materialien.",
                   "Start a full scan at your faction AH. You can then look up prices and quantities for your products and materials here."))
        end
    elseif view==1 and p and not next(p.recipes) then
        setEmpty(tr("Erste Schritte","Getting started"),A.startupHint(true,state.profile and state.profile.needsAuctionScan),
            scanTitle,scanAgain)
    elseif p and not p.market and view==1 then
        setEmpty(tr("Auktionshaus auswählen","Choose auction house"),
            tr("Bestätige deinen Regeltyp, das Fraktions-AH und die Verkaufsgebühr für die erste Analyse.",
               "Confirm the ruleset, faction auction house and fee before your first analysis."),
            tr("Markt einrichten","Set up market"),function() modal("market") end)
    elseif view==9 then
        setEmpty(tr("Noch keine Belege","No transactions yet"),
            tr("Öffne im Spiel das Auktionshaus und dein Postfach. Bestätigte Rechnungen und ungeklärte Vorgänge erscheinen hier.",
               "Open the auction house and your mailbox in game to see confirmed invoices and unresolved events here."))
    elseif p and next(p.options) then
        setEmpty(tr("Keine passenden Angebote","No matches"),state.empty,
            tr("Filter zurücksetzen","Clear filters"),function() A.command("reset") end)
    elseif state.prof then
        setEmpty(tr("Beruf ohne Treffer","No matches for this profession"),state.empty,
            tr("Alle Berufe","All professions"),function() state.prof=nil A.refresh() end)
    else
        setEmpty(tr("Keine passenden Daten","No matching data"),state.empty,scanTitle,scanAgain)
    end
end
local function sortValue(row,j)
    if j==1 then
        -- A journal label starts with its reference ("#12 …"). Order such
        -- entries by item name, the journal position breaks any tie.
        local e=row.entry
        if e then return fold(e.title or A.itemLabel(state.profile,e.item)) end
        return fold(rowName(row))
    end
    local n=numeric(row,j)
    if n~=nil then return n end
    if row[j] and row[j]~="?" and row[j]~="?%" then return row[j] end
end
updateList=function()
    local result={}
    local quantities=0
    local total=#state.rows
    if A.view==16 then
        for i,b in ipairs(controls.scanner.filters) do b:Style(state.scanFilter==i and "active" or "plain") end
    end
    if A.view==16 then
        local filter,term=state.scanFilter,state.search
        local tracked=0
        for _,row in ipairs(state.rows) do
            if row.tracked then tracked=tracked+1 end
            -- Pins absent from the scan are accessible only in the watchlist.
            if row.watchOnly and (filter~=4 or not row.tracked) then total=total-1 end
            local match=filter==4 and row.tracked or not row.watchOnly and
                (filter==1 or filter==2 and row.product or filter==3 and row.material)
            if match and term~="" and not row.searchTerm then row.searchTerm=fold(row.term) end
            if match and (term=="" or row.searchTerm:find(term,1,true)) then
                result[#result+1]=row
            end
        end
        controls.scanner.filters[4]:Label(tr("Merkliste","Watchlist")..(tracked>0 and "  "..tracked or ""))
    else
        for i,row in ipairs(state.rows) do
            local s=state.search
            if s=="" or fold(rowName(row)):find(s,1,true) or tostring(row.item or ""):find(s,1,true)
                or tostring(row.id or ""):find(s,1,true)
                or (row.ownerName and fold(row.ownerName):find(s,1,true)) then
                row.index=i
                row.key=tostring(row.id or row.item or i)
                if row.entry then row.key=(row.ownerKey and row.ownerKey..":" or "")..row.entry.id
                elseif A.view==8 then row.key=row.key.."/"..i end
                result[#result+1]=row
                if row.figures and row.figures.qty~=nil then quantities=quantities+1 end
            end
        end
        if state.sort then
            local j=state.sort
            table.sort(result,function(a,b)
                local av,bv=sortValue(a,j),sortValue(b,j)
                if av==bv then return a.index<b.index end
                if av==nil or bv==nil then return bv==nil end
                if type(av)~=type(bv) then return type(av)=="number" end
                if state.desc then return av>bv end
                return av<bv
            end)
        end
    end
    tableLayout(A.view==9 or A.view==16 and #result>0 and not state.hideTrend)
    state.list,state.total=result,total
    state.coverage=not state.loading and #result>0 and A.view~=9 and A.view~=16 and (quantities.."/"..#result) or nil
    state.selected=1
    if state.key then
        for i,row in ipairs(result) do if row.key==state.key then state.selected=i break end end
    end
    state.offset=min(max(0,#result-pageSize),max(0,state.offset))
    if state.selected<=state.offset or state.selected>state.offset+pageSize then state.offset=min(max(0,#result-pageSize),state.selected-1) end
    redraw()
end
selectRow=function(index)
    if not state.list[index] then return end
    state.selected=index state.detailPage=1
    redraw()
end
redraw=function()
    local list=state.list
    if state.selected<=state.offset or state.selected>state.offset+pageSize then
        state.selected=state.offset+1 state.detailPage=1
    end
    local selected=list[state.selected]
    if selected then state.key=selected.key end
    local layout=A.view==16 and (S.auctionDocked() and dockCols or scanCols) or A.view==9 and historyCols or cols
    for j,header in ipairs(controls.headers) do
        local active=j==state.sort
        show(header,j<#layout)
        ft(header.caption,heading(j),active and c.gold or c.muted)
        show(header.ascending,active and not state.desc)
        show(header.descending,active and state.desc)
        if j<#layout and state.layout~=layout then
            local x,w=layout[j],layout[j+1]-layout[j]
            header:ClearAllPoints()
            S.place(header,controls.tableFrame,x,7,w,19)
            header.caption:SetWidth(w-13)
            for _,arrow in ipairs({header.ascending,header.descending}) do
                arrow:ClearAllPoints()
                S.place(arrow,header,w-10,8,7,4)
            end
            if j>1 then
                for _,b in ipairs(controls.rows) do
                    b.cells[j]:ClearAllPoints()
                    S.place(b.cells[j],b,x+3,j>5 and 3 or 0,w-15,j>5 and 20 or 44)
                end
            end
        end
    end
    state.layout=layout
    for i,b in ipairs(controls.rows) do
        local row=i<=pageSize and list[state.offset+i] or nil
        b.row=row
        if row then
            local scan=row.scanItem and A.view==16
            local shift=scan and 26 or 0
            move(b.portrait,b,11+shift,6,32,32)
            move(b.cells[1],b,53+shift,3,layout[2]-55-shift,20)
            move(b.subtitle,b,53+shift,22,layout[2]-55-shift,17)
            b:Show() b:Paint(false) paintIcon(b.portrait,row)
            show(b.star,scan)
            if scan then b.star:SetTracked(row.tracked) end
            ft(b.cells[1],rowName(row))
            ft(b.subtitle,rowSubtitle(row))
            for j=2,7 do
                show(b.cells[j],j<#layout)
                if j<#layout then
                    ft(b.cells[j],cellValue(row,j))
                    if j>5 then S.font(b.cells[j],#b.cells[j]:GetText()>8 and 11 or 13) end
                end
            end
            local f=row.figures or {}
            ft(b.soldSource,dailyLabel(f.source))
            ft(b.supplyAge,f.at and age(time()-f.at) or "")
        else b.star:Hide() b:Hide() end
    end
    if #list==0 then noResults() else controls.empty:Hide() end
    local last=min(#list,state.offset+pageSize)
    ft(controls.range,A.entryRange(state.offset,pageSize,#list,state.total,A.formatQuantity))
    controls.prev:SetEnabled(state.offset>0)
    controls.next:SetEnabled(last<#list)
    controls.prev:SetAlpha(state.offset>0 and 1 or .4)
    controls.next:SetAlpha(last<#list and 1 or .4)
    ft(controls.pages,tr("Blättern","Browse"))
    local pages=state.profile and state.profile.pages or 0
    local paging=not state.loading and not state.error and pages>1 and A.wantsPage()
    show(controls.pager,paging)
    -- Keep recipes and their materials usable when only the AH scan is missing.
    show(controls.priceHint,A.view==1 and not paging and not state.loading and not state.error
        and state.profile and state.profile.needsAuctionScan and (#list>0 or next(A.p.recipes)~=nil))
    if paging then
        local page=A.p.page or 1
        ft(controls.packTitle,tr("Datenpaket  ","Data pack  ")..page.." / "..pages)
        controls.packBack:SetEnabled(page>1)
        controls.packForward:SetEnabled(page<min(300,pages))
        controls.packBack:SetAlpha(page>1 and 1 or .4)
        controls.packForward:SetAlpha(page<min(300,pages) and 1 or .4)
    end
    inspect(selected)
end

-- Recipe rows open their ingredients directly. Non-recipe rows keep their summary.
local function visible(widget)
    if type(widget)~="table" and type(widget)~="userdata" then return false end
    local shown=A.call(widget.IsVisible,widget)
    if shown~=nil then return shown end
    return A.call(widget.IsShown,widget)
end
-- Use the item currently displayed, never a recipe ID or a quantity-prefixed
-- label. An open AH has priority even if the current tab rejects search text.
local function linkItem(self,button)
    local id=self.itemID
    if button~="LeftButton" or not IsShiftKeyDown or not IsShiftKeyDown() or type(id)~="number" or id<=0
        or not A.p or A.p~=A.live or A.p.incompatible or A.view==16
        or not A.window:IsShown() or not visible(self) or A.dialogOpen() then return end
    local title,link=A.call(C_Item and C_Item.GetItemInfo,id)
    local ah=AuctionHouseFrame
    if visible(ah) then
        title=title or (A.items[id] and A.items[id].title)
        if type(title)~="string" or title=="" or title:match("^#%d+$") then
            A.call(C_Item and C_Item.RequestLoadItemDataByID,id)
            return
        end
        local bar=ah.SearchBar
        local box=type(bar)=="table" and bar.SearchBox
        local ok,accepted
        if type(ah.SetSearchText)=="function" then
            ok,accepted=pcall(ah.SetSearchText,ah,title)
        elseif visible(bar) and visible(box) and type(box.SetText)=="function" then
            ok,accepted=pcall(box.SetText,box,title)
        end
        if ok and accepted~=false and visible(box) and type(box.SetFocus)=="function" then
            pcall(box.SetFocus,box)
        end
        return
    end
    local chat=ChatFrameUtil or {}
    local insert=chat.InsertLink or ChatEdit_InsertLink
    if type(insert)~="function" or not A.call(chat.GetActiveWindow or ChatEdit_GetActiveWindow) then return end
    if type(link)=="string" and link~="" then pcall(insert,link)
    else A.call(C_Item and C_Item.RequestLoadItemDataByID,id) end
end
local function changePage(delta)
    state.detailPage=min(state.pageCount,max(1,state.detailPage+delta))
    inspect(state.list[state.selected])
end
-- Both prices are buy prices. A check identifies the lower total for
-- the quantity shown. The AH label always refers to a single unit.
local function checkMark(b,x,y)
    local mark=S.frame(b,x,y,10,10)
    for i=0,3 do S.fill(mark,i,4+i,2,2,c.green) end
    for i=1,5 do S.fill(mark,3+i,7-i,2,2,c.green) end
    mark:Hide()
    return mark
end
local function offerFields(b,y)
    b.bags=S.text(b,48,y,86,20,"",c.dim,11)
    b.bags:SetWordWrap(false)
    b.vendor=S.text(b,61,y,91,20,"",c.muted,11)
    b.vendor:SetWordWrap(false)
    b.vendorCheck=checkMark(b,48,y+5)
    b.price=S.text(b,165,y,83,20,"",c.gold,11,"RIGHT")
    b.price:SetWordWrap(false)
    b.ahLabel=S.text(b,142,y,20,20,"AH",c.dim,11,"RIGHT")
    b.ahCheck=checkMark(b,130,y+5)
    b.offerY=y
end
-- Measure the actual coin textures and localized labels at this UI scale.
local function fieldWidth(field,limit)
    field:SetWidth(240)
    return min(limit,math.ceil(field:GetStringWidth() or limit)+3)
end
local function showOffer(b,id,amount)
    local p=state.profile
    local ah,cost,size,from=A.materialOffer(p,id,amount,state.owner)
    b.buyFrom=from
    local viaAH,viaVendor=from=="ah",from=="vendor"
    ft(b.price,fmtMoney(ah),ah and c.text or c.dim)
    ft(b.ahLabel,"AH",viaAH and c.green or c.dim)
    show(b.ahCheck,viaAH)
    show(b.vendorCheck,viaVendor)
    show(b.vendor,cost~=nil)
    local vendor=tr("Händler","Vendor")
    if cost and size>1 then vendor=vendor.." ×"..size end
    ft(b.vendor,cost and vendor.."  "..fmtMoney(cost) or "",viaVendor and c.green or c.muted)
    ft(b.bags,tr("Tasche  ","Bags  ")..(p.stock[id] or "—"))
    -- Ordinarily both offers share the bottom line. For long prices move
    -- the AH quote to the first line and the bag count below it.
    local width=max(22,fieldWidth(b.price,119))
    local bags=fieldWidth(b.bags,80)
    S.font(b.vendor,11)
    local pack=cost and fieldWidth(b.vendor,176) or 0
    local left=214-width
    local labelStart=viaAH and left or left+12
    local stacked=cost and 61+pack+4>labelStart
    local y=b.offerY
    local ay=stacked and y-21 or y
    move(b.price,b,248-width,ay,width,20)
    move(b.ahLabel,b,224-width,ay,20,20)
    move(b.ahCheck,b,left,ay+5,10,10)
    if cost then
        local room=stacked and 187-bags-4 or labelStart-61-4
        S.font(b.vendor,pack>room and 10 or 11)
        b.vendor:SetWidth(room)
        move(b.bags,b,248-bags,stacked and y or y-21,bags,20)
        b.bags:SetJustifyH("RIGHT")
        b.title:SetWidth((stacked and labelStart or 248-bags)-52)
    else
        move(b.bags,b,48,y,min(left-52,86),20)
        b.bags:SetJustifyH("LEFT")
        b.title:SetWidth(201)
    end
end
-- Each sub-ingredient gets a complete line and its own native item target.
local partHeight=44
local function partButton(b,i)
    local part=S.frame(b,0,53+(i-1)*partHeight,257,partHeight,"Button")
    S.fill(part,8,1,2,partHeight-2,c.line)
    part.icon=S.portrait(part,16,1,23)
    part.qty=S.text(part,5,24,43,17,"",c.muted,11,"CENTER")
    part.qty:SetWordWrap(false)
    part.title=S.text(part,48,0,201,20,"",c.muted,12)
    part.title:SetWordWrap(false)
    offerFields(part,21)
    part:SetScript("OnEnter",function(self)
        if self.itemID then itemTip(self,{item=self.itemID}) end
    end)
    part:SetScript("OnLeave",function() GameTooltip:Hide() end)
    part:SetScript("OnClick",linkItem)
    b.parts[i]=part
    return part
end
local function clearParts(b,n)
    for i=(n or 0)+1,#b.parts do
        local part=b.parts[i]
        part.itemID,part.buyFrom=nil,nil
        part:Hide()
    end
end
local function drawParts(b,entry)
    local extra=entry.height-53
    b:SetHeight(entry.height)
    b.edge:SetHeight(entry.height)
    b.surface:SetHeight(entry.height-2)
    show(b.partLine,extra>0)
    for i=1,entry.count do
        local part=b.parts[i] or partButton(b,i)
        local id=entry.ids[entry.first+i-1]
        part.itemID=id
        local item=A.items[id]
        part.icon:Display(item and item.icon or A.call(C_Item and C_Item.GetItemIconByID,id))
        local amount=entry.parts[id].."×"
        S.font(part.qty,#amount>8 and 8 or #amount>6 and 9 or 11)
        ft(part.qty,amount)
        ft(part.title,A.itemLabel(state.profile,id))
        showOffer(part,id,entry.parts[id])
        part:Show()
    end
    clearParts(b,entry.count)
end
local function inspector(f)
    local side=S.inset(f,972,craftingTop,287,524,"auctionhouse-background-sell-right")
    controls.side=side
    local product=S.frame(side,15,15,259,46,"Button")
    controls.productButton=product
    controls.icon=S.portrait(product,0,1,44)
    -- Keep the stack count above the portrait's fallback art. The original
    -- product button still owns the item tooltip and Shift-click.
    local overlay=S.frame(controls.icon,0,0,44,44)
    overlay:SetFrameLevel((controls.icon:GetFrameLevel() or 0)+2)
    controls.productCount=S.text(overlay,2,12,39,30,"",c.text,14,"RIGHT")
    controls.productCount:SetJustifyV("BOTTOM")
    controls.productCount:SetWordWrap(false)
    controls.productCount:Hide()
    controls.product=S.text(product,55,0,204,24,"",c.text,15)
    controls.caption=S.text(product,55,23,204,21,"",c.muted,12)
    product:SetScript("OnClick",linkItem)
    product:SetScript("OnEnter",function(self) itemTip(self,state.list[state.selected]) end)
    product:SetScript("OnLeave",function() GameTooltip:Hide() end)
    S.fill(side,15,68,257,1,c.line)
    local hero=S.box(side,15,84,257,74,c.elevated,c.line)
    controls.hero=hero
    controls.heroLabel=S.text(hero,13,6,231,23,"",c.muted,12)
    controls.value=S.text(hero,13,28,232,37,"",c.text,22)
    controls.lines={}
    for i=1,7 do
        local y=169+(i-1)*30
        controls.lines[i]={S.text(side,16,y,126,29,"",c.muted,12),S.text(side,139,y,132,29,"",c.text,13,"RIGHT")}
    end
    controls.costInfo=S.frame(side,15,289,257,60)
    controls.costInfo:EnableMouse(true)
    S.tip(controls.costInfo,tr("Kosten enthalten den Wiederbeschaffungswert der Vorräte. Der Bargeldbedarf umfasst nur den erforderlichen Einkauf.",
        "Cost includes replacing stock you already own. Cash required covers only purchases."))
    controls.divider=S.fill(side,16,258,255,1,c.line)
    controls.note=S.text(side,16,418,255,45,"",c.muted,12)
    controls.pageBody=S.frame(side,15,76,257,390)
    controls.pageText=S.text(controls.pageBody,1,1,255,108,"",c.muted,13)
    controls.pageText:SetJustifyV("TOP")
    controls.requirement=S.text(side,16,471,255,43,"",c.gold,12)
    controls.requirement:Hide()
    controls.matHint=S.text(controls.pageBody,1,0,255,44,
        tr("Mengen und Stückpreise der Zutaten.","Ingredient quantities and unit prices."),c.muted,13)
    local bar=S.frame(controls.pageBody,0,4,257,34)
    controls.materialBar=bar
    S.text(bar,2,0,128,34,tr("Herstellungen","Crafts"),c.muted,13)
    controls.materialDown=S.button(bar,137,0,30,34,"-",function() setQuantity(state.qty-1) end)
    controls.materialQty=quantityField(bar,167,0)
    controls.materialUp=S.button(bar,227,0,30,34,"+",function() setQuantity(state.qty+1) end)
    S.tip(controls.materialQty,tr(
        "1 bis 10.000 Herstellvorgänge. Der Haken zeigt den günstigeren Einkauf für die angezeigte Menge. AH je Stück, Händler je Packung.",
        "Enter 1 to 10,000 crafts. The check marks the cheaper source for the quantity shown. AH prices are per item, vendor prices per pack."))
    bar:Hide()
    for i=1,6 do
        local b=S.box(controls.pageBody,0,48+(i-1)*57,257,53,c.elevated,c.rule,"Button")
        b.icon=S.portrait(b,8,10,32)
        b.title=S.text(b,48,4,202,22,"",c.text,13)
        b.title:SetWordWrap(false)
        offerFields(b,26)
        b.parts={}
        b.partLine=S.fill(b,8,50,241,1,c.line)
        b.partLine:Hide()
        b:SetScript("OnClick",linkItem)
        b:SetScript("OnEnter",function(self)
            S.paint(self.surface,c.hover)
            itemTip(self,{[1]=A.itemLabel(state.profile,self.itemID),item=self.itemID})
        end)
        b:SetScript("OnLeave",function(self) GameTooltip:Hide() S.paint(self.surface,c.elevated) end)
        controls.materials[i]=b
    end
    local nav=S.frame(side,15,474,257,34)
    controls.detailNav=nav
    controls.back=S.button(nav,0,0,40,34,"<",function() changePage(-1) end)
    controls.pageNum=S.text(nav,47,0,163,34,"",c.muted,13,"CENTER")
    controls.forward=S.button(nav,217,0,40,34,">",function() changePage(1) end)
    side:EnableMouseWheel(true)
    side:SetScript("OnMouseWheel",function(_,d) if state.pageCount>1 then changePage(-d) end end)
    local intro=S.frame(side,1,1,285,522)
    controls.intro=intro
    S.glyph(intro,16,16,1,3,c.gold)
    controls.introTitle=S.text(intro,53,11,220,35,"",c.text,17)
    controls.steps={}
    for i=1,3 do
        local y=73+(i-1)*109
        local badge=S.box(intro,15,y,25,25,c.selected,c.edge)
        S.text(badge,0,0,25,25,tostring(i),c.gold,13,"CENTER")
        controls.steps[i]={S.text(intro,49,y,224,25,"",c.text,14),S.text(intro,49,y+26,217,72,"",c.muted,13)}
    end
    controls.introMarket=S.button(intro,14,424,257,34,"",function() modal("market") end,"active")
    controls.introHelp=S.button(intro,14,473,257,34,tr("Hilfe öffnen","Open help"),function() modal("help") end)
end
local function guide()
    ft(controls.introTitle,tr("Scan-Tipps","Scan tips"))
    local function step(i,title,body)
        ft(controls.steps[i][1],title) ft(controls.steps[i][2],body)
    end
    controls.introMarket:Label(A.marketLabel(A.p and A.p.market))
    if A.view==9 then
        ft(controls.introTitle,tr("Dein Journal","Your journal"))
        step(1,tr("Goldverlauf","Balance history"),tr("Alle Goldänderungen dieser Figur seit der ersten Messung, auch außerhalb des AH.",
            "All gold changes on this character since tracking began, including changes outside the AH."))
        step(2,tr("Zeitpunkt prüfen","Inspect a balance"),tr("Fahre über die Kurve, um Messzeit und Betrag zu sehen.",
            "Hover over the graph to see the time and balance at each change."))
        step(3,tr("Belege","Transactions"),tr("Der Gewinn eines Verkaufs erscheint erst mit bestätigtem Beleg und bekanntem Einstand.",
            "Profit appears once a sale is confirmed and the cost is known."))
        return
    end
    step(1,tr("Mehrere Berufe","Multiple professions"),tr("Klicke für jeden weiteren Beruf auf „Weiter“. Crafting Intelligence liest die sichtbaren Rezepte.",
        "Click Next for each additional profession. Crafting Intelligence reads the visible recipes."))
    step(2,tr("AH-Profil","Auction house profile"),tr("Prüfe Regeltyp, Fraktions-AH und Verkaufsgebühr.","Check the ruleset, faction auction house and sale fee."))
    if state.profile and not state.profile.needsAuctionScan then
        step(3,tr("Preise verfügbar","Prices available"),tr("Crafting Intelligence nutzt die vorhandenen Preise für deine Rezepte.",
            "Crafting Intelligence uses the available prices for your recipes."))
    else
        step(3,tr("Beim Vollscan","During a full scan"),tr("Lass das Auktionshaus bis zum Abschluss des Scans geöffnet.",
            "Keep the auction house open until the scan finishes."))
    end
end
local function paginate(n)
    state.pageCount=max(1,n)
    state.detailPage=min(state.detailPage,state.pageCount)
    show(controls.detailNav,n>1)
    ft(controls.pageNum,state.detailPage.."  /  "..n)
    controls.back:SetEnabled(state.detailPage>1)
    controls.forward:SetEnabled(state.detailPage<n)
    controls.back:SetAlpha(state.detailPage>1 and 1 or .4)
    controls.forward:SetAlpha(state.detailPage<n and 1 or .4)
end
local function requirement(missing)
    local names={}
    for _,name in ipairs(missing) do
        if name~="" and name~="?" and name~=tr("Gesperrt","Disabled") then names[#names+1]=name end
    end
    if #names>0 then return tr("Fehlte beim letzten Scan","Missing at last scan")..A.fieldSeparator..table.concat(names,", ") end
    return tr("Voraussetzung im Beruf prüfen und erneut scannen.","Check profession requirements and scan again.")
end
-- Pack a material and its ingredients together. Six ordinary rows still
-- fit. Very large recipes repeat the parent on the continuation page.
local function materialPages(row,inputs,ids,runs,reserve)
    local pages={{}}
    local perPage=#controls.materials
    local space=perPage*57-(reserve or 0)
    local maxParts=floor((space-57)/partHeight)
    local used=0
    for _,id in ipairs(ids) do
        local amount=inputs[id]*runs
        local parts=A.view==1 and A.componentParts(state.profile.componentIndex,row,id,amount)
        local keys=parts and A.calc.keys(parts) or {}
        for first=1,max(1,#keys),maxParts do
            local n=min(maxParts,#keys-first+1)
            local height=53+n*partHeight
            if used+height+4>space then
                pages[#pages+1]={}
                used=0
            end
            local page=pages[#pages]
            page[#page+1]={id=id,amount=amount,parts=parts,ids=keys,first=first,count=n,y=48+used,height=height}
            used=used+height+4
        end
    end
    return pages
end
local function productCount(recipe,runs)
    local label=controls.productCount
    local low=recipe and (recipe.yield or recipe.min)
    local high=recipe and (recipe.yield or recipe.max)
    if not (recipe and recipe.output and A.calc.int(low) and A.calc.int(high)
        and high>=low and high>0 and A.calc.int(high*runs)) then
        ft(label,"")
        label:Hide()
        return
    end
    local text=tostring(low*runs)
    local width=#text
    if low~=high then
        local last=tostring(high*runs)
        if #text+#last+1>5 then
            width=max(#text+1,#last)
            text=text.."-\n"..last
        else
            text=text.."-"..last
            width=#text
        end
    end
    if STANDARD_TEXT_FONT then
        label:SetFont(STANDARD_TEXT_FONT,min(14,max(8,floor(58/width))),"OUTLINE")
    end
    ft(label,text)
    label:Show()
end
local function materials(row)
    local inputs=row.recipe and row.recipe.inputs or {}
    local ids=A.calc.keys(inputs)
    local p=state.profile
    local editable=A.view~=8 and #ids>0
    local missing=row.quote and row.quote.missing
    local runs=editable and state.qty or row.quote and row.quote.crafts or state.qty
    productCount(row.recipe,runs)
    local pages=materialPages(row,inputs,ids,runs)
    -- Reserve room above the page buttons when a locked recipe spans multiple pages.
    if missing and #pages>1 then pages=materialPages(row,inputs,ids,runs,42) end
    paginate(#pages)
    show(controls.materialBar,editable)
    if not editable then controls.materialQty:ClearFocus() end
    show(controls.matHint,not editable and #ids>0)
    show(controls.pageText,#ids==0)
    show(controls.requirement,missing~=nil)
    if missing then
        local multi=state.pageCount>1
        move(controls.requirement,controls.side,16,multi and 431 or 471,255,multi and 38 or 43)
        ft(controls.requirement,requirement(missing))
    end
    if #ids==0 then
        ft(controls.pageText,tr("Für diesen Eintrag sind keine Zutaten hinterlegt.","No ingredients recorded for this entry."))
    end
    for i,b in ipairs(controls.materials) do
        local entry=pages[state.detailPage][i]
        local id=entry and entry.id
        b.itemID=id
        show(b,id~=nil)
        if id then
            if b.pageY~=entry.y then
                b.pageY=entry.y
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT",controls.pageBody,"TOPLEFT",0,-entry.y)
            end
            paintIcon(b.icon,{item=id})
            ft(b.title,entry.amount.."×  "..A.itemLabel(p,id))
            showOffer(b,id,entry.amount)
            drawParts(b,entry)
        else b.buyFrom=nil clearParts(b) end
    end
end
-- A merchant changes only the visible advice, not the auction snapshot.
function A.onSupplyChanged(p)
    if A.view~=1 or state.owner~=p or not A.window or not A.window:IsShown() then return end
    local row=state.list[state.selected]
    if row and row.recipe then materials(row) end
end
local function outcome(row)
    local p=state.profile
    local v=row.quote or {}
    local function line(i,key,value,color)
        ft(controls.lines[i][1],key) ft(controls.lines[i][2],value,color or c.text)
    end
    local function hero(label,value,n)
        ft(controls.heroLabel,label)
        -- Coin textures make the byte length meaningless. Measure the
        -- rendered amount and shrink only when it would not fit.
        S.font(controls.value,22)
        ft(controls.value,value,signed(n))
        local width=controls.value:GetStringWidth()
        if type(width)=="number" and width>232 then S.font(controls.value,16) end
        S.paint(controls.hero.surface,not n and c.elevated or n>=0 and c.positive or c.negative)
    end
    for i=1,7 do line(i,"","") end
    show(controls.divider,A.view~=12)
    local price=p.prices[row.item]
    if row.entry then
        local e=row.entry
        hero(tr("Realisierter Gewinn","Realized profit"),fmtMoney(e.profit,true),e.profit)
        line(1,tr("Art","Kind"),row[2])
        line(2,tr("Stückzahl","Quantity"),text(row[3]))
        line(3,tr("Alter","Age"),age(e.at and time()-e.at))
        line(4,tr("Umsatz","Gross"),fmtMoney(e.gross))
        line(5,tr("Gebühr","Fee"),fmtMoney(e.fee))
        line(6,tr("Erlös","Revenue"),fmtMoney(e.revenue))
        line(7,tr("Einstand","Cost"),fmtMoney(e.cost))
        ft(controls.note,e.confirmed and tr("Beleg bestätigt","Invoice confirmed") or tr("Beleg noch ungeklärt","Invoice unresolved"),c.muted)
    elseif A.view==12 or A.view==7 then
        hero(tr("Stückpreis","Unit price"),fmtMoney(price),price)
        for i=2,5 do line(i-1,heading(i),text(row[i])) end
        if state.batch then
            line(6,tr("Einkauf gesamt","Total cash"),fmtMoney(state.batch.cash))
            line(7,tr("Plangewinn","Plan profit"),fmtMoney(state.batch.profit,true),signed(state.batch.profit))
        end
        ft(controls.note,state.summary,c.muted)
    else
        local roi=v.roi and (A.fieldSeparator..pct(v.roi).." ROI") or ""
        local title=v.missing and tr("Möglicher Gewinn","Potential profit") or tr("Gewinn","Profit")
        hero(title..roi,fmtMoney(v.profit,true),v.profit)
        line(1,tr("Umsatz","Gross")..(v.units and ("  ×"..v.units) or ""),fmtMoney(v.gross))
        line(2,tr("AH-Gebühr","AH cut"),fmtMoney(v.fee and -v.fee))
        line(3,tr("Kautionsverlust","Deposit lost"),fmtMoney(v.lost and -v.lost))
        line(4,tr("Nettoerlös","Net revenue"),fmtMoney(v.net))
        local cost=v.cost or row.cost
        line(5,tr("Kosten","Cost"),fmtMoney(cost and -cost))
        line(6,tr("Bargeldbedarf","Cash required"),fmtMoney(v.cash))
        line(7,tr("Kostendeckung/Stk.","Break-even/unit"),fmtMoney(v.breakEven),c.gold)
        if not p.market then
            ft(controls.note,tr("Bestätige für die Berechnung zuerst dein Auktionshaus.","Confirm the auction house to see your results."),c.gold)
        elseif v.reason then
            ft(controls.note,A.reason(v.reason),c.gold)
        elseif state.batch then
            ft(controls.note,tr("Plangewinn gesamt  ","Total plan profit  ")..fmtMoney(state.batch.profit,true),c.muted)
        else
            ft(controls.note,tr("Gewinn bei 5% Preisrückgang  ","Profit if price drops 5%  ")..fmtMoney(v.drop5,true),c.muted)
        end
    end
end
inspect=function(row)
    show(controls.side,A.view~=16)
    controls.productButton.itemID=row and row.item
    show(controls.productButton,row and A.view~=16)
    local recipe=row and row.recipe and A.view~=16
    state.pageCount=1
    if not recipe then
        productCount(nil)
        controls.materialQty:ClearFocus()
        controls.materialBar:Hide()
        controls.requirement:Hide()
        for _,b in ipairs(controls.materials) do b.itemID,b.buyFrom=nil,nil clearParts(b) b:Hide() end
    end
    renderPrices(row)
    if A.view==16 then
        local g=controls.scanner
        show(g.toggle,row)
        g.toggle:Label(state.hideTrend and tr("Verlauf ein","Show chart") or tr("Verlauf aus","Hide chart"))
        g.toggle:Style(state.hideTrend and "plain" or "active")
        local label=""
        if row then
            label=row.watchOnly and (row.expired and tr("Keine aktuellen Daten","No recent data") or tr("Zuletzt nicht angeboten","Not listed in last scan"))
                or row[2] and tr("Vorheriger Preis   ","Previous price   ")..fmtMoney(row[3] and row[2]-row[3])
                or tr("Nur Gebote, kein Sofortkauf","Bids only, no buyout")
        end
        ft(g.selected,label,c.muted)
        return
    end
    local result=row and not recipe
    show(controls.intro,not row)
    show(controls.icon,row) show(controls.product,row) show(controls.caption,row)
    show(controls.pageBody,recipe)
    show(controls.detailNav,false)
    for _,widget in ipairs({controls.hero,controls.divider,controls.note}) do show(widget,result) end
    for _,pair in ipairs(controls.lines) do show(pair[1],result) show(pair[2],result) end
    show(controls.costInfo,result and not row.entry and A.view~=7 and A.view~=12)
    if not row then guide() return end
    paintIcon(controls.icon,row)
    ft(controls.product,rowName(row))
    local id=row.item
    local src=state.profile.source[id]
    local sub=row.entry and row[2] or A.view==5 and tr("Händlerankauf","Vendor price") or src and provenance(src) or tr("Preis offen","Unpriced")
    ft(controls.caption,(id and "#"..id..A.fieldSeparator or "")..sub)
    if recipe then materials(row) else outcome(row) end
end

-- The 800 x 538 AH has enough space for the full-width table and the plot
-- at their normal text size. Keep the independent window's zoom untouched.
function A.auctionLayoutChanged(docked)
    local f,g=A.window,controls.scanner
    S.shellTitle(f,docked)
    for _,part in ipairs({controls.header,controls.footer}) do
        show(part,not docked)
    end
    show(g.side,A.view==16 and not docked)
    show(g.subtitle,A.view==16 and not docked)
    show(g.dock.bar,docked)
    local x,y=docked and 19 or 17,docked and 63 or 130
    move(g.filtersFrame,f,docked and 317 or 493,y,463,34)
    move(g.toggle,f,docked and 651 or 826,docked and 31 or 83,130,27)
    move(priceChart.group,f,docked and x or x+centerInset,docked and 101 or 178,dockWidth,171)
    local pageY=docked and 501 or 579
    local right=x+(docked and dockWidth or tableWidth)
    move(controls.range,f,docked and 320 or x,pageY,docked and 276 or 430,29)
    move(controls.prev,f,right-177,pageY,33,29)
    move(controls.pages,f,right-141,pageY,103,29)
    move(controls.next,f,right-33,pageY,33,29)
    tableLayout(pageSize==4,true)
    if A.dialogOpen() then A.resizeDialog() end
end
local function chrome(p,stats)
    local view=A.view
    show(chart.group,view==9)
    if view==9 then renderGold(p) end
    local g=controls.scanner
    if view~=16 then priceChart.group:Hide() g.toggle:Hide() end
    show(g.side,view==16 and not S.auctionDocked())
    show(g.subtitle,view==16 and not S.auctionDocked())
    show(g.filtersFrame,view==16)
    A.updateScanner()
    ft(controls.search.placeholder,view==9 and tr("Belege durchsuchen","Search transactions") or tr("Name oder ID suchen","Search name or ID"))
    ft(controls.title,view==1 and "" or view==9 and "Journal" or A.views[view][1])
    show(controls.backToCrafting,view==9)
    updateIdentity(p)
    priceBar(p,stats)
    local profEnabled=view==1
    local available=p.professions or {}
    if not profEnabled or not available[state.prof] then state.prof=nil end
    A.paintProfessionScan()
    local pr=available[state.prof]
    controls.prof:Label(pr and pr.name or tr("Alle Berufe","All professions"))
    controls.prof:Style(pr and "active" or "plain")
    show(controls.prof,profEnabled)
    if controls.menu and controls.menu:IsShown() then paintProfessions() end
    resize()
end
-- A profession scan replaces recipe records, while inventory changes in place.
-- Compare their contents, excluding the observation time and cooldown countdown.
local function equal(a,b)
    if a==b then return true end
    if type(a)~="table" or type(b)~="table" then return false end
    for k,v in pairs(a) do
        if k=="cooldown" then
            if (v>0)~=((b[k] or 0)>0) then return false end
        elseif k~="seenAt" and not equal(v,b[k]) then return false end
    end
    for k in pairs(b) do if k~="seenAt" and a[k]==nil then return false end end
    return true
end
local function inputs(p)
    local data={view=A.view,build=p.build,incompatible=p.incompatible,market=p.market,
        realm=p.realm,region=p.region,faction=p.faction,fee=p.fee,level=p.level,
        recipes=A.copy(p.recipes),items=A.itemRevision}
    -- The AH scanner only uses the recipe index to identify products/materials.
    if A.view~=16 then
        local profs={}
        for id,pr in pairs(p.professions or {}) do profs[id]=A.copy(pr) end
        data.professions=profs
        data.unknown=p.unknown data.verified=p.unknown and p.verified
        data.gold=p.gold
        if A.view==9 then
            local allChars=A.journalScope~="char"
            data.journalScope=allChars and "all" or "char"
            local gh=allChars and A.accountGoldHistory and A.accountGoldHistory(p) or p.goldHistory
            data.goldCount=gh and #gh or 0
            data.goldAt=gh and gh[#gh] and gh[#gh].at or nil
        end
        data.stock=A.copy(p.stock) data.bound=A.copy(p.boundStock)
        if A.view==12 then data.bank=A.copy(p.bank) end
    end
    return data
end
function A.refresh()
    local f=A.window
    if not f or not f:IsShown() then return end
    A.refreshCount=(A.refreshCount or 0)+1
    state.version=state.version+1
    local token=state.version
    local p=A.p
    if A.dialog and A.dialog.owner~=p then A.closeDialog() end
    -- Keep the focused editor visible while a large recipe list is repriced.
    local editing=controls.materialBar:IsShown()
    local keep=p and state.owner==p and state.view==A.view and state.profile
        and state.profile.market==p.market and state.profile.build==p.build
        and (state.qty==state.shownQty or editing) and state.prof==state.shownProf and state.rows[1]~=nil
    if editing and keep and state.qty~=state.shownQty and state.list[state.selected] then
        materials(state.list[state.selected])
    end
    state.loading=not keep state.error=nil state.due=nil
    if not p or p.incompatible then
        state.profile=nil state.busy=false state.inputs=nil
        state.error=A.err or "GUID ?"
        state.loading=false state.rows={}
        if p then chrome(p) end
        updateList()
        return
    end
    state.busy=true
    state.inputs=inputs(p)
    state.calculating=p
    chrome(p,keep and state.profile.auctionStats or nil)
    local view,prof,n=A.view,state.prof,state.qty
    local column,desc=state.sort,state.desc
    local due=A.expires(p)
    if view==16 then
        local scan=A.nativeSnapshot(p)
        due=scan and scan.at+86400
    end
    local steps,started
    local function tick()
        steps=steps+1
        if steps>=80 or (debugprofilestop and debugprofilestop()-started>=4) then coroutine.yield() end
    end
    local task=coroutine.create(function()
        local q=view==16 and A.copy(p) or A.project(p,tick)
        local rows,msg,empty,batch=A.rows(q,view,prof,n,tick)
        if view==1 then q.componentIndex=A.componentIndex(q,tick) end
        if view==16 then rows=A.orderNative(rows,column,desc,tick)
        else
            local figuresDue=A.marketFigures(q,rows,tick)
            if figuresDue and (not due or figuresDue<due) then due=figuresDue end
        end
        return q,rows,msg,empty,batch
    end)
    local function calculate()
        if token~=state.version then return end
        steps=0 started=debugprofilestop and debugprofilestop() or 0
        local ok,q,rows,msg,empty,batch=coroutine.resume(task)
        if token~=state.version then return end
        if not ok then
            state.busy=false state.inputs=nil
            A.err=tr("Berechnung fehlgeschlagen","Calculation failed")
            state.error=A.err state.rows={} state.loading=false updateList()
            if A.testing then error(q) end
        elseif coroutine.status(task)=="dead" then
            state.owner,state.view,state.shownQty,state.shownProf=p,view,n,prof
            state.busy,state.due=false,due
            state.profile=q state.rows=rows state.summary=msg state.batch=batch
            state.empty=empty or A.openHint state.loading=false
            priceBar(p,q.auctionStats)
            updateList()
            -- Keep an open report current without moving keyboard focus.
            if A.dialog and A.dialog.kind=="diag" and A.dialog.update then A.dialog.update() end
        else
            C_Timer.After(0,calculate)
        end
    end
    calculate()
    if state.loading and token==state.version then state.rows={} updateList() end
end
-- Advancing the clock is not a market change. Only dated filters and actual
-- data expiry require new rows. Keep status text and visible ages current.
local function clockLabels()
    local p=A.p
    if not p or not state.profile or state.owner~=p or state.view~=A.view then return end
    if A.view==16 then
        local first=priceChart.history and priceChart.history[1]
        if priceChart.group:IsShown() and first and first.at<time()-priceChart.days*86400 then
            renderPrices(state.list[state.selected])
        end
        return
    end
    priceBar(p,state.profile.auctionStats)
    if A.view==9 then renderGold(p) end
    for _,button in ipairs(controls.rows) do
        local row=button.row
        if button:IsShown() and type(row)=="table" then
            local at=row.figures and row.figures.at
            if at then ft(button.supplyAge,age(time()-at)) end
            if A.view==12 then ft(button.cells[4],age(p.bankTime and time()-p.bankTime)) end
        end
    end
    if A.view==9 or A.view==12 then
        local row=state.list[state.selected]
        if row then inspect(row) end
    end
end
local function panel()
    local id=name.."Panel"
    local f=S.window(id)
    A.window=f
    f:SetSize(S.width,668) f:SetPoint("CENTER")
    f:SetClampedToScreen(true) A.setupSuiteWindow(f)
    f:EnableMouse(true) f:SetMovable(true) f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart",function(self)
        if not S.auctionDocked() then self:StartMoving() end
    end)
    f:SetScript("OnDragStop",function(self)
        if not S.auctionDocked() then self:StopMovingOrSizing() end
    end)
    header(f) footer(f) toolbar(f) results(f) goldPanel(f) pricePanel(f) inspector(f) scannerPanel(f)
    table.insert(UISpecialFrames,id)
    f:SetScript("OnHide",function(self)
        -- Only a parent was hidden (Alt+Z, cinematic). The window remains open
        -- and reappears with it: keep dialogs, docking and the calculation.
        if self:IsShown() then return end
        if A.dialogOpen() or (controls.menu and controls.menu:IsShown()) then
            A.leaveDialog() closeMenu()
            if not self:IsShown() then self:Show() end
            return
        end
        A.stopProfessionScan()
        S.leaveAuction(self)
        A.releaseSuiteWindow(self)
        controls.search:ClearFocus() controls.materialQty:ClearFocus()
        state.version=state.version+1
        state.busy=false state.inputs=nil
    end)
    f:RegisterEvent("DISPLAY_SIZE_CHANGED")
    f:RegisterEvent("UI_SCALE_CHANGED")
    f:SetScript("OnEvent",function() resize() end)
    local elapsed,scannerTime,clock=0,0,0
    f:SetScript("OnUpdate",function(_,dt)
        elapsed=elapsed+dt
        if A.view==16 then
            scannerTime=scannerTime+dt
            if scannerTime>=.25 then scannerTime=0 A.updateScanner() end
        end
        clock=clock+dt
        if clock>=1 and not state.busy then
            clock=0
            if state.due and time()>=state.due then
                elapsed=0 A.refresh()
            elseif elapsed>=60 then
                elapsed=0 clockLabels()
            end
        end
    end)
end
local function resetView(view,profileChange)
    state.loading=true state.switching=true
    -- Retired view numbers in old macros still lead to a usable menu.
    -- The auction tab has its own transient view and never becomes the default.
    if view~=16 then
        view=view==9 and 9 or 1
        state.mainView=view
    end
    A.view=view
    state.scanFilter=1
    state.key=nil state.offset=0 state.detailPage=1
    state.desc=true
    state.sort=view==1 and 4 or view==16 and 5 or nil
    controls.search:SetText("") controls.search:ClearFocus()
    if profileChange then state.crafting=nil state.prof=nil setQuantity(1) end
    state.switching=false
end
function A.returnFromScanner()
    S.leaveAuction(A.window)
    resetView(state.mainView or 1)
    A.refresh()
end
-- The journal is a detour from crafting. Only keep UI values here, never
-- recipe or price records from a snapshot that may expire while it is open.
toggleJournal=function()
    if A.view==9 then choose(1,true) else choose(9) end
end
choose=function(id,returning)
    closeMenu()
    if id==9 and A.view==1 then
        state.crafting={search=controls.search:GetText(),prof=state.prof,key=state.key,
            offset=state.offset,sort=state.sort,desc=state.desc,detailPage=state.detailPage}
    elseif A.view~=9 and id==9 then state.crafting=nil end
    local saved=returning and state.crafting
    resetView(id)
    if A.view==1 then state.crafting=nil end
    if saved then
        controls.search:SetText(saved.search)
        state.prof,state.key,state.offset=saved.prof,saved.key,saved.offset
        state.sort,state.desc,state.detailPage=saved.sort,saved.desc,saved.detailPage
    end
    if not A.professionScan and A.wantsPage() and A.p then A.scan(false) else A.refresh() end
end
function A.command(s)
    local op,arg=s:lower():match("^%s*(%S*)%s*(.-)%s*$")
    local wasShown=A.window and A.window:IsShown()
    if op=="" and wasShown then A.window:Hide() return true end
    if not A.window then panel() end
    if not wasShown and A.view~=1 and A.view~=9 then resetView(state.mainView or 1) end
    local visible=A.window:IsShown() and state.owner==A.p and state.view==A.view
    A.closeDialog() closeMenu()
    A.showSuiteWindow(A.window)
    local popup
    if op=="live" then
        A.stopProfessionScan()
        A.p=A.live resetView(1,true) A.scan(true) return true
    elseif op=="scan" then
        A.scanProfessions(state.prof)
        return true
    elseif op=="ah" or op=="scanner" then choose(16) return true
    elseif op=="view" and arg=="10" then choose(1) return true
    elseif op=="view" and A.views[tonumber(arg)] then choose(tonumber(arg)) return true
    elseif op=="auctionator" and (arg=="on" or arg=="off") then
        if not A.p or A.p.incompatible then
            print(tr("Charakter oder Clientversion prüfen.","Check character or client version."))
            return false
        elseif arg=="on" and not A.auctionAPI() then
            print(tr("Auctionator v1 fehlt. Prüfe deine Addons und lade die Oberfläche neu.",
                     "Auctionator v1 unavailable. Check your add-ons and reload the UI."))
            A.refresh()
            return false
        elseif arg=="on" and not A.p.market then
            A.refresh()
            modal("market","auctionator")
            return true
        elseif A.p.market then A.common(op,arg) end
    elseif op=="settings" then popup="settings"
    elseif op=="diag" then print(A.diagnostic()) popup="diag"
    elseif op=="help" then
        print("/"..A.cmd.."   ah || scan || live || settings || diag || help || view N")
        print("limit ID QTY || auctionator on/off")
        print("market live:eu:normal:horde:meinprofil 500  || "..tr("nur bestätigtes Fraktions-AH, Gebühr in bp","confirmed faction AH only, fee in bp"))
        for _,line in ipairs(A.help) do print(line) end
        popup="help"
    elseif (op=="filter" or op=="market") and arg=="" then popup=op
    elseif op~="" and not A.common(op,arg) and not (A.p and not A.p.incompatible and A.extra(op,arg)) then
        A.command("help") return false
    end
    if op~="page" and op~="watch" and not (visible and op=="diag") then A.refresh() end
    if popup then modal(popup) end
    return true
end
local key=name:upper()
local reserved={}
for k,v in pairs(_G) do
    if type(k)=="string" and k:match("^SLASH_") and type(v)=="string" then reserved[v:lower()]=true end
end
local prefix="SLASH_"..key
if not SlashCmdList[key] and not _G[prefix.."1"] and not _G[prefix.."2"] and not _G[prefix.."3"] then
    local i=0
    for _,cmd in ipairs({"ci","craftingintelligence"}) do
        if not reserved["/"..cmd] then
            i=i+1
            _G[prefix..i]="/"..cmd
            if i==1 then A.cmd=cmd end
        end
    end
    if i>0 then SlashCmdList[key]=A.command end
end
if SlashCmdList[key]~=A.command then print("Crafting Intelligence /ci /craftingintelligence conflict") end
local events=CreateFrame("Frame")
for _,e in ipairs({"PLAYER_LOGIN","PLAYER_REGEN_DISABLED","TRADE_SKILL_SHOW","TRADE_SKILL_LIST_UPDATE","TRADE_SKILL_DATA_SOURCE_CHANGED","SKILL_LINES_CHANGED","NEW_RECIPE_LEARNED","PLAYER_MONEY","BAG_UPDATE_DELAYED","PLAYER_LEVEL_UP","TRADE_SKILL_CLOSE","BANKFRAME_OPENED","BANKFRAME_CLOSED","ITEM_DATA_LOAD_RESULT","GET_ITEM_INFO_RECEIVED"}) do
    pcall(events.RegisterEvent,events,e)
end
-- Background events coalesce during a multi-frame scan. An equivalent scan
-- must not cancel an in-flight calculation or replace the displayed rows.
local pending,opened,read,active,reason
local function schedule()
    if pending or active or A.professionScan or not reason then return end
    pending=true
    C_Timer.After(.35,function()
        if A.professionScan then pending,read,reason=false,false,nil return end
        local full,trigger=read,reason
        pending,read,reason,active=false,false,nil,true
        A.scan(full,trigger)
    end)
end
function A.onScanReady(p,trigger)
    active=false
    schedule()
    if not A.window or not A.window:IsShown() then return end
    if trigger and p and p==A.p and p==state.calculating and equal(state.inputs,inputs(p)) then
        A.unchanged=(A.unchanged or 0)+1
        A.paintProfessionScan()
        if A.view==16 and state.profile and state.profile.gold~=p.gold then
            state.profile.gold=p.gold
            updateIdentity(p)
        end
        return
    end
    A.refresh()
end
events:SetScript("OnEvent",function(_,e,id,success)
    if e=="PLAYER_REGEN_DISABLED" then A.stopProfessionScan() return end
    if e=="PLAYER_LOGIN" then A.scan(false) A.updateMinimap() return end
    if e=="TRADE_SKILL_LIST_UPDATE" and A.readingAPI then return end
    if e=="BANKFRAME_OPENED" then A.bankOpen=true elseif e=="BANKFRAME_CLOSED" then A.bankOpen=false end
    if e=="ITEM_DATA_LOAD_RESULT" or e=="GET_ITEM_INFO_RECEIVED" then
        if not A.requested[id] then return end
        -- Wait for the item cache to settle before requesting the same ID again.
        A.requested[id]=time()+5
        if not success then return end
    end
    if e=="TRADE_SKILL_CLOSE" then opened=false read=false
    elseif e:find("TRADE_SKILL") then opened=true read=true
    elseif e=="SKILL_LINES_CHANGED" or e=="NEW_RECIPE_LEARNED" then read=opened end
    if A.professionScan then read=false return end
    reason=e
    schedule()
end)
