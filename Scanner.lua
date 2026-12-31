-- One player-initiated request. Ledger.lua owns the single, incremental pass
-- through the replication rows, including when another addon made the query.
local _,A=...
local floor=math.floor
local opened,pending,issue,replay,report
-- Large auction houses can answer slowly. Wait as long as Skill Route.
local timeout,readTimeout,cooldown,lifetime=120,60,900,86400
local retryDelays={.15,.35,.75}
local function unitPrice(value)
    if A.calc.int(value) and value>0 and value<=10000000000 then return value end
end
local function key(p)
    if p and p.marketRealm==p.realm and A.validMarket(p,p.market) then
        return A.scanRealmKey(p,p.market)
    end
end
local function snapshot(p)
    local k=key(p)
    local db=_G[A.saved]
    local scans=type(db)=="table" and db.version==2 and db.miaScans
    local r=k and type(scans)=="table" and scans[k]
    if type(r)=="table" and r.version==1 and not r.partial and p.build and r.build==p.build and type(r.prices)=="table"
        and type(r.units)=="table" and type(r.auctions)=="table" and type(r.names)=="table"
        and type(r.changes)=="table" and A.calc.int(r.at) and r.at>0 and r.at<=time()
        and A.calc.int(r.count) and r.count>0 and r.count<=2147483647
        and A.calc.int(r.total) and r.total>=r.count and A.calc.int(r.priced) and r.priced<=r.count then
        return r
    end
end
-- Historical counts can still be displayed after the quote lifetime. Price
-- projections must use nativeSnapshot, which expires after one day.
A.savedAuctionSnapshot=snapshot
function A.nativeSnapshot(p)
    local scan=snapshot(p)
    if scan and time()-scan.at<lifetime then return scan end
end
-- The current snapshot is always the last observation, including after an
-- upgrade from 0.5.4. Archive only its price map when a new full scan commits.
-- Older scans retain only watched prices to keep SavedVariables bounded.
local maxDays,maxPrior,maxValues,maxTracked=30,95,200000,100
local function history(p,create)
    local k=key(p)
    local db=_G[A.saved]
    if not k or not db then return end
    local all=db.miaHistory
    local h=type(all)=="table" and all[k]
    if type(h)=="table" and h.version==1 and h.build==p.build and
        type(h.scans)=="table" and type(h.tracked)=="table" then return h end
    if create then
        if type(all)~="table" then all={} db.miaHistory=all end
        h={version=1,build=p.build,scans={},tracked={}}
        all[k]=h
        return h
    end
end
local function archive(p,previous,at)
    local h=history(p,true)
    local rows=h.scans
    if previous and previous.at<at then
        rows[#rows+1]={at=previous.at,prices=previous.prices,priced=previous.priced}
    end
    local cutoff=at-maxDays*86400
    local retained,values,full={},0,0
    -- Skip out-of-order or future-dated entries (e.g. backward clock skew)
    -- instead of stopping early and discarding valid older history.
    for i=#rows,1,-1 do
        local r=rows[i]
        if type(r)=="table" and A.calc.int(r.at) and r.at>=cutoff and r.at<at
            and type(r.prices)=="table" then
            if not r.onlyTracked then
                values=values+(A.calc.int(r.priced) and r.priced or maxValues+1)
                full=full+1
                if full>maxPrior or values>maxValues then
                    local prices={}
                    for id in pairs(h.tracked) do prices[id]=r.prices[id] end
                    r.prices,r.onlyTracked=prices,true
                end
            end
            if not r.onlyTracked or next(h.tracked) then
                retained[#retained+1]=r
            end
        end
    end
    for i=1,floor(#retained/2) do
        local j=#retained-i+1
        retained[i],retained[j]=retained[j],retained[i]
    end
    h.scans=retained
end
A.setupScanRealms("miaScans","miaHistory","miaRealmIDs",history,archive)
function A.isTracked(p,id)
    local h=history(p)
    return h~=nil and type(h.tracked[id])=="table"
end
function A.setTracked(p,id,enabled)
    if not A.calc.int(id) or id==0 or type(enabled)~="boolean" then return false end
    local h=history(p,enabled)
    if not h then return false end
    if not enabled then
        h.tracked[id]=nil
        for _,r in ipairs(h.scans) do
            if r.onlyTracked then r.prices[id]=nil end
        end
        return true
    end
    if h.tracked[id] then return true end
    local scan=snapshot(p)
    if not scan or scan.at<time()-maxDays*86400 or not scan.units[id] then return false end
    local count=0
    for _ in pairs(h.tracked) do count=count+1 end
    if count>=maxTracked then return false,"limit" end
    local since=scan.at
    for _,r in ipairs(h.scans) do
        if not r.onlyTracked then since=r.at break end
    end
    h.tracked[id]={name=scan.names[id] or A.itemLabel(p,id),since=since}
    return true
end
function A.scanSeries(p,id,days)
    local points={}
    local latest=snapshot(p)
    if not latest or not A.calc.int(id) or id==0 then return points end
    local h=history(p)
    local tracked=h and h.tracked[id]
    local cutoff=time()-math.max(1,math.min(maxDays,days or maxDays))*86400
    local prior=0
    local function append(r)
        if type(r)~="table" or not A.calc.int(r.at) or r.at<cutoff or r.at<=prior or r.at>latest.at
            or type(r.prices)~="table" then return end
        if r.onlyTracked and not (type(tracked)=="table" and A.calc.int(tracked.since) and tracked.since<=r.at) then return end
        points[#points+1]={at=r.at,price=unitPrice(r.prices[id])}
        prior=r.at
    end
    if h then for _,r in ipairs(h.scans) do append(r) end end
    append(latest)
    return points
end

-- Optional, local read API. Never hand a caller a SavedVariables table,
-- including the state parameter of Lua 5.1's generic for loop.
local function quoteOwner()
    local p=A.live
    local db=_G[A.saved]
    if p and p==A.p and not p.offline and not p.incompatible and p.build
        and A.lastCharacter and UnitGUID("player")==A.lastCharacter
        and type(db)=="table" and db.version==2 and type(db.characters)=="table"
        and db.characters[A.lastCharacter]==p and key(p) and A.calc.int(p.fee) and p.fee<10000 then
        return p
    end
end
local function readOnly(fields)
    return setmetatable({},{__index=fields,__metatable=false,
        __newindex=function() error("Read-only auction data",2) end})
end
local function getMarket()
    local p=quoteOwner()
    if p then
        return {guid=A.lastCharacter,market=p.market,fee=p.fee,realm=p.realm,
            region=p.region,faction=p.faction,build=p.build}
    end
end
local lastScan,view
local function scanView(market,read)
    local p=quoteOwner()
    if not p or market~=p.market then return end
    local r=read(p)
    if not r then return end
    if lastScan~=r or view.market~=market or view.realm~=p.realm then
        -- Scans are replaced atomically. A stable view avoids copying or
        -- reindexing all auction rows on each price or display refresh.
        local fields={market=market,realm=p.realm,version=r.version,build=r.build,at=r.at,
            count=r.count,total=r.total,priced=r.priced,
            nextUnit=function(id) return next(r.units,id) end}
        for _,k in ipairs({"prices","units","auctions","names","changes"}) do
            fields[k]=readOnly(r[k])
        end
        lastScan,view=r,readOnly(fields)
    end
    return view
end
local function getScan(market) return scanView(market,A.nativeSnapshot) end
local function getLastScan(market) return scanView(market,snapshot) end
local function getSeries(market,id,days)
    local p=quoteOwner()
    if p and market==p.market then return A.scanSeries(p,id,days) end
end
_G.ForeverSuiteQuotes=readOnly({version=1,GetMarket=getMarket,GetScan=getScan,
    GetLastScan=getLastScan,GetSeries=getSeries})

-- Build a searchable list of the items actually observed in this scan.
-- Do not request item data for thousands of unknown items.
function A.nativeRows(p,tick)
    local scan=A.nativeSnapshot(p)
    local rows={}
    local h=history(p)
    local tracked=h and h.tracked or {}
    if not scan and not next(tracked) then return rows end
    local outputs,inputs={},{}
    for _,r in pairs(p.recipes) do
        if r.learned then
            if r.output then outputs[r.output]=true end
            for id in pairs(r.inputs or {}) do inputs[id]=true end
            for _,alts in pairs(r.alternatives or {}) do
                for _,id in ipairs(alts) do inputs[id]=true end
            end
        end
    end
    for id,n in pairs(scan and scan.units or {}) do
        if A.calc.int(id) and id>0 and id<=2147483647 and A.calc.int(n) and n>0 then
            local label=type(scan.names[id])=="string" and scan.names[id] or A.itemLabel(p,id)
            local price=unitPrice(scan.prices[id])
            local change=scan.changes[id]
            if not price or type(change)~="number" or not unitPrice(price-change) then change=nil end
            local lots=scan.auctions[id]
            if not A.calc.int(lots) or lots<1 or lots>n then lots=nil end
            local key=tostring(id)
            rows[#rows+1]={label,price,change,lots,n,
                item=id,key=key,term=label:lower().."\n"..key,scanItem=true,product=outputs[id],material=inputs[id],
                tracked=tracked[id]~=nil}
            if #rows%32==0 then tick() end
        end
    end
    -- Missing and expired observations remain accessible in the watchlist.
    -- Never bring an old price or quantity back into the live calculation.
    for id,pin in pairs(tracked) do
        if type(pin)=="table" and (not scan or not scan.units[id]) then
            local label=type(pin.name)=="string" and pin.name or A.itemLabel(p,id)
            local k=tostring(id)
            rows[#rows+1]={label,item=id,key=k,term=label:lower().."\n"..k,
                scanItem=true,tracked=true,watchOnly=true,expired=not scan}
        end
    end
    return rows
end
-- Lua 5.1 cannot yield across table.sort. Sort small runs, then merge in
-- the UI coroutine. Searches and category filters keep this order.
function A.orderNative(rows,column,desc,tick)
    if not column or #rows<2 then return rows end
    local field=column==1 and "term" or column
    local function before(a,b)
        local x,y=a[field],b[field]
        if x==y then return a.item<b.item end
        if x==nil or y==nil then return y==nil end
        if desc then return x>y end
        return x<y
    end
    local n,width=#rows,512
    if n<=width then table.sort(rows,before) return rows end
    local scratch={}
    for start=1,n,width do
        local run={}
        for i=start,math.min(start+width-1,n) do run[#run+1]=rows[i] end
        table.sort(run,before)
        for i=1,#run do rows[start+i-1]=run[i] end
        tick()
    end
    while width<n do
        for start=1,n,width*2 do
            local mid,finish=math.min(n,start+width-1),math.min(n,start+width*2-1)
            local left,right=start,mid+1
            for i=start,finish do
                if right>finish or left<=mid and before(rows[left],rows[right]) then
                    scratch[i]=rows[left] left=left+1
                else
                    scratch[i]=rows[right] right=right+1
                end
                if i%512==0 then tick() end
            end
        end
        rows,scratch=scratch,rows
        width=width*2
    end
    return rows
end
local function refresh()
    -- Request, timeout and cancellation only change the status controls.
    -- The ledger publishes the new rows after a complete scan.
    if A.updateScanner then A.updateScanner() end
end
local function valid(request)
    local p=A.live
    return request and request==pending and opened and p==A.p and request.owner==p
        and request.key==key(p) and request.build==p.build and UnitGUID("player")==A.lastCharacter
end
local function stop(reason,code,row)
    if not pending then return end
    local job=pending.job
    local now=time()
    report={code=code or reason or "ok",row=row,retries=pending.retries or 0,at=now,
        elapsed=now-pending.start,read=job and (job.read or job.index) or 0,
        size=job and job.size or 0,ignored=job and job.ignored or 0}
    pending=nil
    issue=reason
    refresh()
end
function A.nativeReadDiagnostic()
    if not report then return "miaRead="..(pending and "pending" or "-") end
    return "miaRead="..report.code.." miaRows="..report.read.."/"..report.size
        ..(report.row and " miaRow="..report.row or "").." miaRetries="..report.retries
        .." miaSkippedPrices="..report.ignored
end
local function checkTimeout()
    if pending and not valid(pending) then stop("cancelled")
    elseif pending and pending.job and pending.lastProgress and time()-pending.lastProgress>=readTimeout then
        stop("timeout","stalled")
    elseif pending and not pending.job and time()-pending.start>=timeout then
        stop("timeout","noResponse")
    end
end
function A.resetNativeScan()
    pending,issue,replay,report=nil,nil,nil,nil
end
A.registerScanClock(function()
    local db=_G[A.saved]
    return type(db)=="table" and db.version==2 and db.miaRequested
end)
function A.nativeStatus(p)
    checkTimeout()
    local wait=A.scanWait(time(),cooldown)
    local ah=C_AuctionHouse
    local state="ready"
    if p~=A.live or not key(p) then state="market"
    elseif pending then state=pending.job and "reading" or "waiting"
    elseif not opened then state="closed"
    elseif not ah or type(ah.ReplicateItems)~="function" or type(ah.GetNumReplicateItems)~="function"
        or type(ah.GetReplicateItemInfo)~="function" then state="unsupported"
    elseif wait>0 then state="cooldown"
    elseif type(ah.IsThrottledMessageSystemReady)=="function" then
        local ok,ready=pcall(ah.IsThrottledMessageSystemReady)
        if not ok or not ready then state="busy" end
    end
    return state,wait,issue,pending and pending.job,snapshot(p)
end
function A.startNativeScan()
    checkTimeout()
    local p=A.live
    if not p or A.p~=p or UnitGUID("player")~=A.lastCharacter or A.nativeStatus(p)~="ready" then return false end
    local now=time()
    local req={owner=p,key=key(p),build=p.build,start=now,sending=true,retries=0}
    pending,issue,replay,report=req,nil,nil,nil
    local ok,result=pcall(C_AuctionHouse.ReplicateItems)
    if not ok or result==false then
        if pending==req then stop("denied") end
        return false
    end
    _G[A.saved].miaRequested=now
    if pending~=req then return false end
    req.sending=nil
    C_Timer.After(timeout+1,function() if pending==req then checkTimeout() end end)
    refresh()
    if req.response then A.call(req.response,"REPLICATE_ITEM_LIST_UPDATE") end
    return true
end
-- Defer a synchronous notification until the request has been accepted.
function A.deferNativeResponse(handler)
    if not pending or not pending.sending then return false end
    pending.response=handler
    return true
end
function A.nativeReplay(n)
    checkTimeout()
    return not pending and replay and replay.size==n and replay.key==key(A.live) and time()-replay.at<cooldown
end
function A.nativeWaitingRetry()
    return valid(pending) and pending.waiting==true and not pending.job
end
function A.clearNativeRetryWait()
    if valid(pending) then pending.waiting=nil end
end
-- An own request is open and no list has been accepted for it yet.
function A.nativeAwaiting()
    return valid(pending) and not pending.job and not pending.sending
end
-- Revisit only the client's existing replica. Never call ReplicateItems or
-- reset the inactivity timer. Unreadable rows share one budget. Checks of a
-- list that is still empty have their own budget. Afterwards the request
-- keeps waiting for the next notification until the response deadline.
function A.retryNativeScan(fn,code,row,empty)
    if not valid(pending) then return false end
    local req=pending
    local field=empty and "checks" or "rowRetries"
    local delay=retryDelays[(req[field] or 0)+1]
    if not delay then
        if not empty then stop("incomplete",code,row) end
        return false
    end
    req[field]=(req[field] or 0)+1
    req.retries=(req.retries or 0)+1
    req.waiting=true
    C_Timer.After(delay,function()
        if not valid(req) then return end
        req.waiting=nil
        fn()
    end)
    refresh()
    return true
end
function A.beginNativeRead(job)
    if not valid(pending) then return end
    pending.job=job
    pending.waiting=nil
    pending.lastProgress=time()
    job.request=pending
    job.prices,job.names,job.auctions={},{},{}
    job.total,job.priced,job.count,job.ignored=0,0,0,0
    job.read,job.cursor,job.missing=0,0,{}
end
function A.nativeProgress(job)
    if valid(job and job.request) then job.request.lastProgress=time() end
end
function A.nativeReadValid(job)
    checkTimeout()
    return valid(job and job.request) and pending.job==job
end
function A.nativeReadFailed(job,code,row)
    if valid(pending) and (not job or pending.job==job) then stop("incomplete",code,row) end
end
-- buyoutPrice is the whole lot in copper. Never interpret a bid as a buyout.
function A.readNativeLot(job,id,name,quantity,buyout)
    if not job.auctions[id] then job.count=job.count+1 end
    job.auctions[id]=(job.auctions[id] or 0)+1
    job.total=job.total+quantity
    if not job.names[id] and type(name)=="string" and name~="" then job.names[id]=name end
    if not A.calc.int(buyout) then job.partial=true return end
    if buyout==0 then return end
    local value=math.max(1,floor(buyout/quantity+.5))
    if value>10000000000 then
        job.ignored=(job.ignored or 0)+1
        return
    end
    local previous=job.prices[id]
    if not previous then job.priced=job.priced+1 end
    if not previous or value<previous then job.prices[id]=value end
end
function A.commitNativeRead(job)
    if not A.nativeReadValid(job) then return false end
    if job.partial or job.count==0 then stop("incomplete",job.count==0 and "inactive" or "partial") return false end
    local db=_G[A.saved]
    if type(db.miaScans)~="table" then db.miaScans={} end
    local k=pending.key
    A.bindScanRealm(A.live,true)
    local previous=snapshot(A.live)
    local changes={}
    if previous then
        for id,price in pairs(job.prices) do
            local old=unitPrice(previous.prices[id])
            if old then changes[id]=price-old end
        end
    end
    -- Snapshot time is the receipt of the list. Later single-item queries
    -- observed between chunks are more recent even if we commit afterward.
    local at=job.at
    archive(A.live,previous,at)
    -- Only aggregates and display names survive logout. No owner, character,
    -- auction identifiers or transient state are part of this table.
    db.miaScans[k]={version=1,build=pending.build,at=at,prices=job.prices,units=job.units,
        auctions=job.auctions,names=job.names,changes=changes,total=job.total,priced=job.priced,count=job.count}
    local start=pending.start
    local retries=pending.retries or 0
    job.request=nil
    report={code="ok",retries=retries,at=time(),elapsed=time()-start,
        read=job.read or job.index,size=job.size,ignored=job.ignored or 0}
    -- Another scanner may receive a new replica exactly one cooldown
    -- after our request, even if our own response arrived much later.
    pending,issue,replay=nil,nil,{key=k,size=job.size,at=start}
    return true
end
-- Only these Enum.AuctionHouseError values concern the request itself:
-- IsBusy 7, Unavailable 8, DatabaseError 10. Bid and posting errors such
-- as NotEnoughMoney or ItemNotFound leave the request waiting.
local function refused(code)
    local e=type(Enum)=="table" and type(Enum.AuctionHouseError)=="table" and Enum.AuctionHouseError
    if e and type(e.IsBusy)=="number" then
        return code==e.IsBusy or code==e.Unavailable or code==e.DatabaseError
    end
    return code==7 or code==8 or code==10
end
local events=CreateFrame("Frame")
for _,event in ipairs({"PLAYER_LOGIN","PLAYER_LOGOUT","AUCTION_HOUSE_SHOW","AUCTION_HOUSE_CLOSED",
    "AUCTION_HOUSE_DISABLED","AUCTION_HOUSE_SHOW_ERROR","AUCTION_HOUSE_THROTTLED_SYSTEM_READY"}) do
    pcall(events.RegisterEvent,events,event)
end
events:SetScript("OnEvent",function(_,event,code)
    if event=="PLAYER_LOGIN" or event=="PLAYER_LOGOUT" then
        opened=false A.resetNativeScan()
    elseif event=="AUCTION_HOUSE_SHOW" then
        opened=true
    elseif event=="AUCTION_HOUSE_CLOSED" or event=="AUCTION_HOUSE_DISABLED" then
        opened=false stop("cancelled")
    elseif event=="AUCTION_HOUSE_SHOW_ERROR" and pending and not pending.job and refused(code) then
        stop("denied")
    end
    if A.view==16 and A.updateScanner then A.updateScanner() end
end)
