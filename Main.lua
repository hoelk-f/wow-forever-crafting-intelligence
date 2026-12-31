local name,A=...
A.cmd="ci" A.saved=name.."DB"
A.readOnlyPrices=true A.ownInventory=true
local tr,m=A.t,A.money
-- Keep numeric data unformatted until display, independently of client language.
function A.decimal(n,places,fixed)
    local s=string.format("%."..places.."f",n):gsub("%.",",")
    if not fixed then s=s:gsub("0+$",""):gsub(",$","") end
    return s
end
function A.formatQuantity(n)
    if not n then return "—" end
    local s=A.decimal(n,3)
    local whole,part=s:match("^(%d+)(.*)$")
    if not whole then return s end
    return whole:reverse():gsub("(%d%d%d)","%1 "):reverse():gsub("^ ","")..part
end
function A.itemLabel(p,id)
    if not id then return "—" end
    return (A.items[id] and A.items[id].title) or ("#"..id)
end
local product=tr("Produkt","Product")
local function page(title) return {title,product,tr("Kosten","Cost"),tr("Preis/Stk.","Price/unit"),tr("Gewinn","Profit"),"ROI"} end
A.views={
    page(tr("Herstellung","Crafting")),page(tr("Zwischenware","Intermediate")),page(tr("Erz → Barren","Smelting")),
    page(tr("Entzaubern","Disenchant")),page(tr("Unter NPC","Below NPC")),page("AH-Flips"),A.shopTab,
    page(tr("Produktion","Batch")),
    {tr("Verlauf","History"),product,tr("Art","Kind"),tr("Stück","Units"),tr("Erlös","Revenue"),tr("Realisiert","Realized")},
    false, -- Retired Alts tab. Keep the remaining view IDs stable.
    page(tr("Ungelernt","Unlearned")),A.stockTab,
    {tr("Zeit & Absatz","Time & sales"),product,tr("Sekunden","Seconds"),tr("Gewinn/min","Profit/min"),tr("Gewinn","Profit"),tr("Empfohlen","Suggested")},
    {tr("Markt","Market"),product,tr("Preis/Stk.","Price/unit"),tr("Konkurrenz","Competition"),tr("Alter (s)","Age (s)"),tr("Konfidenz","Confidence")},
    {tr("Stückwerte","Unit values"),product,tr("Stk./Vorgang","Yield"),tr("Gebühren","Fees"),tr("Gewinn/Stk.","Profit/unit"),tr("Je Vorgang","Per craft")},
    {tr("AH-Scanner","AH scanner"),product,tr("Preis/Stk.","Price/unit"),tr("Zum Vorscan","vs prev. scan"),tr("Auktionen","Auctions"),tr("Im AH","In AH")}
}
A.hint=tr("preset || reset || filter budget 500000 || Hilfe für weitere Befehle",
          "preset || reset || filter budget 500000 || Help for more commands")
A.help={tr("preset = Hoher Durchsatz || reset = Filter löschen","preset = High throughput || reset = clear filters"),
    "filter budget/minprofit/minunit/minroi/mindaily/maxage/maxhours/minconfidence/trial/seconds N",
    "filter known/direct/available/stock/chain on/off || export off/recipes/stock/both",
    "lost N || deposit N || basis #N COST",
    "volume ITEM D1,D2,D3,D4,D5,D6,D7 HOURS CONFIDENCE COMPETITION SHARE_BP",
    "page N || watch ITEM || kind RECIPE smelt/intermediate/disenchant/craft || seconds RECIPE N"}
local keys={budget="budget",minprofit="minProfit",minunit="minUnit",minroi="minROI",mindaily="minDaily",
    maxage="maxAge",maxhours="maxHours",minconfidence="minConfidence",trial="trial",seconds="seconds"}
local flags={known=true,direct=true,available=true,stock=true,chain=true}
function A.wantsPage() return A.view==5 or A.view==6 or A.view==7 or A.view==8 end
function A.extra(op,arg)
    local p=A.p
    local o=p.options
    if op=="reset" then p.options={}
    elseif op=="preset" then p.options=A.preset()
    elseif op=="volume" then return A.dailyEvidence(p,arg)
    elseif op=="filter" then
        local k,v=arg:match("^(%a+) (%w+)$")
        if keys[k] and v:match("^%d+$") and tonumber(v)<=10000000000 and (k~="trial" or tonumber(v)>=1) then o[keys[k]]=tonumber(v)
        elseif flags[k] and (v=="on" or v=="off") then o[k]=v=="on"
        else return end
    elseif op=="export" and (p.market or arg=="off") and ({off=true,recipes=true,stock=true,both=true})[arg] then
        p.export=arg~="off" and arg or nil A.afterScan(p)
    elseif op=="basis" then
        -- N is the number shown after # in the journal, not the position.
        local ref,cost=arg:match("^#?(%d+) (%d+)$")
        ref=tonumber(ref)
        local e
        if ref and type(p.journal)=="table" then
            A.journalRefs(p)
            for _,entry in ipairs(p.journal) do
                if entry.ref==ref then e=entry break end
            end
        end
        if not e or e.kind~="sale" or not e.confirmed or tonumber(cost)>1000000000000 then return end
        local copy=A.copy(e) copy.cost=tonumber(cost)
        return A.record(p,copy)
    elseif op=="page" and arg:match("^%d+$") and tonumber(arg)>0 and tonumber(arg)<=300 then
        p.page=tonumber(arg)
        A.scan(false)
    elseif op=="watch" and arg:match("^%d+$") and tonumber(arg)>0 and tonumber(arg)<=2147483647 then
        p.watch=p.watch or {} p.watch[tonumber(arg)]=true
        A.scan(false)
    elseif op=="seconds" or op=="kind" then
        local id,v=arg:match("^(%d+) (%w+)$")
        id=tonumber(id)
        if not p.recipes[id] then return end
        p.scenarios=p.scenarios or {} p.scenarios[id]=p.scenarios[id] or {}
        if op=="seconds" and v:match("^%d+$") and tonumber(v)>0 and tonumber(v)<100000 then p.scenarios[id].seconds=tonumber(v)
        elseif op=="kind" and ({smelt=true,intermediate=true,disenchant=true,craft=true})[v] then p.scenarios[id].kind=v
        else return end
    elseif (op=="lost" or op=="deposit") and arg:match("^%d+$") and tonumber(arg)<10000000000 then p[op]=tonumber(arg)
    else return end
    return true
end
-- Index only complete recipes from the active character.
function A.componentIndex(p,tick)
    local byItem={}
    for _,id in ipairs(A.calc.keys(p.recipes)) do
        local r=p.recipes[id]
        if r.learned and not r.incomplete and not r.pending and not r.actor
            and A.calc.int(r.output) and r.output>0 and A.calc.int(r.yield) and r.yield>0
            and type(r.inputs)=="table" and next(r.inputs) and not r.inputs[r.output] then
            local list=byItem[r.output] or {}
            list[#list+1]={id=id,yield=r.yield,inputs=r.inputs}
            byItem[r.output]=list
        end
        tick()
    end
    return byItem
end
-- Show the ingredients for making the full quantity, including rounding up
-- multi-output crafts. This is a breakdown, not a second shopping list.
function A.componentParts(index,row,item,amount)
    local sources=index and index[item]
    if not sources or item==row.item then return end
    local source,choice
    for _,candidate in ipairs(sources) do
        if not candidate.inputs[row.item] then
            -- Prefer the subcraft used by the quote, otherwise the first recipe by ID.
            source=source or candidate
            for _,action in ipairs(row.quote and row.quote.actions or {}) do
                if action.id==candidate.id then
                    source,choice=candidate,action
                    break
                end
            end
            if choice then break end
        end
    end
    if not source then return end
    local runs=math.ceil(amount/source.yield)
    local parts={}
    for id,n in pairs(choice and choice.inputs or source.inputs) do
        if not A.calc.int(id) or id==0 or id==item or id==row.item
            or not A.calc.int(n) or n==0 or not A.calc.int(runs*n) then return end
        parts[id]=runs*n
    end
    return parts
end
-- Compare two ways to buy the displayed amount. The component preview must
-- never add its purchases to the recipe's quote or consume bag inventory.
function A.materialOffer(p,id,amount,owner)
    local unit=p.prices[id]
    local cost,size=A.vendorOffer(owner or p,id)
    local total=unit and unit*amount
    if unit and p.tiers[id] then
        -- A pack can list only a few items at the advertised minimum.
        local levels=A.calc.levels({p=p,tiers={}},id)
        local left=amount
        total=0
        for _,tier in ipairs(levels) do
            local take=math.min(left,tier[2])
            total=total+take*tier[1]
            left=left-take
            if left==0 then break end
        end
        if left>0 then total=nil end
    end
    local buyFrom
    if cost and (not total or math.ceil(amount/size)*cost<=total) then
        buyFrom="vendor"
    elseif total then
        buyFrom="ah"
    end
    return unit,cost,size,buyFrom
end
function A.addItems(p,items)
    if A.view==5 or A.view==6 then A.liveOffers(p,items) end
    if A.view==12 then
        for id in pairs(p.stock or {}) do items[id]=true end
        for id,n in pairs(p.bank or {}) do if n>0 then items[id]=true end end
    end
end
-- A profession by itself is insufficient: Mining also includes non-smelt
-- crafts. Match explicit recipe verbs, retaining the user's classification.
local function isSmelt(r)
    if r.kind then return r.kind=="smelt" end
    local title=(r.name or ""):lower()
    return title:match("^smelt%s+%S") or title:match("%sverhütten$") or title:match("%sschmelzen$")
end
local function reasons(codes)
    local words={}
    for _,code in ipairs(codes or {}) do words[#words+1]=A.reason(code) end
    return table.concat(words,", ")
end
-- A price is an observation, even if the last profession scan forbids crafting.
-- A display-only estimate must never change the recipe used by the planner.
local function displayQuote(p,r,n,o,view)
    local test=r
    if not r.learned and (view==11 or o.known==false) then test=A.copy(r) test.learned=true end
    local v=A.analyze(p,test,n,o)
    if test~=r then
        v.recommend=0
        table.insert(v.excluded,"unlearned")
    elseif v.reason=="requirement" and r.learned and not r.actor then
        local missing={}
        for _,name in ipairs(r.required or {}) do
            if not (p.flags or {})[name] then missing[#missing+1]=name end
        end
        if #missing>0 then
            local preview=A.copy(r)
            preview.required=nil
            v=A.analyze(p,preview,n,o)
            if v.reason~="requirement" then table.insert(v.excluded,1,"requirement") end
            v.reason,v.missing,v.recommend="requirement",missing,0
            v.actions,v.shopping,v.inventory,v.vendor={},{},{},{}
        end
    end
    v.price=v.price or p.prices[r.output]
    if v.price and p.metrics[r.output] then v.age=p.metrics[r.output].age end
    return v
end
local function quote(p,r,id,v,view)
    if r and v.inputs then
        r=A.copy(r)
        r.inputs=v.inputs
    end
    local label=r and r.name or A.item(p,id)
    local actions={}
    for _,a in ipairs(v.actions or {}) do
        actions[#actions+1]=a.crafts.."× "..p.recipes[a.id].name.." ("..(a.actor=="self" and tr("selbst","self") or a.actor)..")"
    end
    local row={label,m(v.cost),m(v.price),m(v.profit),v.roi and A.decimal(v.roi,2,true).."%" or "?%",sort={[2]=v.cost,[3]=v.price,[4]=v.profit,[5]=v.roi}}
    if view==13 then row={label,v.time,m(v.perMinute),v.profit,v.recommend,sort={[3]=v.perMinute}}
    elseif view==14 then row={label,p.prices[id],v.competition,v.age,v.confidence}
    elseif view==15 then row={label,r and r.yield,m(v.fee),m(v.unitProfit),m(v.craftProfit),sort={[3]=v.fee,[4]=v.unitProfit,[5]=v.craftProfit}} end
    row.item=id row.id=r and r.id row.icon=r and r.icon
    row.quote=v row.recipe=r
    local excluded=reasons(v.excluded)
    row.detail=label.." "..A.item(p,id).." || "..(p.source[id] or "?").." || "..(v.units or "?").."×"..
        (excluded~="" and " || "..excluded or "").."\n"..
        tr("Umsatz ","Gross ")..m(v.gross).." − "..m(v.fee).." − "..m(v.lost).." = "..m(v.net).." || "..tr("Einkauf ","Cash ")..m(v.cash).."\n"..
        "Break-even "..m(v.breakEven).." || −5% "..m(v.drop5).." || −10% "..m(v.drop10).." || "..tr("Kaution ","Deposit ")..m(v.deposit).."\n"..
        tr("Je Stück ","Per unit ")..m(v.unitProfit).." || "..tr("Je Vorgang ","Per craft ")..m(v.craftProfit).." || "..tr("Vorschlag ","Suggested ")..(v.recommend or 0).."\n"..
        "AH "..A.formatList(p,v.shopping).." || NPC "..A.formatList(p,v.vendor).." || "..tr("Bestand ","Stock ")..A.formatList(p,v.inventory).."\n"..
        table.concat(actions,", ").."\n"..(r and A.materials(p,r,v.crafts or 1) or "Median "..m(v.medianProfit).." || "..tr("Vorsichtig ","Conservative ")..m(v.conservative))
    row.detail=row.detail..A.historyDetail(p,id)
    if r and r.actor then row.detail=r.actor.." || "..A.age(r.lastSeen).."\n"..row.detail end
    return row
end
local function usedItems(recipes,view)
    if view~=2 then return end
    local used={}
    for _,r in pairs(recipes) do
        for id in pairs(r.inputs) do used[id]=true end
        for _,alts in pairs(r.alternatives or {}) do
            for _,id in ipairs(alts) do used[id]=true end
        end
    end
    return used
end
local function matches(r,view,o,used)
    if o.prof and o.prof~=r.prof then return false end
    return (view==1 or view>=13) and (r.learned and not r.actor or o.known==false)
        or view==2 and (used[r.output] or r.kind=="intermediate")
        or view==3 and isSmelt(r) or view==4 and r.kind=="disenchant"
        or view==11 and not r.learned
end
local function filtered(options)
    if options.available or options.direct then return true end
    for _,key in pairs(keys) do
        if key~="trial" and options[key] then return true end
    end
    return false
end
function A.rows(p,view,prof,n,tick)
    if not A.views[view] then return {} end
    if view==16 then return A.nativeRows(p,tick) end
    if view==9 then return A.ledgerRows(p,A.journalScope~="char") end
    if view==12 then return A.stockRows(p,tick) end
    local rows={}
    local o=A.copy(p.options) o.prof=prof o.tick=tick o.budget=o.budget or p.gold
    -- Explicit craft counts in Crafting should not be hidden by the implicit
    -- trial=1 fallback when another filter (such as budget) is active.
    if view==1 and o.trial==nil and A.calc.int(n) and n>1 then o.trial=n end
    local hint=tr("Bestätige Region, Regeltyp, Fraktions-AH und Gebühr mit market. Siehe Hilfe.",
        "Confirm region, ruleset, faction AH and fee with market. See Help.")
    if not p.market or not p.fee then
        for _,r in pairs(p.recipes) do
            if r.learned and (not prof or prof==r.prof) and view==1 then
                local cost=A.cost(p,r,n,false,tick)
                rows[#rows+1]={r.name,m(cost),cost=cost,sort={[2]=cost},item=r.output,id=r.id,icon=r.icon,recipe=r,
                    detail=hint.."\n"..A.item(p,r.output).." || "..A.materials(p,r,n)}
            end
        end
        return rows,hint,hint
    end
    local rejected={}
    local function reject(codes) for _,v in ipairs(codes or {}) do rejected[v]=true end end
    local function unavailable()
        local a={}
        for reason in pairs(rejected) do a[#a+1]=A.reason(reason) end
        table.sort(a)
        return #a>0 and table.concat(a,", ") or tr("Keine passenden Daten. Rezept, Preis oder Angebotsstufen prüfen.","No matches. Check recipe, price or tiers.")
    end
    local summary=tr("Budget ","Budget ")..m(o.budget)
    if p.pages and p.pages>0 and A.wantsPage() then
        summary="page "..(p.page or 1).."/"..p.pages.." || "..summary
    end

    local batch
    if view==7 or view==8 then
        o.flips=not prof and A.calc.keys(p.tiers or {}) or {}
        batch=A.batch(p,o)
        summary=(p.pages and ("page "..(p.page or 1).."/"..p.pages.." || ") or "")..tr("Näherung || Einkauf ","Approx. || cash ")..m(batch.cash).." || "..tr("Gewinn ","Profit ")..m(batch.profit).." || −5% "..m(batch.drop5).." || −10% "..m(batch.drop10)
        for _,codes in pairs(batch.excluded) do reject(codes) end
        if o.prof then summary=summary.." || "..tr("Berufsfilter","Profession filter") end
        if view==7 then return A.shopping(p,batch,tick),summary,unavailable(),batch end
        for _,v in ipairs(batch.steps) do rows[#rows+1]=quote(p,p.recipes[v.id],v.item,v,view) tick() end
    else
        local filter=filtered(p.options)
        local function include(r,id,v)
            reject(v.excluded)
            if (not filter or v.recommend>0) and (view~=5 or v.recommend>0) then
                local row=quote(p,r,id,v,view)
                if p.unknownItems[id] then row.detail=tr("Itemdaten ausstehend","Awaiting item data").."\n"..row.detail end
                rows[#rows+1]=row
            end
            tick()
        end
        if view==5 or view==6 then
            A.liveOffers(p,nil,p.tiers)
            o.npc=view==5
            for _,id in ipairs(A.calc.keys(p.tiers or {})) do include(nil,id,A.flip(p,id,n,o)) end
        else
            local used=usedItems(p.recipes,view)
            for _,key in ipairs(A.calc.keys(p.recipes)) do
                local r=p.recipes[key]
                if matches(r,view,o,used) then
                    include(r,r.output,displayQuote(p,r,n,o,view))
                end
            end
        end
    end
    return rows,summary,unavailable(),batch
end

-- A regional mean describes a typical AH. Keep it outside metrics.daily so
-- it cannot silently change local market filters, budgets or sales limits.
local salesMaxAge=14*86400
local function salesPack(p)
    local data=ForeverMarketSalesDB
    if not A.validMarket(p,p.market) then return nil,"unset" end
    if type(data)~="table" then return nil,"none" end
    local region,rule=p.market:match("^live:(%a+):(%a+):")
    if data.schema~=1 or data.flavor~="forever" or not region or region~=data.region
        or rule=="hardcore" or type(data.daily)~="table" or type(data.created)~="number"
        or type(data.expires)~="number" or data.created>time() or data.expires~=data.created+259200 then
        return nil,"rejected"
    end
    if data.expires<=time() then return nil,"expired" end
    return data,region
end
local function bundledSales(p)
    if not A.validMarket(p,p.market) then return nil,"unset" end
    local pack=A.bundledSales
    if type(pack)~="table" then return nil,"none" end
    local region,rule=p.market:match("^live:(%a+):(%a+):")
    if pack.schema~=1 or pack.flavor~="forever" or not region or rule=="hardcore"
        or type(pack.regions)~="table" then return nil,"rejected" end
    local entry=pack.regions[region]
    if type(entry)~="table" then return nil,"none" end
    local maxAge=type(pack.maxAge)=="number" and pack.maxAge>=86400 and pack.maxAge<=salesMaxAge
        and pack.maxAge==math.floor(pack.maxAge) and pack.maxAge or salesMaxAge
    if type(entry.created)~="number" or entry.created<1 or entry.created>time()
        or entry.created~=math.floor(entry.created) then return nil,"rejected" end
    local expires=entry.created+maxAge
    if expires<=time() then return nil,"expired" end
    if type(entry.daily)=="function" then
        local ok,tbl=pcall(entry.daily)
        if not ok or type(tbl)~="table" then return nil,"rejected" end
        entry.daily=tbl
    end
    if type(entry.daily)~="table" then return nil,"rejected" end
    return {daily=entry.daily,created=entry.created,expires=expires,region=region},region
end
local function tsmGetter()
    if type(TSM_API)=="table" and type(TSM_API.GetCustomPriceValue)=="function" then
        return TSM_API.GetCustomPriceValue
    end
end
function A.salesDiagnostic(p)
    local _,status=salesPack(p)
    local _,bundled=bundledSales(p)
    return "salesPack="..status.." bundledSales="..bundled.." tsm="..(tsmGetter() and "available" or "missing")
end
local function daily(p,id,pack,getter,bundled)
    local m=p.metrics[id]
    if m and m.daily~=nil and m.validDay==math.floor(time()/86400) then
        return m.daily,"manual"
    end
    local function valid(v)
        return type(v)=="number" and v>0 and v<=2147483647000 and v==math.floor(v)
    end
    local n=pack and pack.daily[id]
    if valid(n) then return n/1000,pack.region or "eu",pack.created end
    if getter then
        -- Like TSM's own tooltip, scale before its custom price API rounds.
        local ok,scaled=pcall(getter,"DBRegionSoldPerDay * 1000","i:"..id)
        if ok and valid(scaled) then return scaled/1000,"tsm" end
    end
    local b=bundled and bundled.daily[id]
    if valid(b) then return b/1000,"bundled",bundled.created end
end
function A.marketFigures(p,rows,tick)
    local pack=salesPack(p)
    local bundled=bundledSales(p)
    local getter=A.validMarket(p,p.market) and tsmGetter()
    local due=pack and pack.expires
    local now=p.priceAsOf or time()
    local function deadline(at)
        if at>now and (not due or at<due) then due=at end
    end
    if bundled then deadline(bundled.expires) end
    local maxAge=p.options and p.options.maxAge
    for _,m in pairs(p.metrics) do
        if m.validDay then deadline((m.validDay+1)*86400) end
        if maxAge and m.age then deadline(now-m.age+maxAge+1) end
        tick()
    end
    local byItem={}
    for _,row in ipairs(rows) do
        local id=row.item
        if id and not row.entry then
            if not byItem[id] then
                local f={}
                f.sold,f.source,f.salesTime=daily(p,id,pack,getter,bundled)
                f.qty,f.at,f.partial,f.method=A.currentSupply(p,id)
                if f.at then deadline(f.at+3600) end
                byItem[id]=f
                tick()
            end
            row.figures=byItem[id]
        end
    end
    return due
end
