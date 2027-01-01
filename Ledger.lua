local _,A=...
local tr=A.t
local supply,scanSession
local function alias()
    local s={}
    for i=1,32 do s[i]=string.format("%x",math.random(0,15)) end
    return table.concat(s)
end
function A.marketChanged(p)
    supply=nil scanSession=nil
    A.resetNativeScan()
    p.export=nil p.alt=nil
    if p.journal and next(p.journal) then
        p.ledgerArchive=p.ledgerArchive or {}
        table.insert(p.ledgerArchive,{at=time(),journal=p.journal})
        -- Keep only the most recent journals of earlier markets.
        while #p.ledgerArchive>3 do table.remove(p.ledgerArchive,1) end
    end
    p.journal={} p.owned={} p.priceHistory={}
    CISyncExport=nil
end
function A.afterScan(p)
    p.alt=nil
    if type(p.journal)=="table" then A.journalRefs(p) end
    if A.bindScanRealm then A.bindScanRealm(p) end
    A.watchFullScans(p)
    A.recordGold(p)
    CISyncExport=nil
    if p.incompatible or not p.export or not A.validMarket(p,p.market) or not p.level or p.unknown then return end
    p.alias=p.alias or alias()
    local recipes,items={},{}
    if p.export=="recipes" or p.export=="both" then
        for id,r in pairs(p.recipes) do if r.learned then recipes[#recipes+1]=id end end
    end
    if p.export=="stock" or p.export=="both" then
        for id,qty in pairs(p.stock) do
            local item=A.items[id]
            local locked=(p.boundStock or {})[id] or item and item.bind and item.bind~=0 and item.bind~=2 and item.bind~=3
            if not locked then items[#items+1]=id..":"..qty end
        end
    end
    table.sort(recipes) table.sort(items)
    CISyncExport=table.concat({"v1",p.market,p.level,table.concat(recipes,","),table.concat(items,","),p.alias},"|")
end
local kinds={AUCTION_CANCELED="cancelled",AUCTION_HOUSE_AUCTIONS_EXPIRED="expired",AUCTION_HOUSE_PURCHASE_COMPLETED="purchase"}
-- Invoices have no unique ID, but each mail keeps its expiry. now+daysLeft
-- identifies a mail across reads within a tolerance for float drift. Each
-- journal row matches at most one mail per read: identical invoices in the
-- same inbox count individually and repeated reads add nothing. The same
-- sale much later expires at another time and counts again.
local drift,mailLife=900,30*86400
local function mailbox(p)
    local count=math.min(100,A.call(GetInboxNumItems) or 0)
    if not A.calc.int(count) or count<1 then return false end
    p.journal=p.journal or {}
    local now,changed,ids,byKey,used=time(),false,{},{},{}
    for _,e in ipairs(p.journal) do
        ids[e.id]=true
        -- Rows from 0.5.31 and earlier use the plain invoice key as ID.
        local k=e.mail or not e.expires and type(e.id)=="string" and e.id:match("^mail/") and e.id
        if k then
            byKey[k]=byKey[k] or {}
            table.insert(byKey[k],e)
        end
    end
    for index=1,count do
        local kind,title,_,gross,_,deposit,fee,_,_,_,qty=A.call(GetInboxInvoiceInfo,index)
        if (kind=="seller" or kind=="buyer") and type(title)=="string" and title~="" and A.calc.int(gross) then
            local _,_,_,_,money,_,days=A.call(GetInboxHeaderInfo,index)
            -- MailFrame.lua shows a missing count as a single unit.
            local units=A.calc.int(qty) and qty>0 and qty or 1
            local key=table.concat({"mail",kind,title,gross,units,fee or "?"},"/")
            -- Older clients could omit the count on a single-unit invoice.
            -- Adopt that row even when this read explicitly reports one.
            local keys={key}
            if units==1 then
                keys[2]=table.concat({"mail",kind,title,gross,"?",fee or "?"},"/")
                keys[3]=table.concat({"mail",kind,title,gross,0,fee or "?"},"/")
            end
            local expires=type(days)=="number" and days>=0 and days<=3650 and math.floor(now+days*86400+.5) or nil
            local best,gap
            for _,k in ipairs(keys) do
                for _,e in ipairs(byKey[k] or {}) do
                    local d
                    if used[e] then d=nil
                    elseif expires and e.expires then
                        d=math.abs(e.expires-expires)
                        if d>drift then d=nil end
                    elseif A.calc.int(e.at) and e.at>=now-mailLife then
                        d=drift+1 -- Unknown expiry is the weakest match.
                    end
                    if d and (not gap or d<gap) then best,gap=e,d end
                end
            end
            -- The player must reconcile a matching payment before recording cost basis.
            local sale=kind=="seller"
            local paid=(not sale or fee and deposit and money==gross+deposit-fee)==true
            local event={kind=sale and "sale" or "purchase",title=title,quantity=units,gross=gross,fee=fee,
                confirmed=paid,mail=key,expires=expires}
            if best then
                used[best]=true
                best.mail,best.expires=key,expires or best.expires
                if paid and not best.confirmed then
                    event.id,event.at=best.id,best.at
                    if A.record(p,event) then changed=true end
                end
            else
                local base=key.."@"..(expires or now)
                local id,n=base,1
                while ids[id] do n=n+1 id=base.."#"..n end
                ids[id]=true
                event.id,event.at=id,now
                if A.record(p,event) then changed=true end
            end
        end
    end
    return changed
end
function A.observe(e,id)
    local p=A.live
    if not p or not p.market then return end
    local changed=false
    if e=="OWNED_AUCTIONS_UPDATED" then
        local list=A.call(C_AuctionHouse and C_AuctionHouse.GetOwnedAuctions)
        if type(list)=="table" then
            local owned={}
            for _,v in ipairs(list) do
                if type(v.auctionID)=="number" and v.itemKey then
                    owned[v.auctionID]={item=v.itemKey.itemID,quantity=v.quantity}
                    if Enum and Enum.AuctionStatus and v.status==Enum.AuctionStatus.Sold then
                        if A.record(p,{id="ah/"..v.auctionID,kind="sold",at=time(),item=v.itemKey.itemID,quantity=v.quantity}) then changed=true end
                    end
                end
            end
            p.owned=owned
        end
    elseif e=="MAIL_INBOX_UPDATE" then
        changed=mailbox(p)
    elseif kinds[e] and type(id)=="number" then
        local v=(p.owned or {})[id]
        if p.owned then p.owned[id]=nil end
        -- Purchase events carry the seller's auction ID without item or price;
        -- confirmed buyer receipts arrive via MAIL_INBOX_UPDATE instead. An
        -- auction missing from the owned list would only add a blank row.
        if not v then return end
        changed=A.record(p,{id="ah/"..id,kind=kinds[e],at=time(),item=v.item,quantity=v.quantity,confirmed=kinds[e]~="purchase"})
    end
    if (e=="OWNED_AUCTIONS_UPDATED" or e=="MAIL_INBOX_UPDATE") and A.settleSales(p) then changed=true end
    if changed and A.view==9 and A.refresh and not A.pendingJournal then
        A.pendingJournal=true
        C_Timer.After(.4,function()
            A.pendingJournal=nil
            if A.view==9 and A.p==p then A.refresh() end
        end)
    end
end
local frame=CreateFrame("Frame")
for _,e in ipairs({"AUCTION_CANCELED","AUCTION_HOUSE_AUCTIONS_EXPIRED","AUCTION_HOUSE_PURCHASE_COMPLETED","OWNED_AUCTIONS_UPDATED","MAIL_INBOX_UPDATE"}) do
    pcall(frame.RegisterEvent,frame,e)
end
frame:SetScript("OnEvent",function(_,...) A.call(A.observe,...) end)
local titles={sale=tr("Verkauf","Sale"),purchase=tr("Kauf","Purchase"),sold=tr("AH verkauft","AH sold"),
    expired=tr("Abgelaufen","Expired"),cancelled=tr("Abgebrochen","Cancelled")}
-- The number after # stays with its entry. /ci basis expects this number.
local function characterLabels(profiles)
    local names,labels={},{}
    for key,c in pairs(profiles) do
        local n=type(c.name)=="string" and c.name~="" and c.name or tr("Charakter","Character")
        names[n]=(names[n] or 0)+1
        labels[key]=n
    end
    for key,c in pairs(profiles) do
        local n=labels[key]
        if names[n]>1 then
            local realm=type(c.realm)=="string" and c.realm~="" and c.realm
                or A.calc.int(c.realmID) and "Realm "..c.realmID
            if realm then labels[key]=n.." - "..realm end
        end
    end
    return labels
end
function A.ledgerRows(p,allChars)
    local rows={}
    if not allChars or p~=A.live or p.offline then
        if type(p.journal)=="table" then A.journalRefs(p) end
        for _,e in ipairs(p.journal or {}) do
            rows[#rows+1]={"#"..e.ref.." "..(e.title or A.itemLabel(p,e.item)),titles[e.kind],e.quantity or "?",A.money(e.revenue),A.money(e.profit),
                item=e.item,entry=e,sort={[4]=e.revenue,[5]=e.profit},detail=(e.confirmed and tr("Belegt","Confirmed") or tr("Ungeklärt","Unresolved")).." || "..A.age(e.at)..
                    " || "..tr("Brutto","Gross").." "..A.money(e.gross).." || "..tr("Gebühr","Fee").." "..A.money(e.fee)..
                    " || "..tr("Einstand","Cost").." "..A.money(e.cost).."\n"..tr("Nur für bestätigte Verkäufe","Confirmed sales only").." || basis "..e.ref.." COPPER"}
        end
        return rows,tr("Postbelege || jede Rechnung einzeln","Mail invoices || each invoice counted"),
            tr("Keine beobachteten Buchungen","No transactions observed")
    end
    local profiles={}
    for guid,c in pairs(A.characters or {}) do
        if type(c)=="table" and not c.offline then profiles[guid]=c end
    end
    local activeGuid=A.lastCharacter or "active"
    profiles[activeGuid]=p
    local labels=characterLabels(profiles)
    local entries={}
    for guid,c in pairs(profiles) do
        if type(c.journal)=="table" then
            A.journalRefs(c)
            for idx,e in ipairs(c.journal) do
                entries[#entries+1]={guid=guid,profile=c,entry=e,active=c==p,order=idx}
            end
        end
    end
    table.sort(entries,function(a,b)
        local ta,tb=A.calc.int(a.entry.at) and a.entry.at or 0,A.calc.int(b.entry.at) and b.entry.at or 0
        if ta~=tb then return ta>tb end
        if a.active~=b.active then return a.active end
        local ra,rb=a.entry.ref or 0,b.entry.ref or 0
        if ra~=rb then return ra>rb end
        return a.order<b.order
    end)
    for _,item in ipairs(entries) do
        local c,e=item.profile,item.entry
        local owner=labels[item.guid]
        local title=e.title or A.itemLabel(c,e.item)
        local basisHint=item.active
            and (tr("Nur für bestätigte Verkäufe","Confirmed sales only").." || basis "..e.ref.." COPPER")
            or tr("Für Einstandskosten mit diesem Charakter einloggen","Log in on this character to set cost basis")
        rows[#rows+1]={
            "#"..e.ref.." "..title.."  |cff9aa3ab("..owner..")|r",
            titles[e.kind],
            e.quantity or "?",
            A.money(e.revenue),
            A.money(e.profit),
            item=e.item,
            entry=e,
            ownerName=owner,
            ownerKey=item.guid,
            sort={[4]=e.revenue,[5]=e.profit},
            detail=owner.." || "..(e.confirmed and tr("Belegt","Confirmed") or tr("Ungeklärt","Unresolved")).." || "..A.age(e.at)..
                " || "..tr("Brutto","Gross").." "..A.money(e.gross).." || "..tr("Gebühr","Fee").." "..A.money(e.fee)..
                " || "..tr("Einstand","Cost").." "..A.money(e.cost).."\n"..basisHint,
        }
    end
    return rows,tr("Alle Charaktere || Postbelege einzeln","All characters || each invoice counted"),
        tr("Keine beobachteten Buchungen","No transactions observed")
end


function A.dailyEvidence(p,arg)
    if not p.market then return false end
    local id,counts,hours,confidence,competition,share=arg:match("^(%d+) ([%d,]+) (%d+) (%d+) (%d+) (%d+)$")
    id=tonumber(id)
    if not id or id<1 or id>2147483647 or counts:find(",,") or counts:find("^,") or counts:find(",$")
        or tonumber(hours)>8760 or tonumber(confidence)>100 or tonumber(competition)>1000000 or tonumber(share)>10000 then return false end
    local days={}
    for v in counts:gmatch("%d+") do
        if tonumber(v)>2147483647 then return false end
        days[#days+1]=tonumber(v)
    end
    if #days~=7 then return false end
    table.sort(days)
    p.metrics=p.metrics or {}
    p.metrics[id]={daily=days[4],low=days[1],high=days[7],validDay=math.floor(time()/86400),
        hours=tonumber(hours),confidence=tonumber(confidence),competition=tonumber(competition),share=tonumber(share)}
    return true
end
function A.refreshMetrics(q)
    for id,metric in pairs(q.metrics) do
        if metric.validDay and metric.validDay~=math.floor(time()/86400) then q.metrics[id]=nil end
    end

end
function A.historyDetail(p,id)
    local text={}
    local metric=p.metrics[id] or {}
    if metric.validDay then
        text[#text+1]=tr("7 volle UTC-Tage, manuell || Median ","7 full UTC days, manual || median ")..
            metric.daily.." ("..metric.low.."–"..metric.high..") || "..metric.hours.."h || "..metric.confidence.."%"
    end
    if #text==0 then return "" end
    return "\n"..tr("Eigene Angaben","Own observations").." || "..table.concat(text," / ")
end

-- Session-only AH observations. A scan is published atomically, never as a
-- half-processed table. Only item IDs and unit counts survive each batch.
local function activeMarket()
    local p=A.live
    if p and p==A.p and p.marketRealm==p.realm and A.validMarket(p,p.market) then return p end
end

-- Auctionator's cooldown timers mark *starts*. RegisterForDBUpdate can also
-- report ordinary searches. Only a paired completion is a full scan.
local scanListener
local function scanKey(p)
    if p and p.auctionator and p==activeMarket() then return p.market.."|"..p.realm end
end
local function onScan(event,listener)
    if listener~=scanListener or not listener.ready or not Auctionator or listener.bus~=Auctionator.EventBus then return end
    local signal=listener.signals[event]
    if not signal then return end
    local p=A.live
    local key=scanKey(p)
    if not key then scanSession=nil return end
    if signal.phase=="ScanStart" then
        scanSession={key=key,owner=p,kind=signal.kind,state="scanning"}
    else
        local job=scanSession
        if not job or job.state~="scanning" or job.owner~=p or job.key~=key or job.kind~=signal.kind then return end
        if signal.phase=="ScanFailed" then
            job.state="failed"
        else
            scanSession=nil
            local db=_G[A.saved]
            if type(db.fullScans)~="table" then db.fullScans={} end
            db.fullScans[key]=time()
        end
    end
    if A.window and A.window:IsShown() then
        C_Timer.After(0,function() if A.p==p then A.refresh() end end)
    end
end

-- Optional, version-dependent notifications. Never inspect a scan payload or
-- Auctionator's saved data. A missing event interface leaves prices usable.
function A.watchFullScans(p)
    if not scanKey(p) then scanSession=nil return end
    local bus=Auctionator and Auctionator.EventBus
    if scanListener and scanListener.bus==bus then return end
    scanListener=nil scanSession=nil
    if type(bus)~="table" or type(bus.Register)~="function" then return end
    local listener={bus=bus,signals={}}
    local names={}
    for _,kind in ipairs({"IncrementalScan","FullScan"}) do
        local scanner=Auctionator[kind]
        local events=type(scanner)=="table" and scanner.Events
        if type(events)=="table" and type(events.ScanStart)=="string" and type(events.ScanComplete)=="string"
            and type(events.ScanFailed)=="string" then
            for _,phase in ipairs({"ScanStart","ScanComplete","ScanFailed"}) do
                local name=events[phase]
                if name=="" or listener.signals[name] then return end
                listener.signals[name]={kind=kind,phase=phase}
                names[#names+1]=name
            end
        end
    end
    if #names==0 then return end
    function listener:ReceiveEvent(event)
        pcall(onScan,event,self)
    end
    scanListener=listener
    local ok,result=pcall(bus.Register,bus,listener,names)
    listener.ready=ok and result~=false
end

function A.fullScanStatus(p)
    local key=scanKey(p)
    if not key then return nil,"off" end
    local scans=_G[A.saved].fullScans
    local at=type(scans)=="table" and scans[key]
    if type(at)~="number" or at<=0 or at~=math.floor(at) or at>time() then at=nil end
    if not scanListener or not scanListener.ready or not Auctionator or scanListener.bus~=Auctionator.EventBus then
        return at,"unavailable"
    end
    local job=scanSession
    return at,job and job.owner==p and job.key==key and job.state or "ready"
end

local function matches(s,p)
    if not s or not p then return false end
    local owner=activeMarket()
    -- A.project shallow-copies the character-specific history reference.
    return owner and owner==s.owner and owner.market==s.market and owner.realm==s.realm
        and p.history==owner.history and p.realm==s.realm and p.market==s.market
        and A.validMarket(p,p.market)
end
local function fresh(row)
    if not row then return false end
    local age=time()-row.at
    return age>=0 and age<3600
end
-- Only the last committed full scan survives logout. Its units are a dated
-- observation, never an input to liveOffers, price depth or profitability.
local function savedSupply(p)
    local owner=activeMarket()
    if owner and p and p.history==owner.history and p.realm==owner.realm and p.market==owner.market
        and p.build==owner.build then return A.savedAuctionSnapshot(p) end
end
function A.currentSupply(p,id)
    local s=supply
    local stored=savedSupply(p)
    if stored then
        local n=stored.units[id]
        if not A.calc.int(n) or n<1 or n>stored.total then stored=nil end
    end
    if not matches(s,p) then
        if stored then return stored.units[id],stored.at,false,"CI" end
        return nil
    end
    -- Keep normal precedence for live observations, including partial
    -- results. Older counts are a fallback only after these run out.
    local previous=stored
    if not fresh(stored) then stored=nil end
    local search=s.searches[id]
    if fresh(search) and (not stored or (search.at>=stored.at and not search.partial)) then
        return search.units,search.at,search.partial or false,search.method
    end
    local scan=s.scan
    if stored and (not fresh(scan) or scan.at<=stored.at or scan.partial) then return stored.units[id],stored.at,false,"CI" end
    if fresh(scan) and scan.units[id] then return scan.units[id],scan.at,scan.partial,"scan" end
    local partial=s.partialScan
    if fresh(partial) and partial.units[id] then return partial.units[id],partial.at,true,"scan" end
    -- Unfinished browse pages can only give a lower bound. Never let them
    -- displace a completed observation of this item.
    local b=s.browse
    if fresh(b) and not b.done and b.items[id] and b.items[id].units>0 then
        return b.items[id].units,b.at,true,"browse"
    end
    if previous then return previous.units[id],previous.at,false,"CI" end
    return nil
end
local function savedDiagnostic(p)
    local stored=savedSupply(p)
    return stored and "supply=saved:"..A.age(stored.at) or "supply=none"
end
function A.supplyDiagnostic(p)
    local s=supply
    if not matches(s,p) then return savedDiagnostic(p) end
    if s.job or (s.browse and s.browse.busy) then return "supply=reading" end
    if fresh(s.failed) then return "supply=error" end
    if fresh(s.browse) and not s.browse.done and #s.browse.ids>0 and not next(s.browse.newer) then
        return "supply=browse:"..A.age(s.browse.at)
    end
    if not fresh(s.last) then return savedDiagnostic(p) end
    local status=s.last==s.scan and "scan" or s.last==s.partialScan and "partial" or s.last.method
    return "supply="..status..":"..A.age(s.last.at)
end
function A.browseDiagnostic(p)
    local s=supply
    if not matches(s,p) then return "browse=none" end
    local b=s.browse
    if fresh(b) and not b.done and #b.ids>0 then return "browse="..#b.ids.."@"..A.age(b.at).."/partial" end
    b=s.lastBrowse
    if not fresh(b) then return "browse=none" end
    return "browse="..b.count.."@"..A.age(b.at)
end
local function redraw(s,native)
    if native then s.nativeChanged=true end
    if s.redraw or not A.window or not A.window:IsShown() then return end
    s.redraw=true
    C_Timer.After(.4,function()
        s.redraw=nil
        local scanned=s.nativeChanged
        s.nativeChanged=nil
        if s==supply and matches(s,A.p) and A.window:IsShown() then
            if not scanned and (A.view==16 or A.view==9) then return end
            if s.newItems and (A.view==5 or A.view==6) then
                s.newItems=nil
                A.scan(false)
            else A.refresh() end
        end
    end)
end
-- Use a single expiration timer even if many search updates arrive together.
local function expire(s,at)
    if s.expiry then return end
    s.expiry=at+3600
    C_Timer.After(math.max(0,s.expiry-time()),function()
        if s~=supply then return end
        local due=s.expiry
        s.expiry=nil
        if time()<due then return end
        if not fresh(s.scan) then s.scan=nil end
        if not fresh(s.partialScan) then s.partialScan=nil end
        if not fresh(s.last) then s.last=nil end
        if not fresh(s.browse) then s.browse=nil end
        local oldest=s.scan and s.scan.at
        if s.partialScan then oldest=math.min(oldest or s.partialScan.at,s.partialScan.at) end
        for id,row in pairs(s.searches) do
            if not fresh(row) then s.searches[id]=nil s.offers[id]=nil
            elseif not oldest or row.at<oldest then oldest=row.at end
        end
        if oldest then expire(s,oldest) end
        redraw(s)
    end)
end
local function natural(n)
    return type(n)=="number" and n>=0 and n<=2147483647 and n==math.floor(n)
end
local function remember(s,id,row)
    s.searches[id]=row
    s.offers[id]=nil
    if s.job then s.job.newer[id]=row end
end

-- Only a complete commodity query distinguishes units at each buy price.
-- Do not infer price levels from a browse minimum, or retain owner names.
local function readLevels(s,ah,id,row)
    if row.units==0 or type(ah.GetCommoditySearchResultInfo)~="function" then return end
    local size=A.call(ah.GetNumCommoditySearchResults,id)
    if not natural(size) or size<1 then return end
    local prices,index,total={},1,0
    local function step()
        if s~=supply or s.searches[id]~=row or row.invalid or not fresh(row) then return end
        if A.call(ah.HasFullCommoditySearchResults,id)~=true
            or A.call(ah.GetNumCommoditySearchResults,id)~=size
            or A.call(ah.GetCommoditySearchResultsQuantity,id)~=row.units then return end
        local start=debugprofilestop and debugprofilestop()
        for i=index,math.min(index+99,size) do
            local v=A.call(ah.GetCommoditySearchResultInfo,id,i)
            if type(v)~="table" or v.itemID~=id or not natural(v.quantity) or v.quantity==0
                or not A.calc.int(v.unitPrice) or v.unitPrice==0 or v.unitPrice>10000000000 then return end
            total=total+v.quantity
            if v.containsOwnerItem==false and v.containsAccountItem==false and v.numOwnerItems==0 then
                prices[v.unitPrice]=(prices[v.unitPrice] or 0)+v.quantity
            end
            index=i+1
            if start and debugprofilestop()-start>=3 then break end
        end
        if index<=size then C_Timer.After(0,step) return end
        if total~=row.units or not next(prices) then return end
        row.levels={}
        for price,n in pairs(prices) do row.levels[#row.levels+1]={price,n} end
        s.offers[id]=row
        if not A.items[id] then s.newItems=true end
        redraw(s)
    end
    step()
end
function A.liveOffers(p,wanted,tiers)
    local s=supply
    if not matches(s,p) then return end
    for id,row in pairs(s.offers) do
        if s.searches[id]==row and fresh(row) then
            if wanted then wanted[id]=true end
            if tiers and not tiers[id] then tiers[id]=row.levels end
        end
    end
end

-- Auctionator's default summary scan uses the same browse events as the
-- Blizzard UI. UPDATED replaces the query, ADDED contains just the next page.
-- totalQuantity is already a unit count per item key, not a transaction.
local function browseOffer(b,result)
    local key=type(result)=="table" and result.itemKey
    if type(key)~="table" then return end
    local id,n=key.itemID,result.totalQuantity
    local level,suffix=key.itemLevel or 0,key.itemSuffix or 0
    if not natural(id) or id==0 or not natural(n) or not natural(level)
        or type(suffix)~="number" or not natural(math.abs(suffix))
        or (key.battlePetSpeciesID or 0)~=0 then return end
    local item=b.items[id]
    if not item then
        if n==0 then return end
        item={units=0}
        b.items[id]=item
        b.ids[#b.ids+1]=id
    end
    -- A repeated page or a corrected key replaces its previous quantity.
    -- Variants in a filtered query may be a subset of the item ID.
    local variant=0
    if level~=0 or suffix~=0 then
        variant=level.."/"..suffix
        item.partial=true
    end
    item.units=item.units-(item[variant] or 0)+n
    item[variant]=n
end
local function processBrowse(s,b)
    if s~=supply or s.browse~=b then return end
    if not matches(s,A.p) or not fresh(b) then s.browse=nil return end
    local start=debugprofilestop and debugprofilestop()
    for i=1,500 do
        local page=b.pages[b.head]
        if page then
            browseOffer(b,page[b.pos])
            b.pos=b.pos+1
            if b.pos>#page then
                b.pages[b.head]=nil
                b.head=b.head+1 b.pos=1
            end
        elseif b.complete and b.commit<=#b.ids then
            local id=b.ids[b.commit]
            local item,old=b.items[id],s.searches[id]
            local protected=item.partial and ((fresh(old) and not old.partial)
                or (fresh(s.scan) and not s.scan.partial and s.scan.units[id]))
            if item.units>0 and not protected and not b.newer[id] then
                -- Large cached lists may be replayed by an individual lookup.
                -- Don't give every unchanged row a fresh timestamp in that case.
                if not (b.replay and old and old.method=="browse" and old.units==item.units and old.partial==item.partial) then
                    remember(s,id,{at=b.at,units=item.units,partial=item.partial,method="browse"})
                end
            end
            b.commit=b.commit+1
        else
            b.busy=false b.done=b.complete
            if b.complete and #b.ids>0 then
                local marker={at=b.at,method="browse",count=#b.ids}
                if not next(b.newer) then s.last=marker end
                s.lastBrowse=marker
                s.failed=nil
            end
            if #b.ids>0 then expire(s,b.at) end
            if b.closed then s.browse=nil end
            redraw(s)
            return
        end
        if start and debugprofilestop()-start>=3 then break end
    end
    C_Timer.After(0,function() processBrowse(s,b) end)
end
local function browseResults(s,ah,added)
    local b=s.browse
    local complete=A.call(ah.HasFullBrowseResults)==true
    if not added or not b then
        local snapshot=A.call(ah.GetBrowseResults)
        if type(snapshot)~="table" then s.browse=nil return end
        local replay=b and b.done and complete and #snapshot>500
        b={at=time(),pages={},head=1,tail=0,pos=1,commit=1,items={},ids={},newer={},replay=replay}
        s.browse=b
        added=snapshot
    end
    if type(added)~="table" then return end
    b.complete=complete
    if #added>0 then
        b.tail=b.tail+1
        b.pages[b.tail]=added
        if b.commit>1 or b.done then b.commit=1 b.done=false end
    end
    if not b.busy then b.busy=true processBrowse(s,b) end
end
-- Positions 1, 3, 10, 16, 17. Missing names / links don't affect counts.
local function readOffer(job,name,_,count,_,_,_,_,_,_,buyout,_,_,_,_,_,status,id)
    if status==1 then return end -- Sold. Active bid-only lots also count as listed units.
    if status~=0 or not natural(id) or id==0 or not natural(count) or count==0 then
        job.partial=true
        return
    end
    job.units[id]=(job.units[id] or 0)+count
    if job.request then A.readNativeLot(job,id,name,count,buyout) end
end
-- Validate before updating totals so uncached native lots can be retried cleanly.
local function readNativeRow(ah,job,i)
    local ok,name,_,count,_,_,_,_,_,_,buyout,_,_,_,_,_,status,id=pcall(ah.GetReplicateItemInfo,i)
    if not ok then return "read" end
    if status==1 then return nil end
    if status~=0 then return "status" end
    if not natural(id) or id==0 then return "item" end
    if not natural(count) or count==0 or not A.calc.int((job.units[id] or 0)+count)
        or not A.calc.int(job.total+count) then return "quantity" end
    if not A.calc.int(buyout) then return "buyout" end
    job.units[id]=(job.units[id] or 0)+count
    A.readNativeLot(job,id,name,count,buyout)
end
local function scanFailed(s,code,row)
    local job=s.job
    s.job=nil
    s.failed={at=time()}
    A.nativeReadFailed(job,code,row)
end
local function batch(s,job)
    if supply~=s or s.job~=job then return end
    local native=job.request~=nil
    if not matches(s,A.p) or not fresh(job) or (native and not A.nativeReadValid(job)) then
        return scanFailed(s,"cancelled")
    end
    local ah=C_AuctionHouse
    if not ah then return scanFailed(s,"api") end
    if native then
        local ok,size=pcall(ah.GetNumReplicateItems)
        if not ok or not natural(size) then
            if A.retryNativeScan(function()
                if supply==s and s.job==job and not pcall(batch,s,job) and s.job==job then scanFailed(s,"internal") end
            end,"count") then return end
            s.job=nil s.failed={at=time()} return
        end
        if size~=job.size then return scanFailed(s,"changed") end
        local start=debugprofilestop and debugprofilestop()
        local rows=job.retryRows
        local limit=rows and #rows or job.size
        local before=job.cursor
        for pos=job.cursor+1,math.min(job.cursor+400,limit) do
            local i=rows and rows[pos] or pos-1
            local reason=readNativeRow(ah,job,i)
            if reason then
                job.missing[#job.missing+1]=i
                job.problem=job.problem or reason
            else
                job.read=job.read+1
                job.index=job.read
            end
            job.cursor=pos
            if start and debugprofilestop()-start>=3 then break end
        end
        if job.cursor>before then A.nativeProgress(job) end
        if job.cursor<limit then
            C_Timer.After(0,function()
                if supply==s and s.job==job and not pcall(batch,s,job) and s.job==job then scanFailed(s,"internal") end
            end)
            return
        end
        if #job.missing>0 then
            local reason=job.problem
            job.retryRows,job.cursor,job.missing,job.problem=job.missing,0,{},nil
            job.retrying=true
            if A.retryNativeScan(function()
                if supply==s and s.job==job and not pcall(batch,s,job) and s.job==job then scanFailed(s,"internal") end
            end,reason,job.retryRows[1]+1) then return end
            s.job=nil s.failed={at=time()} return
        end
        if supply~=s or s.job~=job then return end
        local okEnd,endSize=pcall(ah.GetNumReplicateItems)
        if C_AuctionHouse~=ah or not okEnd or endSize~=job.size then return scanFailed(s,"changed") end
        if job.read~=job.size then return scanFailed(s,"changed") end
        if not A.commitNativeRead(job) then s.job=nil return end
    else
        if A.call(ah.GetNumReplicateItems)~=job.size then return scanFailed(s) end
        local start=debugprofilestop and debugprofilestop()
        for i=job.index,math.min(job.size-1,job.index+399) do
            readOffer(job,ah.GetReplicateItemInfo(i))
            job.index=i+1
            if start and debugprofilestop()-start>=3 then break end
        end
        if job.index<job.size then
            C_Timer.After(0,function()
                if not pcall(batch,s,job) and s.job==job then scanFailed(s) end
            end)
            return
        end
        if supply~=s or s.job~=job then return end
        if C_AuctionHouse~=ah or A.call(ah.GetNumReplicateItems)~=job.size then return scanFailed(s) end
    end
    s.job=nil s.failed=nil
    -- A search received while we were reading beats even a same-second scan.
    if not next(job.newer) then s.last=job end
    if job.partial then
        -- An incomplete passive replica gives lower bounds only. Retain
        -- exact measurements and their original expiry times.
        s.partialScan=job
    else
        s.scan,s.partialScan=job,nil
        s.searches=job.newer
        for id,row in pairs(s.offers) do
            if s.searches[id]~=row then s.offers[id]=nil end
        end
    end
    job.newer=nil
    expire(s,job.at)
    redraw(s,native)
end
local function searchUnits(ah,key)
    if natural(key) and key>0 then
        if A.call(ah.HasFullCommoditySearchResults,key)==true then
            return key,A.call(ah.GetCommoditySearchResultsQuantity,key)
        end
    elseif type(key)=="table" and natural(key.itemID) and key.itemID>0 and key.itemLevel==0
        and key.itemSuffix==0 and key.battlePetSpeciesID==0 and A.call(ah.HasFullItemSearchResults,key)==true then
        -- A single equipment variant or pet is not a total for its item ID.
        local info=A.call(ah.GetItemKeyInfo,key)
        if info and info.itemID==key.itemID and info.isEquipment==false and info.isPet==false and info.isCommodity==false then
            return key.itemID,A.call(ah.GetItemSearchResultsQuantity,key)
        end
    end
end
local function observeSupply(event,key)
    if event=="PLAYER_LOGIN" or event=="PLAYER_LOGOUT" then supply=nil scanSession=nil return end
    if event=="AUCTION_HOUSE_SHOW" then A.watchFullScans(A.live) return end
    if event=="AUCTION_HOUSE_CLOSED" then
        if supply then
            supply.job=nil
            local b=supply.browse
            if b and not b.complete then supply.browse=nil redraw(supply)
            elseif b and b.busy then b.closed=true
            else supply.browse=nil end
        end
        return
    elseif event=="AUCTION_HOUSE_BROWSE_FAILURE" then
        if supply then supply.browse=nil redraw(supply) end
        return
    end
    local p,ah=activeMarket(),C_AuctionHouse
    if not p or not ah then return end
    if not matches(supply,p) then supply={owner=p,market=p.market,realm=p.realm,searches={},offers={}} end
    local s=supply
    if event=="AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
        browseResults(s,ah)
    elseif event=="AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        browseResults(s,ah,key)
    elseif event=="REPLICATE_ITEM_LIST_UPDATE" then
        if A.deferNativeResponse(observeSupply) then return end
        local ok,n=pcall(ah.GetNumReplicateItems)
        if not ok then n=nil end
        if A.nativeReplay(n) then return end
        -- The client may re-emit the event as uncached item details arrive.
        -- An own open request takes over a passive read of the same size.
        if s.job and s.job.size==n and (s.job.request or not A.nativeAwaiting()) then return end
        if s.job and s.job.request then return scanFailed(s,"changed") end
        if A.nativeWaitingRetry() then
            if not natural(n) or n==0 then return end
            A.clearNativeRetryWait()
        end
        s.browse=nil
        s.job=nil
        if type(ah.GetReplicateItemInfo)~="function" then return scanFailed(s,"api") end
        if not natural(n) or n==0 then
            local code=ok and "empty" or "count"
            if A.retryNativeScan(function()
                if supply==s then A.call(observeSupply,"REPLICATE_ITEM_LIST_UPDATE") end
            end,code,nil,true) then return end
            -- Before the first row an empty list is not yet an answer. Wait
            -- for the next notification until the response deadline.
            if A.nativeAwaiting() then return end
            return scanFailed(s,code)
        end
        local job={size=n,index=0,at=time(),units={},partial=false,newer={}}
        A.beginNativeRead(job)
        s.job=job
        if not pcall(batch,s,job) then scanFailed(s,"internal") end
    else
        if natural(key) and s.searches[key] then
            s.searches[key].invalid=true
            if s.offers[key] then s.offers[key]=nil redraw(s) end
        end
        local id,count=searchUnits(ah,key)
        if not id or not natural(count) then return end
        local row={at=time(),units=count,method="search"}
        remember(s,id,row)
        if natural(key) then readLevels(s,ah,id,row) end
        if s.browse then s.browse.newer[id]=true end
        s.last=row s.failed=nil
        expire(s,row.at)
        redraw(s)
    end
end
local observer=CreateFrame("Frame")
for _,event in ipairs({"PLAYER_LOGIN","PLAYER_LOGOUT","AUCTION_HOUSE_SHOW","AUCTION_HOUSE_CLOSED","REPLICATE_ITEM_LIST_UPDATE",
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED","AUCTION_HOUSE_BROWSE_RESULTS_ADDED","AUCTION_HOUSE_BROWSE_FAILURE",
    "COMMODITY_SEARCH_RESULTS_UPDATED","COMMODITY_SEARCH_RESULTS_ADDED","ITEM_SEARCH_RESULTS_UPDATED","ITEM_SEARCH_RESULTS_ADDED"}) do
    pcall(observer.RegisterEvent,observer,event)
end
observer:SetScript("OnEvent",function(_,...) A.call(observeSupply,...) end)

-- Copper on this character, independent of AH settlements and market changes.
-- Multiple notifications in a second describe one final balance.
local goldLimit,goldAge=2048,30*86400
local checkedHistory
local function addBalance(history,at,gold)
    local n=#history
    if n>0 and history[n].at==at then
        history[n]=nil
        n=n-1
    end
    if n==0 or history[n].gold~=gold then
        history[n+1]={at=at,gold=gold}
        if n>=goldLimit then table.remove(history,1) end
    end
end
function A.recordGold(p,event)
    if not p or p~=A.live or p.incompatible or A.call(UnitGUID,"player")~=A.lastCharacter then return end
    local now=time()
    local history=p.goldHistory
    -- Check saved rows once per character, then trim only as the window moves.
    if type(history)~="table" or history~=checkedHistory or
        (#history>0 and (history[1].at<now-goldAge or history[#history].at>now)) then
        local clean={}
        if type(history)=="table" then
            for _,point in ipairs(history) do
                if type(point)=="table" and A.calc.int(point.at) and A.calc.int(point.gold)
                    and point.at>=now-goldAge and point.at<=now
                    and (#clean==0 or point.at>=clean[#clean].at) then
                    addBalance(clean,point.at,point.gold)
                end
            end
        end
        history=clean
        p.goldHistory=history
        checkedHistory=history
    end
    local gold=A.call(GetMoney)
    local exact=event=="PLAYER_MONEY"
    if A.calc.int(gold) and (gold>0 or exact or not A.calc.int(p.gold) or p.gold==0) then
        A.saveBalance(p,gold,now,exact)
        addBalance(history,now,gold)
    end
end
-- Merge gold histories across all known characters into one account curve.
-- Carry each character's earliest known balance backward as baseline so
-- logging onto an alt for the first time does not invent a fake gold spike.
function A.accountGoldHistory(p)
    if not p or p~=A.live or p.offline then
        local h=p and p.goldHistory or {}
        local last=h[#h]
        return h,last and last.gold or (p and p.gold)
    end
    local now=time()
    local cutoff=now-goldAge
    local series={}
    local function addCharacter(key,c)
        if type(c)~="table" or c.offline then return end
        local pts={}
        if type(c.goldHistory)=="table" then
            for _,pt in ipairs(c.goldHistory) do
                if type(pt)=="table" and A.calc.int(pt.at) and A.calc.int(pt.gold)
                    and pt.at>=cutoff and pt.at<=now
                    and (#pts==0 or pt.at>=pts[#pts].at) then
                    addBalance(pts,pt.at,pt.gold)
                end
            end
        end
        if A.calc.int(c.gold) then
            local at=A.calc.int(c.goldAt) and math.min(now,c.goldAt) or (A.calc.int(c.updated) and math.min(now,c.updated) or 0)
            if #pts==0 then
                pts[1]={at=at,gold=c.gold}
            elseif pts[#pts].gold~=c.gold then
                addBalance(pts,math.max(pts[#pts].at,at>0 and at or now),c.gold)
            end
        end
        if #pts>0 then series[key]=pts end
    end
    for guid,c in pairs(A.characters or {}) do addCharacter(guid,c) end
    addCharacter(A.lastCharacter or "active",p)
    if A.walletSummary then
        local _,walletRows=A.walletSummary(p)
        for _,w in ipairs(walletRows or {}) do
            if w.guid and not series[w.guid] and A.calc.int(w.gold) then
                local at=A.calc.int(w.at) and math.min(now,w.at) or 0
                series[w.guid]={{at=at,gold=w.gold}}
            end
        end
    end
    local running,events,total={},{},nil
    for key,pts in pairs(series) do
        running[key]=pts[1].gold
        total=(total or 0)+pts[#pts].gold
        for _,pt in ipairs(pts) do
            if pt.at>0 then events[#events+1]={at=pt.at,key=key,gold=pt.gold} end
        end
    end
    if not next(running) then return {},nil end
    if #events==0 then return {{at=now,gold=total}},total end
    table.sort(events,function(a,b)
        if a.at~=b.at then return a.at<b.at end
        return tostring(a.key)<tostring(b.key)
    end)
    local combined={}
    local i,n=1,#events
    while i<=n do
        local t=events[i].at
        while i<=n and events[i].at==t do
            running[events[i].key]=events[i].gold
            i=i+1
        end
        local sum=0
        for _,v in pairs(running) do sum=sum+v end
        addBalance(combined,t,sum)
    end
    return combined,total
end
-- Money events can arrive faster than the deferred bag/profession scan.
-- Never read GetMoney() on PLAYER_LOGOUT: WoW can return 0 during teardown.
local wallet=CreateFrame("Frame")
for _,event in ipairs({"PLAYER_MONEY","PLAYER_ENTERING_WORLD"}) do
    wallet:RegisterEvent(event)
end
wallet:SetScript("OnEvent",function(_,event) A.recordGold(A.live,event) end)
