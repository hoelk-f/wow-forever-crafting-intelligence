-- Private analysis. No purchases, postings or other game actions.
local _,A=...
local C=A.calc
local floor,min=math.floor,math.min
local reasons={
    limit={"Absatzgrenze oder Testcharge","Sales limit or trial lot"}, minProfit={"Gewinn pro Vorgang","Profit per craft"},
    minUnit={"Stückgewinn","Unit profit"}, minROI={"Kapitalrendite","Return on investment"},
    minDaily={"Tagesabsatz","Daily sales"}, maxAge={"Datenalter","Data age"},
    maxHours={"Kapitalbindung","Capital tied up"}, minConfidence={"Konfidenz","Confidence"},
    profit={"Kein Gewinn","No profit"}, item={"Item fehlt","No item"},
    pending={"Gegenstandsdaten ausstehend","Item data pending"}
}
for code,pair in pairs(reasons) do C.reasons[code]=pair end

-- WoW Forever 71619. Copper for the entire merchant pack. The payout in
-- C_Item.GetItemInfo is unrelated. See docs/DATA-SOURCES.md and CATALOG.md.
local supplies={
    [2320]=10,[2321]=100,[4291]=500,[8343]=2000,[14341]=5000,
    [2324]=25,[2604]=50,[2605]=100,[6260]=50,[6261]=1000,[2325]=1000,
    [4340]=350,[4341]=500,[4342]=2500,[10290]=2500,
    [4289]=50,[2880]=100,[3466]=2000,[3857]=500,[4399]=200,[4400]=2000,
    [2678]=10,[2692]=40,[3713]=160,
    [3371]=20,[3372]=200,[8925]=2500,[18256]=30000,
    [16072]=10000,[16083]=10000,[16084]=10000,[8932]=4000,
}
local fivePack={[2678]=true,[3371]=true,[3372]=true,[8925]=true,[18256]=true,[8932]=true}
local function positive(n,cap) return C.int(n) and n>0 and n<=cap end
local function validPack(cost,size) return positive(cost,10000000000) and positive(size,1000) end
local function supplyProfile(p)
    return type(p)=="table" and not p.incompatible and not p.offline and p.build=="71619"
end
local function currentCharacter(p)
    return p==A.p and p==A.live and A.lastCharacter and UnitGUID("player")==A.lastCharacter
end
function A.vendorOffer(p,id,baseOnly)
    if not supplyProfile(p) or not positive(id,2147483647) then return nil end
    -- A.project keeps the character's history reference. Reputation discounts
    -- belong to that character alone.
    if not baseOnly and type(p.supplyOffers)=="table" then
        local offer=p.supplyOffers[id]
        local live=A.live
        if type(offer)=="table" and offer.build==p.build and validPack(offer.cost,offer.size)
            and supplyProfile(live) and (p==live or p.history and p.history==live.history)
            and currentCharacter(live) then
            return offer.cost,offer.size
        end
    end
    if supplies[id] then return supplies[id],fivePack[id] and 5 or 1 end
    return nil
end

local function reagentIDs(p)
    local ids={}
    if type(p.recipes)~="table" or type(p.professions)~="table" then return ids end
    -- Include inputs of intermediate recipes and their alternative materials.
    for _,r in pairs(p.recipes) do
        if type(r)=="table" and r.learned and not r.actor and p.professions[r.prof] and type(r.inputs)=="table" then
            for id,n in pairs(r.inputs) do
                if positive(id,2147483647) and positive(n,2147483647) then
                    ids[id]=true
                    local extras=type(r.alternatives)=="table" and r.alternatives[id]
                    if type(extras)=="table" then
                        for _,alt in ipairs(extras) do
                            if positive(alt,2147483647) then ids[alt]=true end
                        end
                    end
                end
            end
        end
    end
    return ids
end
local function merchantPack(i)
    local get=type(C_MerchantFrame)=="table" and C_MerchantFrame.GetItemInfo
    if type(get)=="function" then
        local ok,v=pcall(get,i)
        if ok and type(v)=="table" then
            if v.numAvailable==-1 and v.isPurchasable==true and v.hasExtendedCost==false
                and not v.currencyID and not v.spellID then return v.price,v.stackCount end
            return
        end
    end
    if type(GetMerchantItemInfo)=="function" then
        local ok,_,_,cost,size,stock,canBuy,_,extended,currency=pcall(GetMerchantItemInfo,i)
        if ok and stock==-1 and canBuy==true and extended==false and not currency then return cost,size end
    end
end
local function readMerchant()
    local p=A.live
    if not supplyProfile(p) or not currentCharacter(p)
        or type(GetMerchantNumItems)~="function" or type(GetMerchantItemID)~="function" then return end
    local ok,count=pcall(GetMerchantNumItems)
    if not ok or not positive(count,1000) then return end
    local ids,offers=nil,{}
    for i=1,count do
        local valid,id=pcall(GetMerchantItemID,i)
        if valid and positive(id,2147483647) then
            if not supplies[id] and not ids then ids=reagentIDs(p) end
            if supplies[id] or ids[id] then
                local cost,size=merchantPack(i)
                if validPack(cost,size) then
                    local old=offers[id]
                    if not old or cost*old.size<old.cost*size or cost*old.size==old.cost*size and size<old.size then
                        offers[id]={build=p.build,cost=cost,size=size}
                    end
                end
            end
        end
    end
    if not currentCharacter(p) then return end
    local saved=type(p.supplyOffers)=="table" and p.supplyOffers or {}
    local changed=false
    for id,offer in pairs(offers) do
        local old=saved[id]
        if type(old)~="table" or old.build~=offer.build or old.cost~=offer.cost or old.size~=offer.size then
            saved[id]=offer
            changed=true
        end
    end
    if changed then
        p.supplyOffers=saved
        if type(A.onSupplyChanged)=="function" then A.onSupplyChanged(p) end
    end
end
-- The pricing module also runs standalone without client frames.
if type(CreateFrame)=="function" then
    local merchant=CreateFrame("Frame")
    merchant:RegisterEvent("MERCHANT_SHOW")
    merchant:RegisterEvent("MERCHANT_UPDATE")
    merchant:SetScript("OnEvent",readMerchant)
end

function A.preset()
    return {budget=500000,minProfit=300,minDaily=500,minROI=20,maxHours=24}
end

local function blocked(code)
    return {reason=code,excluded={code},recommend=0,shopping={},vendor={},inventory={},actions={}}
end

local function percent(n,pct)
    return floor(n/100)*pct+floor(n%100*pct/100)
end

-- Monotonic search includes the fee rounding step even at very low prices.
local function breakEven(cost,units,bp)
    local lo,hi=0,1
    while true do
        local gross=hi*units
        if not C.int(gross) then return nil end
        if gross-C.fee(gross,bp)>=cost then break end
        hi=hi*2
    end
    while lo<hi do
        local mid=lo+floor((hi-lo)/2)
        local gross=mid*units
        if gross-C.fee(gross,bp)>=cost then hi=mid else lo=mid+1 end
    end
    return lo
end

local function analyze(x,old,r,item,n)
    local p,o=x.p,x.o
    if not C.int(n) or n==0 then return blocked("range") end
    local s,err,units
    local npc=not r and o.npc
    if r then
        if o.prof and r.prof~=o.prof then return blocked("profession") end
        item=r.output
        if C.int(r.yield) and r.yield>0 then units=n*r.yield end
        s,err=C.produce(x,old,r,n)
    else
        if not item then return blocked("item") end
        units=n
        s,err=C.buy(x,old,item,n,true)
    end
    if not s then return blocked(err) end
    local price
    if npc then price=(p.npc or {})[item] else price=p.prices[item] end
    local actions={}
    for i=#old.actions+1,#s.actions do actions[#actions+1]=s.actions[i] end
    -- The final action carries the chosen input per craft. Keep this even
    -- when a comparison later discards the actionable production steps.
    local inputs=r and actions[#actions] and actions[#actions].inputs
    local function partial(reason)
        local out=blocked(reason)
        out.id,out.item,out.units,out.crafts=r and r.id,item,units,n
        out.actor,out.price=r and r.actor or "self",price
        out.cash,out.cost=s.cash-old.cash,s.cost and s.cost-old.cost
        out.time=s.time and s.time-old.time
        out.inventory=C.diff(old.inventory,s.inventory)
        out.shopping=C.diff(old.shopping,s.shopping)
        out.vendor=C.diff(old.vendor,s.vendor)
        out.actions,out.inputs=actions,inputs
        return out
    end
    if not item or not units then return partial("yield") end
    if (p.bound or {})[item] then return partial("bound") end
    if not C.int(price) or (npc and price==0) then return partial("sale") end
    local bp=npc and 0 or p.fee
    local lost=npc and 0 or units*(p.lost or 0)
    local deposit=npc and 0 or units*(p.deposit or 0)
    local gross=units*price
    if not C.int(gross) or not C.int(units) or not C.int(lost) then return blocked("range") end
    local fee=C.fee(gross,bp)
    if not fee then return partial("fee") end
    if not s.cost then return partial("replacement") end
    local net=gross-fee-lost
    local cash,cost=s.cash-old.cash,s.cost-old.cost
    local profit=net-cost
    if not C.int(math.abs(profit)) then return blocked("range") end
    local seconds=s.time and s.time-old.time
    local metric=(p.metrics or {})[item] or {}
    s.deposit=s.deposit+deposit
    s.revenue=s.revenue+net
    C.add(s.sold,item,units)
    local excluded={}
    local function reject(code) if code then excluded[#excluded+1]=code end end
    reject(C.guard(x,s))
    local pending=p.unknownItems or {}
    local unresolved=pending[item]
    for _,field in ipairs({"shopping","vendor","inventory"}) do
        for id,qty in pairs(s[field]) do
            if qty~=(old[field][id] or 0) and pending[id] then unresolved=true end
        end
    end
    for i=#old.actions+1,#s.actions do
        local intermediate=p.recipes[s.actions[i].id]
        if intermediate and pending[intermediate.output] then unresolved=true end
    end
    if unresolved then reject("pending") end
    if not npc then
        local cap=(p.limit or {})[item]
        if metric.share and metric.daily then
            local share=C.fee(metric.daily,metric.share)
            if metric.share==10000 then share=metric.daily end
            if share then cap=min(cap or share,share) end
        end
        cap=cap or (o.trial and o.trial>0 and o.trial or 1)*(r and r.yield or 1)
        if s.sold[item]>cap then reject("limit") end
    end
    local roi=cost>0 and profit/cost*100 or nil
    if o.minProfit and profit<o.minProfit*n then reject("minProfit") end
    if o.minUnit and profit<o.minUnit*units then reject("minUnit") end
    if o.minROI and (not roi or profit*100<o.minROI*cost) then reject("minROI") end
    if o.minDaily and (not metric.daily or metric.daily<o.minDaily) then reject("minDaily") end
    if o.maxAge and (not metric.age or metric.age>o.maxAge) then reject("maxAge") end
    if o.maxHours and (not metric.hours or metric.hours>o.maxHours) then reject("maxHours") end
    if o.minConfidence and (not metric.confidence or metric.confidence<o.minConfidence) then reject("minConfidence") end
    if profit<=0 then reject("profit") end
    local function scenario(unitPrice)
        local sales=units*unitPrice
        local cut=C.fee(sales,bp)
        if cut then return sales-cut-lost-cost end
    end
    local levels=C.levels(x,item)
    local offered=levels and 0
    for _,tier in ipairs(levels or {}) do offered=offered+tier[2] end
    return {id=r and r.id,item=item,units=units,crafts=n,actor=r and r.actor or "self",price=price,
        gross=gross,fee=fee,lost=lost,deposit=deposit,net=net,cash=cash,cost=cost,profit=profit,roi=roi,
        unitProfit=profit/units,craftProfit=profit/n,time=seconds,perMinute=seconds and seconds>0 and profit/seconds*60 or nil,
        breakEven=breakEven(cost+lost,units,bp),drop5=scenario(percent(price,95)),drop10=scenario(percent(price,90)),
        medianProfit=metric.median and scenario(metric.median),
        conservative=scenario(min(metric.median or price,percent(price,95))),
        age=metric.age,confidence=metric.confidence,daily=metric.daily,hours=metric.hours,competition=metric.competition,
        offered=offered,inventory=C.diff(old.inventory,s.inventory),shopping=C.diff(old.shopping,s.shopping),
        vendor=C.diff(old.vendor,s.vendor),actions=actions,inputs=inputs,reason=excluded[1],excluded=excluded,
        recommend=#excluded==0 and n or 0},s
end

function A.analyze(p,r,n,opts)
    if not r then return blocked("recipe") end
    local result=analyze(C.new(p,opts),C.ledger(),r,nil,n)
    return result
end

function A.flip(p,id,n,opts)
    local result=analyze(C.new(p,opts),C.ledger(),nil,id,n)
    return result
end

function A.batch(p,opts)
    local x=C.new(p,opts)
    local s,steps,excluded=C.ledger(),{},{}
    local drop5,drop10,limited=0,0,false
    local ids=C.keys(p.recipes)
    for round=1,500 do
        excluded={}
        local best,candidate
        local function consider(k,r,item)
            local quote,state=analyze(x,s,r,item,1)
            if quote.recommend==0 then
                excluded[k]=quote.excluded
            elseif not best or quote.profit>best.profit or (quote.profit==best.profit and quote.cash<best.cash) then
                best,candidate=quote,state
            end
        end
        for _,id in ipairs(ids) do
            if not C.tick(x) then limited=true break end
            consider(id,p.recipes[id])
        end
        for _,id in ipairs(x.o.flips or {}) do
            if not C.tick(x) then limited=true break end
            consider("item:"..id,nil,id)
        end
        if limited or not best then break end
        s=candidate
        steps[#steps+1]=best
        drop5=drop5+best.drop5
        drop10=drop10+best.drop10
        if round==500 then limited=true end
    end
    return {steps=steps,cash=s.cash,cost=s.cost,profit=s.revenue-s.cost,deposit=s.deposit,time=s.time,
        inventory=s.inventory,shopping=s.shopping,vendor=s.vendor,excluded=excluded,limited=limited,
        drop5=drop5,drop10=drop10,actions=s.actions}
end


-- Stable short references for /mia basis. A position shifts whenever a
-- newer entry arrives, a reference never does. Older rows get one once.
function A.journalRefs(p)
    local top=C.int(p.journalSeq) and p.journalSeq or 0
    for _,e in ipairs(p.journal) do
        if C.int(e.ref) and e.ref>top then top=e.ref end
    end
    for i=#p.journal,1,-1 do
        local e=p.journal[i]
        if not C.int(e.ref) or e.ref==0 then top=top+1 e.ref=top end
    end
    p.journalSeq=top
    return top
end
-- Invoices carry the item name only. Compare it with the client's name.
local function itemName(id)
    local item=A.items and A.items[id]
    if item and type(item.title)=="string" then return item.title end
    local get=type(C_Item)=="table" and C_Item.GetItemInfo or GetItemInfo
    if type(get)=="function" then
        local ok,name=pcall(get,id)
        if ok and type(name)=="string" and name~="" then return name end
    end
    if A.requestItemData then A.requestItemData(id) end
end
-- A confirmed seller invoice settles the oldest earlier "sold" status of the
-- same item and quantity. Each invoice settles at most one status and keeps
-- its ID, so later reads and stale auction lists leave the journal unchanged.
function A.settleSales(p)
    local journal=type(p)=="table" and type(p.journal)=="table" and p.journal
    if not journal then return false end
    local open={}
    for i=#journal,1,-1 do
        local e=journal[i]
        if e.kind=="sold" and not e.confirmed and positive(e.item,2147483647) and positive(e.quantity,2147483647)
            and C.int(e.at) then open[#open+1]=e end
    end
    if #open==0 then return false end
    local names,drop,changed={},{},false
    for i=#journal,1,-1 do
        local sale=journal[i]
        if sale.kind=="sale" and sale.confirmed and not sale.settles and type(sale.title)=="string" and C.int(sale.at) then
            for k,sold in ipairs(open) do
                if sold.at<=sale.at and sold.quantity==sale.quantity then
                    if names[sold.item]==nil then names[sold.item]=itemName(sold.item) or false end
                    if names[sold.item]==sale.title then
                        table.remove(open,k)
                        drop[sold]=true
                        sale.settles=sold.id
                        sale.item=sale.item or sold.item
                        changed=true
                        break
                    end
                end
            end
            if #open==0 then break end
        end
    end
    for i=#journal,1,-1 do
        if drop[journal[i]] then table.remove(journal,i) end
    end
    return changed
end
-- Only the caller can attest a transaction. An auction status "sold" is not
-- a settlement. A.settleSales replaces it with its confirmed invoice.
function A.record(p,event)
    local kinds={purchase=true,sold=true,sale=true,expired=true,cancelled=true}
    if type(event)~="table" or not kinds[event.kind] or type(event.id)~="string"
        or #event.id==0 or #event.id>200 or not C.int(event.at) then return false,"invalid" end
    local entry={id=event.id,kind=event.kind,at=event.at}
    for _,field in ipairs({"item","quantity","gross","fee","cost","expires"}) do
        if C.int(event[field]) then entry[field]=event[field] end
    end
    if entry.item==0 then entry.item=nil end
    if type(event.title)=="string" and #event.title<=256 then entry.title=event.title end
    if type(event.mail)=="string" and #event.mail<=200 then entry.mail=event.mail end
    if type(event.settles)=="string" and #event.settles<=200 and entry.kind=="sale" then entry.settles=event.settles end
    entry.confirmed=event.confirmed==true and entry.kind~="sold" and (entry.quantity or 0)>0
        and (entry.item~=nil or (entry.title~=nil and #entry.title>0))
    if entry.kind=="sale" then
        entry.confirmed=entry.confirmed and entry.gross~=nil and entry.fee~=nil and entry.gross>=entry.fee
        if entry.confirmed then
            entry.revenue=entry.gross-entry.fee
            if entry.cost then entry.profit=entry.revenue-entry.cost end
        end
    elseif entry.kind=="purchase" then
        entry.confirmed=entry.confirmed and entry.gross~=nil
    end
    p.journal=p.journal or {}
    local ref
    for i,old in ipairs(p.journal) do
        -- A settled status never returns from a stale list of owned auctions.
        if entry.kind=="sold" and old.settles==entry.id then return false,"duplicate" end
        if old.id==entry.id then
            local settlement=old.kind=="sold" and entry.kind=="sale"
            local proof=old.kind==entry.kind and not old.confirmed
            -- A corrected cost basis replaces the previous one.
            local costProof=old.kind=="sale" and entry.kind=="sale" and old.confirmed
                and entry.cost and entry.cost~=old.cost and old.gross==entry.gross and old.fee==entry.fee
                and old.quantity==entry.quantity and old.item==entry.item
            if not entry.confirmed or not (settlement or proof or costProof) then return false,"duplicate" end
            ref=old.ref
            if old.kind==entry.kind then entry.settles=entry.settles or old.settles end
            entry.mail,entry.expires=entry.mail or old.mail,entry.expires or old.expires
            table.remove(p.journal,i)
            break
        end
    end
    entry.ref=C.int(ref) and ref>0 and ref or A.journalRefs(p)+1
    if entry.ref>(p.journalSeq or 0) then p.journalSeq=entry.ref end
    local i=1
    while p.journal[i] and p.journal[i].at>entry.at do i=i+1 end
    table.insert(p.journal,i,entry)
    while #p.journal>1000 do table.remove(p.journal) end
    return true,entry
end
