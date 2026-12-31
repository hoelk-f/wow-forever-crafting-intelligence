-- Use the client's own panel art and AH atlases. Stock UI frames are never
-- used as widget factories: their scripts would perform auction operations.
local _,A=...
local S={}
A.skin=S
S.width=1276
local function rgb(hex,a)
    local n=tonumber(hex,16)
    return {math.floor(n/65536)/255,math.floor(n/256)%256/255,n%256/255,a or 1}
end
S.rgb=rgb
local c={
    bg=rgb("13161B"),panel=rgb("181C22"),elevated=rgb("292E35"),line=rgb("45494F"),
    text=rgb("FAF6ED"),muted=rgb("CACCCD"),dim=rgb("A0A7AE"),gold=rgb("F2C577"),
    green=rgb("72E5B9"),red=rgb("FF9383"),shade=rgb("08090B",.78),
    well=rgb("101318"),brass=rgb("B58D52"),edge=rgb("79623F"),
    selected=rgb("413526"),hover=rgb("373D44"),strip=rgb("20242A"),
    positive=rgb("18332E"),negative=rgb("382326"),rule=rgb("333940"),ice=rgb("A8D9EE"),
    backdrop=rgb("11151A",.91),wash=rgb("171B21",.86),accent=rgb("FFD387")
}
S.c=c
function S.place(region,parent,x,y,w,h)
    region:SetSize(w,h)
    region:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
    return region
end
function S.frame(parent,x,y,w,h,kind)
    return S.place(CreateFrame(kind or "Frame",nil,parent),parent,x,y,w,h)
end
-- Generic client templates have no link to the current auction or item.
-- A plain fallback keeps the scanner accessible if a template is missing.
function S.widget(kind,id,parent,template)
    if template then
        local ok,frame=pcall(CreateFrame,kind,id,parent,template)
        if ok and frame then
            frame.ciTemplate=template
            return frame
        end
    end
    local frame=CreateFrame(kind,id,parent)
    frame.ciTemplate=false
    return frame
end
function S.atlas(parent,name,layer,x,y,w,h,add)
    local lookup=C_Texture and C_Texture.GetAtlasInfo or GetAtlasInfo
    if not lookup or not lookup(name) then return end
    local tex=S.place(parent:CreateTexture(nil,layer),parent,x,y,w,h)
    tex:SetAtlas(name,false)
    if add then tex:SetBlendMode("ADD") end
    return tex
end
function S.shellTitle(frame,docked)
    local title=docked and A.t("Auktionshaus  –  Crafting Intelligence","Auction House  –  Crafting Intelligence") or "Crafting Intelligence"
    frame.ciBody:SetSize((docked and 800 or S.width)-10,(docked and 538 or 668)-28)
    if frame.ciNative then
        frame:SetTitle(title)
        frame:SetPortraitToUnit(docked and "npc" or "player")
    else
        frame.ciTitle:SetText(title)
    end
end
function S.window(id)
    local f=S.widget("Frame",id,UIParent,"PortraitFrameTemplate")
    f.ciNative=f.CloseButton and type(f.CloseButton)~="function" and type(f.SetTitle)=="function"
        and type(f.GetTitleText)=="function" and type(f.SetPortraitToUnit)=="function"
    if not f.ciNative then
        local bg=f:CreateTexture(nil,"BACKGROUND")
        bg:SetAllPoints(f)
        S.paint(bg,c.bg)
        f.ciTitle=S.text(f,0,0,360,23,"",c.gold,14,"CENTER")
        f.ciTitle:ClearAllPoints()
        f.ciTitle:SetPoint("TOP",f,"TOP",0,-1)
        f.CloseButton=S.button(f,0,0,25,25,"×",function() f:Hide() end,"plain")
        f.CloseButton:ClearAllPoints()
        f.CloseButton:SetPoint("TOPRIGHT",f,"TOPRIGHT",-3,-1)
    end
    f.CloseButton:SetScript("OnClick",function() f:Hide() end)
    f.ciBody=S.fill(f,5,23,1,1,c.backdrop,"BACKGROUND")
    S.shellTitle(f,false)
    return f
end
function S.paint(tex,color)
    tex:SetColorTexture(color[1],color[2],color[3],color[4] or 1)
end
function S.fill(parent,x,y,w,h,color,layer)
    local tex=S.place(parent:CreateTexture(nil,layer or "ARTWORK"),parent,x,y,w,h)
    S.paint(tex,color)
    return tex
end
function S.box(parent,x,y,w,h,bg,border,kind)
    local f=S.frame(parent,x,y,w,h,kind)
    f.edge=S.fill(f,0,0,w,h,border or c.line,"BACKGROUND")
    f.surface=S.fill(f,1,1,w-2,h-2,bg or c.panel,"BORDER")
    return f
end
function S.inset(parent,x,y,w,h,atlas)
    local f=S.place(S.widget("Frame",nil,parent,"InsetFrameTemplate"),parent,x,y,w,h)
    local art=atlas and S.atlas(f,atlas,"BACKGROUND",3,3,w-6,h-6)
    S.fill(f,3,3,w-6,h-6,art and c.wash or c.backdrop,"BACKGROUND")
    return f
end
-- Table rows follow the full window and the narrower auction-house tab.
function S.row(b,w,h,index)
    local odd=index%2==1
    local stripe=S.fill(b,0,0,w,h,odd and c.panel or c.strip,"BACKGROUND")
    local texture=S.atlas(b,"auctionhouse-rowstripe-"..(odd and 1 or 2),"BACKGROUND",0,0,w,h)
    if texture then texture:SetAlpha(.25) end
    local selected=S.atlas(b,"auctionhouse-ui-row-select","BORDER",0,0,w,h,true)
        or S.fill(b,0,0,w,h,c.selected,"BORDER")
    local hover=S.atlas(b,"auctionhouse-ui-row-highlight","BORDER",0,0,w,h,true)
        or S.fill(b,0,0,w,h,c.hover,"BORDER")
    for _,layer in ipairs({stripe,selected,hover,texture}) do
        layer:ClearAllPoints()
        layer:SetAllPoints(b)
    end
    selected:SetAlpha(.56)
    hover:SetAlpha(.5)
    local mark=S.fill(b,0,2,2,h-4,c.gold)
    mark:Hide()
    selected:Hide() hover:Hide()
    function b:HighlightRow(active,over)
        if active then selected:Show() mark:Show() else selected:Hide() mark:Hide() end
        if over and not active then hover:Show() else hover:Hide() end
    end
end
function S.tint(fs,color)
    fs:SetTextColor(color[1],color[2],color[3],color[4] or 1)
end
function S.font(obj,size)
    local font=size>=16 and "GameFontNormalLarge" or size<=11 and "GameFontHighlightSmall" or "GameFontHighlight"
    obj:SetFontObject(_G[font] or font)
    if STANDARD_TEXT_FONT then obj:SetFont(STANDARD_TEXT_FONT,size,"") end
end
function S.text(parent,x,y,w,h,str,color,size,align)
    local t=S.place(parent:CreateFontString(nil,"OVERLAY","GameFontHighlight"),parent,x,y,w,h)
    size=size or 13
    S.font(t,size)
    t:SetShadowColor(0,0,0,1)
    t:SetShadowOffset(1,-1)
    t:SetJustifyH(align or "LEFT")
    t:SetJustifyV("MIDDLE")
    t:SetWordWrap(h>=size*2)
    S.tint(t,color or c.text)
    t:SetText(str or "")
    return t
end
function S.hover(widget,body)
    if type(body)=="function" then body=body(widget) end
    if not body or body=="" then return end
    GameTooltip:SetOwner(widget,"ANCHOR_RIGHT")
    -- SetText(text,r,g,b,alpha,wrap): long hints must wrap at tooltip width.
    GameTooltip:SetText(body,1,.95,.8,1,true)
    GameTooltip:Show()
end
function S.tip(widget,body)
    widget:SetScript("OnEnter",function(self) S.hover(self,body) end)
    widget:SetScript("OnLeave",function() GameTooltip:Hide() end)
end
-- Leave the native button's texture transitions intact. For clients without
-- that template, use a small bevel and the same red, gold and grey states.
local faceColor={normal=rgb("7D170E"),hover=rgb("AC2915"),pressed=rgb("4C0B06"),disabled=rgb("3C3635")}
local buttonGold=rgb("FFE091")
local function buttonEvent(button,event,handler)
    if button:GetScript(event) then button:HookScript(event,handler)
    else button:SetScript(event,handler) end
end
function S.button(parent,x,y,w,h,str,click,style,tooltip)
    local segment=style=="segment"
    local check=style=="check"
    local close=style=="close"
    local template=close and "UIPanelCloseButton" or not check and "UIPanelButtonTemplate"
    local b=S.place(S.widget("Button",nil,parent,template),parent,x,y,w,h)
    if check then
        b.check=S.place(S.widget("CheckButton",nil,b,"UICheckButtonTemplate"),b,0,(h-28)/2,28,28)
        b.check:EnableMouse(false)
    elseif not b.ciTemplate then
        b.rim=S.fill(b,0,0,w,h,c.brass,"BACKGROUND")
        b.face=S.fill(b,1,1,w-2,h-2,faceColor.normal,"BORDER")
        S.fill(b,2,2,w-4,1,rgb("FFD399",.38))
        S.fill(b,2,h-4,w-4,2,rgb("1B0803",.55))
    end
    if segment then b.line=S.fill(b,6,h-5,w-12,2,buttonGold,"OVERLAY") end
    local left=check and 34 or 3
    b.label=S.text(b,left,0,w-left-3,h,str,c.gold,13,check and "LEFT" or "CENTER")
    if close and b.ciTemplate then b.label:Hide() end
    b.label:SetWordWrap(false)
    function b:Label(title)
        local fallback=check and not self.check.ciTemplate
        local prefix=fallback and (self.checked and "[x]  " or "[ ]  ") or ""
        self.label:SetText(prefix..(title or ""))
    end
    function b:Style(key)
        self.ciStyle=key or "plain"
        local picked=key=="active" or key=="good"
        if check then
            self.checked=picked
            self.check:SetChecked(picked)
            S.tint(self.label,self.over and c.text or key=="good" and c.green or picked and c.gold or c.muted)
            return
        end
        if not self.ciTemplate then
            S.paint(self.face,self.ciDisabled and faceColor.disabled or self.ciDown and faceColor.pressed
                or self.over and faceColor.hover or faceColor.normal)
            S.paint(self.rim,self.ciDisabled and c.line or self.over and buttonGold or c.brass)
        end
        if segment then
            if picked then self.line:Show() else self.line:Hide() end
        end
        S.tint(self.label,self.ciDisabled and c.muted or self.over and c.text
            or (picked or key=="gold") and buttonGold or c.accent)
    end
    b.over,b.ciDown,b.ciDisabled=false,false,false
    b:Style(style)
    if not check and not close then
        local function press(self,down)
            self.ciDown=down and not self.ciDisabled
            self.label:ClearAllPoints()
            local delta=self.ciDown and 1 or 0
            self.label:SetPoint("TOPLEFT",self,"TOPLEFT",left+delta,-delta)
            self:Style(self.ciStyle)
        end
        buttonEvent(b,"OnMouseDown",function(self) press(self,true) end)
        buttonEvent(b,"OnMouseUp",function(self) press(self,false) end)
        buttonEvent(b,"OnDisable",function(self)
            self.over,self.ciDisabled=false,true
            press(self,false)
        end)
        buttonEvent(b,"OnEnable",function(self)
            self.ciDisabled=false
            self:Style(self.ciStyle)
        end)
        buttonEvent(b,"OnHide",function(self)
            if self.ciDown or self.over then self.over=false press(self,false) end
        end)
    end
    buttonEvent(b,"OnEnter",function(self)
        self.over=true self:Style(self.ciStyle)
        S.hover(self,tooltip)
    end)
    buttonEvent(b,"OnLeave",function(self)
        self.over=false self:Style(self.ciStyle)
        GameTooltip:Hide()
    end)
    b:SetScript("OnClick",function(self,...)
        GameTooltip:Hide()
        click(self,...)
    end)
    return b
end
function S.input(parent,x,y,w,h,placeholder,numeric)
    local host=S.box(parent,x,y,w,h,c.well,c.line)
    local e=S.frame(host,1,1,w-2,h-2,"EditBox")
    e.host=host
    e:SetAutoFocus(false)
    S.font(e,14)
    S.tint(e,c.text)
    e:SetTextInsets(8,8,1,1)
    e:SetMaxLetters(250)
    if numeric then e:SetNumeric(true) end
    local ph=S.text(host,9,0,w-16,h,placeholder,c.dim,13)
    e.placeholder=ph
    local focused=false
    local function hint()
        if e:GetText()=="" and not focused then ph:Show() else ph:Hide() end
    end
    e:SetScript("OnTextChanged",hint)
    e:SetScript("OnEditFocusGained",function(self)
        focused=true ph:Hide() S.paint(host.edge,c.gold)
    end)
    e:SetScript("OnEditFocusLost",function(self)
        focused=false hint() S.paint(host.edge,c.line)
    end)
    e:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    function e:UpdateHint() hint() end
    return e
end

-- Small hand-drawn glyphs. Each continuous run is a single solid texture.
local glyphs={
    [1]=".####..../..####.../....##.../...##.#../..##...#./.##...###/##.....#./#......../.........",
    [2]="....#..../..##.##../##.....##/..##.##../#...#...#/.##...##./#..###..#/.##...##./...###...",
    [3]=".....#.../....##.../....###../..#.###../.######.#/###..###./###...##./.##...#../..####...",
    [4]="......#../..#..###./.###..#../..#...#../.....#.../....#..#./...#..###/..#....#./.#.......",
    [5]="..#####../.##...##./##.....##/#..###..#/#.#...#.#/#..###..#/##.....##/.##...##./..#####..",
    [6]="......#../.......#./#########/.......#./..#...#../.#......./#########/.#......./..#......",
    [7]="##......./.#......./.########/..#....#./..######./..#....../..######./...#..#../...#..#..",
    [8]="..#####../..#...#../.#######./.#.....#./##.###.##/#..###..#/##.....##/.#######./..#...#..",
    [9]="...####../..#....#./.#..#...#/##..#...#/.#..###.#/.#......#/.#.....#./..#####../.........",
    [10]="..##...../.#..#..#./.#..#.#.#/..##...#./......###/.####..../#....#.##/#....#..#/.........",
    [11]="....#..../...###.../..##.##../.##...##./##..#..##/.##...##./..##.##../...###.../....#....",
    [12]="..#####../..#...#../.#######./#.......#/#.#####.#/#.#...#.#/#.#...#.#/#.......#/#########",
    [13]="..#####../.#.....#./#.#...#.#/#..#.#..#/#...#...#/#.......#/#...#...#/.#.....#./..#####..",
    [14]=".......##/.....####/.......##/...##..##/...##..##/##.##..##/##.##..##/##.##..##/.........",
    [15]="...###.../..#...#../.#.....#./#.......#/#########/#..#.#..#/#..#.#..#/#########/.........",
    [16]="..###..../.#...#.../#.....#../#.....#../#.....#../.#...#.../..###.#../.......#./........#",
    brand="......2....../.....232...../....23432..../...22.3.22.../..2...2...2../.2......43.2./2.......32..2/2....43.32..2/2.43.32.32..2/.232.32.32.2./..22.32.322../...2232222.../....12221..../......1......",
    bars="......2222../.....244431./....2333321./...21111111./..2222.2222./.24443244431/233332333321/211111111111"
}
local jewel={rgb("74512D"),rgb("BF8944"),rgb("EDBF70"),rgb("FFECAC")}
function S.glyph(parent,x,y,key,scale,color)
    local shape=glyphs[key] or glyphs.bars
    local regions={}
    for line in shape:gmatch("[^/]+") do
        local i=1
        while i<=#line do
            local char=line:sub(i,i)
            local stop=i+1
            while line:sub(stop,stop)==char do stop=stop+1 end
            if char~="." then
                regions[#regions+1]=S.fill(parent,x+(i-1)*scale,y,(stop-i)*scale,scale,color or jewel[tonumber(char)] or c.muted)
            end
            i=stop
        end
        y=y+scale
    end
    return function(tint)
        for _,region in ipairs(regions) do S.paint(region,tint) end
    end
end
-- Per-slot texture pools keep scrolling independent of the catalogue size.
function S.portrait(parent,x,y,size)
    local host=S.box(parent,x,y,size,size,c.well,c.line)
    local image=S.place(host:CreateTexture(nil,"ARTWORK"),host,2,2,size-4,size-4)
    image:SetTexCoord(.07,.93,.07,.93)
    S.atlas(host,"auctionhouse-itemicon-small-border","OVERLAY",0,0,size,size)
    local fallback
    function host:Display(icon)
        if icon then
            if fallback then fallback:Hide() end
            image:SetTexture(icon) image:Show()
        else
            image:Hide()
            if not fallback then
                fallback=S.frame(host,0,0,size,size)
                local scale=math.floor((size-4)/12)
                S.glyph(fallback,math.floor((size-scale*12)/2),math.floor((size-scale*8)/2),"bars",scale)
            end
            fallback:Show()
        end
    end
    return host
end

A.minimapConfig={
    title="Crafting Intelligence",angle=225,icon="Interface\\Icons\\INV_Misc_Coin_01",
    right="settings",hint=A.t("Rechtsklick für Einstellungen","Right-click for settings")
}

-- The Blizzard tab template inserts itself into parent.Tabs. Give it its
-- own host so that Buy / Sell / Auctions keep their original indices.
local auctionOpen,auctionParent,opening,dock
local auctionEvents=CreateFrame("Frame")
-- Only Crafting Intelligence changes size and position. Its original anchor and the user's
-- zoom survive the tab, including Escape, window changes and AH closure.
function S.auctionDocked()
    return dock~=nil
end
function S.leaveAuction(window)
    if not dock then return end
    local old=dock
    dock=nil
    auctionEvents:UnregisterEvent("GLOBAL_MOUSE_DOWN")
    A.auctionTab:Paint(false)
    window:ClearAllPoints()
    window:SetScale(old.scale)
    window:SetSize(S.width,668)
    if old.point then window:SetPoint(old.point,old.relative,old.anchor,old.x,old.y)
    else window:SetPoint("CENTER") end
    A.auctionLayoutChanged(false)
end
local function auctionScale()
    if not auctionOpen or auctionParent~=AuctionHouseFrame or not auctionParent:IsShown() then return end
    local ahScale,uiScale=auctionParent:GetEffectiveScale(),UIParent:GetEffectiveScale()
    if not ahScale or not uiScale or ahScale<=0 or uiScale<=0 then return end
    local fit=math.min(auctionParent:GetWidth()/800,auctionParent:GetHeight()/538)
    if fit>0 then return fit*ahScale/uiScale end
end
function S.auctionLayout(window,actual,step)
    local scale=A.view==16 and (opening or dock) and not step and auctionScale()
    if not scale then
        S.leaveAuction(window)
        window:SetScale(actual)
        return actual
    end
    if not dock then
        local point,relative,anchor,x,y=window:GetPoint(1)
        dock={point=point,relative=relative,anchor=anchor,x=x,y=y,scale=actual}
        window:ClearAllPoints()
        window:SetScale(scale)
        window:SetSize(800,538)
        window:SetPoint("BOTTOMLEFT",auctionParent,"BOTTOMLEFT",0,0)
        A.auctionTab:Paint(true)
        pcall(auctionEvents.RegisterEvent,auctionEvents,"GLOBAL_MOUSE_DOWN")
        A.auctionLayoutChanged(true)
    else
        dock.scale=actual
        window:SetScale(scale)
    end
    return scale
end
local function returnToWindow()
    if not dock then return end
    A.returnFromScanner()
end
local function auctionTab(frame)
    local b=A.createAuctionTab(frame,"CI Scan",1,function()
        if dock then A.closeDialog() A.window:Hide() end
    end)
    b:SetScript("OnEnter",function(self)
        self:Paint(S.auctionDocked(),true)
        S.hover(self,dock and A.t("Zurück zum Auktionshaus","Back to auction house") or
                     A.t("Crafting Intelligence öffnen und Preise am Auktionshaus scannen.",
                         "Open Crafting Intelligence to scan auction house prices."))
    end)
    local function leave(self)
        self:Paint(S.auctionDocked())
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    b:SetScript("OnLeave",leave)
    b:SetScript("OnHide",function(self)
        leave(self)
        if self==A.auctionTab and not frame:IsShown() then returnToWindow() end
    end)
    b:SetScript("OnClick",function(self)
        leave(self)
        if not auctionOpen or self~=A.auctionTab then return end
        if PlaySound and SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
        if dock then A.window:Hide() return end
        opening=true
        A.command("view 16")
        opening=nil
    end)
    return b
end
local function showAuctionTab()
    if not auctionOpen or not AuctionHouseFrame or (InCombatLockdown and InCombatLockdown()) then return end
    if auctionParent~=AuctionHouseFrame then
        returnToWindow()
        if A.auctionTab then A.auctionTab:Hide() end
        auctionParent=AuctionHouseFrame
        A.auctionTab=auctionTab(auctionParent)
    end
    A.auctionTab:Show()
end
-- The AH UI is loaded on demand. Its frame can appear on either side of
-- AUCTION_HOUSE_SHOW. Do not explicitly load, replace or hook the UI.
for _,event in ipairs({"AUCTION_HOUSE_SHOW","AUCTION_HOUSE_CLOSED","AUCTION_HOUSE_DISABLED",
    "ADDON_LOADED","PLAYER_REGEN_ENABLED","PLAYER_LOGOUT"}) do
    auctionEvents:RegisterEvent(event)
end
auctionEvents:SetScript("OnEvent",function(_,event,arg)
    if event=="GLOBAL_MOUSE_DOWN" then
        -- Allow the original tabs (also the currently selected, disabled
        -- one) to reveal the AH without hooking or forwarding their clicks.
        if not dock or arg~="LeftButton" or A.dialogOpen() or type(auctionParent.Tabs)~="table" then return end
        for _,tab in ipairs(auctionParent.Tabs) do
            if tab.IsMouseOver and tab:IsShown() and tab:IsMouseOver() then
                A.window:Hide()
                return
            end
        end
    elseif event=="AUCTION_HOUSE_CLOSED" or event=="AUCTION_HOUSE_DISABLED" or event=="PLAYER_LOGOUT" then
        auctionOpen=false
        returnToWindow()
        if A.auctionTab then A.auctionTab:Hide() end
    elseif event=="AUCTION_HOUSE_SHOW" then
        auctionOpen=true
        showAuctionTab()
    elseif event=="PLAYER_REGEN_ENABLED" or arg=="Blizzard_AuctionHouseUI" then
        showAuctionTab()
    end
end)
