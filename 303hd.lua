-- 303HD v1 | Da Hood Suite
-- by 303

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local Camera = workspace.CurrentCamera
local LP = Players.LocalPlayer

local HS = game:GetService("HttpService")
local SAVE_KEY = "303HD_autosave.json"

local function keyToStr(k) return tostring(k):gsub("Enum%.KeyCode%.","") end
local function strToKey(s) return Enum.KeyCode[s] or Enum.KeyCode.Unknown end

local CFG = {
    Aimlock  = { Enabled=false, Mode="Hold", Key=Enum.KeyCode.Q, Bone="Head", FOV=120, Smoothness=0.35, Prediction=0.12, DrawFOV=true, WallCheck=true, KnockCheck=true },
    ESP      = { Enabled=true, MaxDistance=1000, Box=true, BoxColor=Color3.fromRGB(220,50,50), BoxFill=false, BoxFillColor=Color3.fromRGB(220,50,50), FillTransparency=0.85, Name=true, NameStyle="Default", NameColor=Color3.new(1,1,1), TargetNameColor=Color3.fromRGB(220,50,50), Health=true, Distance=true, Bones=false, BoneColor=Color3.fromRGB(220,50,50) },
    Movement = { WalkSpeed=16, WalkSpeedEnabled=false, WalkSpeedKey=Enum.KeyCode.Unknown, Fly=false, FlySpeed=50, JumpPower=50, Noclip=false, InfiniteJump=false, SpinEnabled=false, SpinSpeed=10, LowGravity=false, Gravity=50 },
    World    = { TimeOfDay=14, Haze=1, Glare=0, HideNametags=false, Fullbright=false, Rain=false, RainRainbow=false, RainRadius=68, RainSpeed=3, RainAmount=60, RainLength=2, RainTransparency=0.3, RainColor=Color3.fromRGB(80,200,255), Skybox="None" },
    Teleport = { SavedCF=nil, TeleportKey=Enum.KeyCode.Unknown, SelectedPlayer=nil },
    Session  = { InfiniteZoom=false, AntiAFK=true },
    Settings = { HideKey=Enum.KeyCode.RightShift, UIVisible=true, FPSCap=144, Configs={}, ActiveConfig="" },
    TeamWhitelist = {},
    RaidFocus = {},
}

-- ══ PERSISTENCE ══

local function serializeCFG()
    local function sv(v)
        local t=type(v)
        if t=="boolean" or t=="number" or t=="string" then return v end
        if t=="userdata" then
            if pcall(function() return v.R end) then return {_c=true,r=v.R,g=v.G,b=v.B} end
            if pcall(function() return v.Name end) then return {_k=true,n=keyToStr(v)} end
        end
        return nil
    end
    local out={}
    for cat,tbl in pairs(CFG) do
        if cat=="TeamWhitelist" or cat=="RaidFocus" then
            out[cat]={}
            for uid,val in pairs(tbl) do if val then out[cat][tostring(uid)]=true end end
        elseif cat~="Teleport" and type(tbl)=="table" then
            out[cat]={}
            for k,v in pairs(tbl) do local s=sv(v);if s~=nil then out[cat][k]=s end end
        end
    end
    out._namedConfigs={}
    for name,json in pairs(CFG.Settings.Configs) do out._namedConfigs[name]=json end
    out._activeConfig=CFG.Settings.ActiveConfig
    return HS:JSONEncode(out)
end

local function deserializeCFG(json)
    local ok,data=pcall(HS.JSONDecode,HS,json)
    if not ok or type(data)~="table" then return end
    for cat,tbl in pairs(data) do
        if (cat=="TeamWhitelist" or cat=="RaidFocus") and type(tbl)=="table" then
            for k in pairs(CFG[cat]) do CFG[cat][k]=nil end
            for uid,_ in pairs(tbl) do CFG[cat][tonumber(uid)]=true end
        elseif cat=="_namedConfigs" and type(tbl)=="table" then
            for name,json2 in pairs(tbl) do CFG.Settings.Configs[name]=json2 end
        elseif cat=="_activeConfig" then
            CFG.Settings.ActiveConfig=tbl or ""
        elseif CFG[cat] and type(tbl)=="table" then
            for k,v in pairs(tbl) do
                if CFG[cat][k]~=nil then
                    if type(v)=="table" and v._c then CFG[cat][k]=Color3.new(v.r,v.g,v.b)
                    elseif type(v)=="table" and v._k then CFG[cat][k]=strToKey(v.n)
                    else CFG[cat][k]=v end
                end
            end
        end
    end
end

local function autosave()
    local ok,json=pcall(serializeCFG);if not ok then return end
    pcall(function() if writefile then writefile(SAVE_KEY,json) end end)
end
local function autoload()
    local ok,content=pcall(function() if readfile then return readfile(SAVE_KEY) end end)
    if ok and content and content~="" then deserializeCFG(content) end
end
autoload()

-- ══ UTILS ══

local function getChar(p) return p and p.Character end
local function getRoot(c) return c and c:FindFirstChild("HumanoidRootPart") end
local function getHum(c)  return c and c:FindFirstChildOfClass("Humanoid") end
local function getBone(c,b) return c and (c:FindFirstChild(b) or getRoot(c)) end
local function getVel(c) local r=getRoot(c);return r and r.AssemblyLinearVelocity or Vector3.zero end

local function isKnocked(char)
    local hum=getHum(char);if not hum then return true end
    if hum.Health<=0 then return true end
    if hum.Health<10 then return true end
    local k=char:FindFirstChild("Knocked") or char:FindFirstChild("knocked") or char:FindFirstChild("IsKnocked")
    if k and k:IsA("BoolValue") and k.Value then return true end
    local state=hum:GetState()
    if state==Enum.HumanoidStateType.Physics or state==Enum.HumanoidStateType.Dead then return true end
    return false
end

local function isAlive(char)
    local hum=getHum(char);return hum and hum.Health>0
end

local function isWL(p) return CFG.TeamWhitelist[p.UserId]==true end

local function inRaidFocus(p)
    if next(CFG.RaidFocus)==nil then return true end
    return CFG.RaidFocus[p.UserId]==true
end

local function w2v(pos)
    local v,on=Camera:WorldToViewportPoint(pos)
    return Vector2.new(v.X,v.Y),on,v.Z
end

local function rayOk(ori,tgt)
    local p=RaycastParams.new();p.FilterType=Enum.RaycastFilterType.Exclude
    local t={}
    for _,pl in Players:GetPlayers() do if pl.Character then t[#t+1]=pl.Character end end
    p.FilterDescendantsInstances=t
    return workspace:Raycast(ori,tgt-ori,p)==nil
end

local function getBounds(char)
    local root=getRoot(char);local head=char:FindFirstChild("Head")
    if not root or not head then return nil end
    local rp,on,d=w2v(root.Position);local hp=w2v(head.Position)
    if not on or d<=0 then return nil end
    local sf=1/(d*math.tan(math.rad(Camera.FieldOfView/2))*2/Camera.ViewportSize.Y)
    return {tl=Vector2.new(rp.X-2.2*sf/2,hp.Y-10),br=Vector2.new(rp.X+2.2*sf/2,rp.Y+5.5*sf/2*0.4),c=rp,d=d}
end

local SKL={{"Head","UpperTorso"},{"UpperTorso","LowerTorso"},{"LowerTorso","LeftUpperLeg"},{"LowerTorso","RightUpperLeg"},{"LeftUpperLeg","LeftLowerLeg"},{"RightUpperLeg","RightLowerLeg"},{"LeftLowerLeg","LeftFoot"},{"RightLowerLeg","RightFoot"},{"UpperTorso","LeftUpperArm"},{"UpperTorso","RightUpperArm"},{"LeftUpperArm","LeftLowerArm"},{"RightUpperArm","RightLowerArm"},{"LeftLowerArm","LeftHand"},{"RightLowerArm","RightHand"}}

-- ══ SHARED INPUT STATE (fix freeze: single listeners) ══

local sliderDragging = nil  -- {rel callback}
local colorDragging = nil   -- {idx, rgb, fi, kn, updateFn}

UserInputService.InputEnded:Connect(function(inp)
    if inp.UserInputType==Enum.UserInputType.MouseButton1 then
        if sliderDragging then autosave();sliderDragging=nil end
        if colorDragging then autosave();colorDragging=nil end
    end
end)

UserInputService.InputChanged:Connect(function(inp)
    if inp.UserInputType~=Enum.UserInputType.MouseMovement then return end
    if sliderDragging then
        local sd=sliderDragging
        local rel=math.clamp((inp.Position.X-sd.trackPos.X)/sd.trackSize.X,0,1)
        local nv=sd.min+rel*(sd.max-sd.min)
        sd.setV(nv)
        sd.fill.Size=UDim2.new(rel,0,1,0)
        sd.knob.Position=UDim2.new(rel,-5.5,0.5,-5.5)
        sd.valLbl.Text=string.format(sd.fmt,nv)
    end
    if colorDragging then
        local cd=colorDragging
        local rel=math.clamp((inp.Position.X-cd.trackPos.X)/cd.trackSize.X,0,1)
        cd.rgb[cd.idx]=rel
        cd.fi.Size=UDim2.new(rel,0,1,0)
        cd.kn.Position=UDim2.new(rel,-5,0.5,-5)
        cd.updateFn()
    end
end)

-- ══ ESP ══

local ESPO={}
local function nd(t,p) local o=Drawing.new(t);for k,v in pairs(p) do o[k]=v end;return o end
local WHITE=Color3.new(1,1,1);local BLACK=Color3.new(0,0,0)
local NameFonts={Default=Drawing.Fonts.UI,Monospace=Drawing.Fonts.Monospace,Plex=Drawing.Fonts.Plex,Antique=Drawing.Fonts.Antique}
local locked=nil

local function mkESP(p)
    local o={
        Box=nd("Square",{Visible=false,Filled=false,Thickness=1.5,Color=CFG.ESP.BoxColor}),
        BoxO=nd("Square",{Visible=false,Filled=false,Thickness=3,Color=BLACK}),
        Fill=nd("Square",{Visible=false,Filled=true,Thickness=0,Color=CFG.ESP.BoxFillColor,Transparency=CFG.ESP.FillTransparency}),
        Name=nd("Text",{Visible=false,Size=12,Center=true,Outline=true,OutlineColor=BLACK,Color=CFG.ESP.NameColor,Font=Drawing.Fonts.UI}),
        Dist=nd("Text",{Visible=false,Size=11,Center=true,Outline=true,OutlineColor=BLACK,Color=Color3.fromRGB(180,180,180),Font=Drawing.Fonts.UI}),
        HpBG=nd("Square",{Visible=false,Filled=true,Color=BLACK}),
        Hp=nd("Square",{Visible=false,Filled=true,Color=Color3.fromRGB(80,255,100)}),
        Bones={},
    }
    for _=1,#SKL do o.Bones[#o.Bones+1]={l=nd("Line",{Visible=false,Thickness=1,Color=CFG.ESP.BoneColor}),o=nd("Line",{Visible=false,Thickness=2.5,Color=BLACK})} end
    ESPO[p]=o
end

local function hideESP(o)
    o.Box.Visible=false;o.BoxO.Visible=false;o.Fill.Visible=false
    o.Name.Visible=false;o.Dist.Visible=false;o.HpBG.Visible=false;o.Hp.Visible=false
    for _,b in o.Bones do b.l.Visible=false;b.o.Visible=false end
end

local function rmESP(p)
    local o=ESPO[p];if not o then return end
    for _,v in pairs({o.Box,o.BoxO,o.Fill,o.Name,o.Dist,o.HpBG,o.Hp}) do v:Remove() end
    for _,b in o.Bones do b.l:Remove();b.o:Remove() end
    ESPO[p]=nil
end

local function updESP(p,o)
    local char=getChar(p)
    if not char or not isAlive(char) then hideESP(o);return end
    local wl=isWL(p)
    local raidActive=next(CFG.RaidFocus)~=nil
    local showESP
    if wl then showESP=true
    elseif raidActive then showESP=CFG.RaidFocus[p.UserId]==true
    else showESP=true end
    if not showESP then hideESP(o);return end
    local root=getRoot(char);if not root then hideESP(o);return end
    local dist=(Camera.CFrame.Position-root.Position).Magnitude
    if dist>CFG.ESP.MaxDistance then hideESP(o);return end
    local b=getBounds(char);if not b then hideESP(o);return end
    local tl,br,c=b.tl,b.br,b.c;local bw,bh=br.X-tl.X,br.Y-tl.Y
    local knocked=isKnocked(char)
    local boxCol=knocked and Color3.fromRGB(100,100,100) or CFG.ESP.BoxColor
    if CFG.ESP.Box then
        o.BoxO.Visible=true;o.BoxO.Position=tl;o.BoxO.Size=Vector2.new(bw,bh)
        o.Box.Visible=true;o.Box.Position=tl;o.Box.Size=Vector2.new(bw,bh);o.Box.Color=boxCol
        if CFG.ESP.BoxFill then o.Fill.Visible=true;o.Fill.Position=tl;o.Fill.Size=Vector2.new(bw,bh);o.Fill.Color=CFG.ESP.BoxFillColor;o.Fill.Transparency=CFG.ESP.FillTransparency
        else o.Fill.Visible=false end
    else o.Box.Visible=false;o.BoxO.Visible=false;o.Fill.Visible=false end
    if CFG.ESP.Name then
        o.Name.Visible=true;o.Name.Text=p.DisplayName..(knocked and " [KO]" or "")
        o.Name.Position=Vector2.new(c.X,tl.Y-15)
        o.Name.Color=(locked and locked.pl==p) and CFG.ESP.TargetNameColor or CFG.ESP.NameColor
        o.Name.Font=NameFonts[CFG.ESP.NameStyle] or Drawing.Fonts.UI
    else o.Name.Visible=false end
    if CFG.ESP.Distance then
        o.Dist.Visible=true;o.Dist.Text=string.format("[%dm]",math.floor(dist/3.5));o.Dist.Position=Vector2.new(c.X,br.Y+2)
    else o.Dist.Visible=false end
    if CFG.ESP.Health then
        local hum=getHum(char)
        if hum then
            local pct=math.clamp(hum.Health/hum.MaxHealth,0,1);local fh=bh*pct
            o.HpBG.Visible=true;o.HpBG.Position=Vector2.new(tl.X-6,tl.Y-1);o.HpBG.Size=Vector2.new(5,bh+2)
            o.Hp.Visible=true;o.Hp.Position=Vector2.new(tl.X-5,tl.Y+(bh-fh));o.Hp.Size=Vector2.new(3,fh)
            o.Hp.Color=knocked and Color3.fromRGB(100,100,100) or (pct>.5 and Color3.fromRGB(80+math.floor((1-pct)*350),255,80) or Color3.fromRGB(255,math.floor(pct*500),60))
        end
    else o.HpBG.Visible=false;o.Hp.Visible=false end
    if CFG.ESP.Bones then
        for i,conn in ipairs(SKL) do
            local b1=char:FindFirstChild(conn[1]);local b2=char:FindFirstChild(conn[2]);local bd=o.Bones[i]
            if b1 and b2 then
                local p1,on1,d1=w2v(b1.Position);local p2,on2,d2=w2v(b2.Position)
                if on1 and on2 and d1>0 and d2>0 then
                    bd.o.Visible=true;bd.o.From=p1;bd.o.To=p2
                    bd.l.Visible=true;bd.l.From=p1;bd.l.To=p2;bd.l.Color=CFG.ESP.BoneColor
                else bd.l.Visible=false;bd.o.Visible=false end
            else bd.l.Visible=false;bd.o.Visible=false end
        end
    else for _,bd in o.Bones do bd.l.Visible=false;bd.o.Visible=false end end
end

-- ══ AIMLOCK ══

local AimCircle=nd("Circle",{Visible=false,Filled=false,Thickness=1.5,Color=WHITE,NumSides=64})
local AimDot=nd("Circle",{Visible=false,Filled=true,Color=Color3.fromRGB(220,50,50),NumSides=12,Radius=3})
local aimHeld=false;local aimToggleOn=false

local function validAimTarget(pl)
    if pl==LP then return false end
    if isWL(pl) then return false end
    if not inRaidFocus(pl) then return false end
    local char=getChar(pl);if not char then return false end
    if not isAlive(char) then return false end
    if CFG.Aimlock.KnockCheck and isKnocked(char) then return false end
    return true
end

local function bestTarget(fov,bone,pred)
    local vp=Camera.ViewportSize;local cx,cy=vp.X/2,vp.Y/2
    local best,bd=nil,math.huge
    for _,pl in Players:GetPlayers() do
        if not validAimTarget(pl) then continue end
        local char=getChar(pl)
        local bn=getBone(char,bone);if not bn then continue end
        local predicted=bn.Position+getVel(char)*pred
        if CFG.Aimlock.WallCheck and not rayOk(Camera.CFrame.Position,predicted) then continue end
        local sp,on,d=w2v(predicted);if not on or d<=0 then continue end
        local dist2d=Vector2.new(sp.X-cx,sp.Y-cy).Magnitude
        if dist2d<fov and dist2d<bd then bd=dist2d;best={pl=pl} end
    end
    return best
end

local function applyAim(target)
    if not target or not target.pl then return end
    local pl=target.pl
    if not pl or not pl.Parent then locked=nil;AimDot.Visible=false;return end
    local char=getChar(pl)
    if not char then locked=nil;AimDot.Visible=false;return end
    local hum=getHum(char)
    if not hum or hum.Health<=0 then locked=nil;AimDot.Visible=false;return end
    if CFG.Aimlock.KnockCheck and isKnocked(char) then locked=nil;AimDot.Visible=false;return end
    local bn=getBone(char,CFG.Aimlock.Bone);if not bn then return end
    local predicted=bn.Position+getVel(char)*CFG.Aimlock.Prediction
    if CFG.Aimlock.WallCheck and not rayOk(Camera.CFrame.Position,predicted) then return end
    local s=math.clamp(CFG.Aimlock.Smoothness*2,0.01,1)
    Camera.CFrame=Camera.CFrame:Lerp(CFrame.new(Camera.CFrame.Position,predicted),s)
    local sp,on=w2v(predicted)
    AimDot.Visible=on;if on then AimDot.Position=sp end
end

-- ══ MOVEMENT ══

local flyConn,flyBP,flyBA,noclipConn,spinConn,wsKeyConn,wsLoop

local function startWSLoop()
    if wsLoop then wsLoop:Disconnect() end
    wsLoop=RunService.Heartbeat:Connect(function()
        if not CFG.Movement.WalkSpeedEnabled then return end
        local char=getChar(LP);local hum=char and getHum(char)
        if hum and hum.WalkSpeed~=CFG.Movement.WalkSpeed then hum.WalkSpeed=CFG.Movement.WalkSpeed end
    end)
end
startWSLoop()

local function setJP(v)
    CFG.Movement.JumpPower=v
    local char=getChar(LP);local hum=char and getHum(char)
    if hum then hum.UseJumpPower=true;hum.JumpPower=v end
end

LP.CharacterAdded:Connect(function(char)
    local hum=char:WaitForChild("Humanoid");task.wait(0.1)
    if CFG.Movement.WalkSpeedEnabled then hum.WalkSpeed=CFG.Movement.WalkSpeed end
    hum.UseJumpPower=true;hum.JumpPower=CFG.Movement.JumpPower
    if CFG.Movement.LowGravity then workspace.Gravity=CFG.Movement.Gravity end
end)

local stopFly
local function startFly()
    local char=getChar(LP);local root=getRoot(char);if not root then return end
    if flyBP and flyBP.Parent then flyBP:Destroy() end
    if flyBA and flyBA.Parent then flyBA:Destroy() end
    flyBP=Instance.new("BodyPosition",root)
    flyBP.MaxForce=Vector3.new(1e5,1e5,1e5);flyBP.P=1e4;flyBP.D=1e3;flyBP.Position=root.Position
    flyBA=Instance.new("BodyAngularVelocity",root)
    flyBA.MaxTorque=Vector3.new(1e5,1e5,1e5);flyBA.AngularVelocity=Vector3.zero
    if flyConn then flyConn:Disconnect() end
    flyConn=RunService.RenderStepped:Connect(function()
        if not CFG.Movement.Fly then return end
        if not flyBP or not flyBP.Parent then return end
        local cf=Camera.CFrame;local mv=Vector3.zero
        if UserInputService:IsKeyDown(Enum.KeyCode.W) then mv=mv+cf.LookVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.S) then mv=mv-cf.LookVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.A) then mv=mv-cf.RightVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.D) then mv=mv+cf.RightVector end
        if UserInputService:IsKeyDown(Enum.KeyCode.Space) then mv=mv+Vector3.new(0,1,0) end
        if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then mv=mv-Vector3.new(0,1,0) end
        if mv.Magnitude>0 then flyBP.Position=flyBP.Position+mv.Unit*CFG.Movement.FlySpeed*0.016 end
    end)
end
stopFly=function()
    CFG.Movement.Fly=false
    if flyBP and flyBP.Parent then flyBP:Destroy();flyBP=nil end
    if flyBA and flyBA.Parent then flyBA:Destroy();flyBA=nil end
    if flyConn then flyConn:Disconnect();flyConn=nil end
end

local function startNoclip()
    if noclipConn then noclipConn:Disconnect() end
    noclipConn=RunService.Stepped:Connect(function()
        if not CFG.Movement.Noclip then return end
        local char=getChar(LP);if not char then return end
        for _,p in char:GetDescendants() do if p:IsA("BasePart") and p.CanCollide then p.CanCollide=false end end
    end)
end
local function stopNoclip()
    if noclipConn then noclipConn:Disconnect();noclipConn=nil end
    local char=getChar(LP);if not char then return end
    for _,p in char:GetDescendants() do if p:IsA("BasePart") then p.CanCollide=true end end
end

UserInputService.JumpRequest:Connect(function()
    if not CFG.Movement.InfiniteJump then return end
    local char=getChar(LP);local hum=getHum(char)
    if hum then hum:ChangeState(Enum.HumanoidStateType.Jumping) end
end)

local spinAngle=0
local function startSpin()
    if spinConn then spinConn:Disconnect() end
    spinConn=RunService.RenderStepped:Connect(function(dt)
        if not CFG.Movement.SpinEnabled then return end
        local char=getChar(LP);local root=getRoot(char);if not root then return end
        spinAngle=(spinAngle+CFG.Movement.SpinSpeed*dt*20)%360
        root.CFrame=CFrame.new(root.Position)*CFrame.Angles(0,math.rad(spinAngle),0)
    end)
end

local function setupWSKey()
    if wsKeyConn then wsKeyConn:Disconnect();wsKeyConn=nil end
    if CFG.Movement.WalkSpeedKey==Enum.KeyCode.Unknown then return end
    wsKeyConn=UserInputService.InputBegan:Connect(function(inp,gpe)
        if gpe then return end
        if inp.KeyCode==CFG.Movement.WalkSpeedKey then
            CFG.Movement.WalkSpeedEnabled=not CFG.Movement.WalkSpeedEnabled
            if not CFG.Movement.WalkSpeedEnabled then local hum=getHum(getChar(LP));if hum then hum.WalkSpeed=16 end end
        end
    end)
end
setupWSKey()

-- ══ WORLD ══

local rainParts={};local rainConn
local SKYBOXES={None=nil,Bluesky="rbxassetid://129784002",Midnight="rbxassetid://154288381",Sunset="rbxassetid://96796514",Space="rbxassetid://1430707439",Pink="rbxassetid://6165526512",Foggy="rbxassetid://153201449",Neon="rbxassetid://6165526500"}

local function applySkybox()
    local sky=Lighting:FindFirstChildOfClass("Sky")
    if CFG.World.Skybox=="None" then if sky then sky:Destroy() end;return end
    if not sky then sky=Instance.new("Sky",Lighting) end
    local id=SKYBOXES[CFG.World.Skybox]
    if id then sky.SkyboxBk=id;sky.SkyboxDn=id;sky.SkyboxFt=id;sky.SkyboxLf=id;sky.SkyboxRt=id;sky.SkyboxUp=id end
end

local function applyWorld()
    if CFG.World.Fullbright then
        Lighting.Brightness=10;Lighting.ClockTime=14;Lighting.FogEnd=1e6;Lighting.GlobalShadows=false
        local atm=Lighting:FindFirstChildOfClass("Atmosphere");if atm then atm.Density=0;atm.Haze=0;atm.Glare=0 end
    else
        local atm=Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere",Lighting)
        Lighting.TimeOfDay=string.format("%02d:00:00",math.floor(CFG.World.TimeOfDay))
        Lighting.GlobalShadows=true;Lighting.Brightness=1;atm.Haze=CFG.World.Haze;atm.Glare=CFG.World.Glare
    end
    for _,p in Players:GetPlayers() do
        local char=getChar(p)
        if char then for _,v in char:GetDescendants() do if v:IsA("BillboardGui") then v.Enabled=not CFG.World.HideNametags end end end
    end
    applySkybox()
end

local function stopRain()
    if rainConn then rainConn:Disconnect();rainConn=nil end
    for _,p in ipairs(rainParts) do if p and p.Parent then p:Destroy() end end;rainParts={}
end
local rainHue=0
local function startRain()
    stopRain()
    rainConn=RunService.Heartbeat:Connect(function()
        if not CFG.World.Rain then return end
        local char=getChar(LP);local root=getRoot(char);if not root then return end
        for _=1,math.floor(CFG.World.RainAmount/30) do
            local part=Instance.new("Part")
            part.Size=Vector3.new(0.04,CFG.World.RainLength,0.04)
            part.CanCollide=false;part.Anchored=false;part.CastShadow=false;part.Material=Enum.Material.Neon
            if CFG.World.RainRainbow then rainHue=(rainHue+0.01)%1;part.Color=Color3.fromHSV(rainHue,1,1)
            else part.Color=CFG.World.RainColor end
            part.Transparency=CFG.World.RainTransparency
            local angle=math.random()*math.pi*2;local r=math.random()*CFG.World.RainRadius
            part.CFrame=CFrame.new(root.Position+Vector3.new(math.cos(angle)*r,30,math.sin(angle)*r))
            local bv=Instance.new("BodyVelocity",part)
            bv.Velocity=Vector3.new(0,-CFG.World.RainSpeed*20,0);bv.MaxForce=Vector3.new(0,1e5,0)
            part.Parent=workspace;rainParts[#rainParts+1]=part;game:GetService("Debris"):AddItem(part,2.5)
        end
        for i=#rainParts,1,-1 do if not rainParts[i] or not rainParts[i].Parent then table.remove(rainParts,i) end end
    end)
end

-- ══ SESSION ══

task.spawn(function()
    while true do task.wait(60)
        if CFG.Session.AntiAFK then
            pcall(function() game:GetService("VirtualUser"):CaptureController();game:GetService("VirtualUser"):ClickButton2(Vector2.new()) end)
        end
    end
end)

local function applyFPSCap() pcall(function() setfpscap(CFG.Settings.FPSCap) end) end

-- ══ CONFIG ══

local function saveNamedConfig(name)
    if name=="" then return end
    local ok,json=pcall(serializeCFG);if not ok then return end
    CFG.Settings.Configs[name]=json
    pcall(function() if writefile then writefile("303HD_"..name..".json",json) end end)
end
local function loadNamedConfig(name)
    local data=CFG.Settings.Configs[name];if not data then return end
    local savedConfigs={};for k,v in pairs(CFG.Settings.Configs) do savedConfigs[k]=v end
    local savedActive=CFG.Settings.ActiveConfig
    deserializeCFG(data)
    CFG.Settings.Configs=savedConfigs;CFG.Settings.ActiveConfig=savedActive
end
local function deleteNamedConfig(name)
    CFG.Settings.Configs[name]=nil
    pcall(function() if delfile then delfile("303HD_"..name..".json") end end)
end

-- ══ UI ══

local C={
    bg=Color3.fromRGB(12,12,16),bg2=Color3.fromRGB(17,17,22),bg3=Color3.fromRGB(22,22,30),
    row=Color3.fromRGB(18,18,24),rowHov=Color3.fromRGB(26,26,36),
    accent=Color3.fromRGB(210,45,45),accentD=Color3.fromRGB(70,14,14),
    text=Color3.fromRGB(210,210,220),textDim=Color3.fromRGB(100,100,118),
    white=Color3.new(1,1,1),green=Color3.fromRGB(80,220,90),
}
local BT=0.18;local B2T=0.22
local tw=function(o,t,p) TweenService:Create(o,TweenInfo.new(t,Enum.EasingStyle.Quad),p):Play() end
local function corner(r,p) local c=Instance.new("UICorner",p);c.CornerRadius=UDim.new(0,r) end
local function stroke(col,th,tr,p) local s=Instance.new("UIStroke",p);s.Color=col;s.Thickness=th;s.Transparency=tr end
local function pad(t,b,l,r,p) local d=Instance.new("UIPadding",p);d.PaddingTop=UDim.new(0,t);d.PaddingBottom=UDim.new(0,b);d.PaddingLeft=UDim.new(0,l);d.PaddingRight=UDim.new(0,r) end

local sg=Instance.new("ScreenGui")
sg.Name="303HD";sg.ResetOnSpawn=false;sg.ZIndexBehavior=Enum.ZIndexBehavior.Sibling;sg.IgnoreGuiInset=true
pcall(function() sg.Parent=game:GetService("CoreGui") end)
if not sg.Parent then sg.Parent=LP.PlayerGui end

local ddLayer=Instance.new("Frame",sg)
ddLayer.Name="DDL";ddLayer.Size=UDim2.new(1,0,1,0)
ddLayer.BackgroundTransparency=1;ddLayer.ZIndex=200;ddLayer.Active=false

local activeDD=nil
local function closeActiveDD()
    if activeDD then activeDD.Visible=false;activeDD=nil end
end

local win=Instance.new("Frame",sg)
win.Size=UDim2.new(0,580,0,440);win.Position=UDim2.new(0.5,-290,0.5,-220)
win.BackgroundColor3=C.bg;win.BackgroundTransparency=BT;win.BorderSizePixel=0;win.ClipsDescendants=false
corner(10,win);stroke(C.accent,1,.5,win)

local clip=Instance.new("Frame",win)
clip.Size=UDim2.new(1,0,1,0);clip.BackgroundTransparency=1;clip.ClipsDescendants=true;clip.BorderSizePixel=0

local top=Instance.new("Frame",clip)
top.Size=UDim2.new(1,0,0,40);top.BackgroundColor3=C.bg2;top.BackgroundTransparency=B2T;top.BorderSizePixel=0;corner(10,top)
local topFix=Instance.new("Frame",top);topFix.Size=UDim2.new(1,0,0.5,0);topFix.Position=UDim2.new(0,0,0.5,0)
topFix.BackgroundColor3=C.bg2;topFix.BackgroundTransparency=B2T;topFix.BorderSizePixel=0

local logo=Instance.new("TextLabel",top)
logo.Size=UDim2.new(0,100,1,0);logo.Position=UDim2.new(0,14,0,0);logo.BackgroundTransparency=1
logo.Text="303HD";logo.TextColor3=C.accent;logo.TextSize=16;logo.Font=Enum.Font.GothamBold;logo.TextXAlignment=Enum.TextXAlignment.Left
local by=Instance.new("TextLabel",top)
by.Size=UDim2.new(0,60,0,12);by.Position=UDim2.new(0,16,0,26);by.BackgroundTransparency=1
by.Text="by 303";by.TextColor3=C.textDim;by.TextSize=9;by.Font=Enum.Font.Gotham;by.TextXAlignment=Enum.TextXAlignment.Left

local searchBox=Instance.new("TextBox",top)
searchBox.Size=UDim2.new(0,150,0,24);searchBox.Position=UDim2.new(1,-210,0.5,-12)
searchBox.BackgroundColor3=C.bg3;searchBox.BackgroundTransparency=0.3;searchBox.BorderSizePixel=0
searchBox.TextColor3=C.text;searchBox.PlaceholderText="Search...";searchBox.PlaceholderColor3=C.textDim
searchBox.TextSize=11;searchBox.Font=Enum.Font.Gotham;searchBox.Text="";searchBox.ClearTextOnFocus=false
corner(5,searchBox);stroke(C.accent,1,.7,searchBox);pad(0,0,8,8,searchBox)

local function mkTopBtn(icon,xoff,bg)
    local b=Instance.new("TextButton",top)
    b.Size=UDim2.new(0,24,0,24);b.Position=UDim2.new(1,xoff,0.5,-12)
    b.BackgroundColor3=bg;b.BackgroundTransparency=0.2;b.Text=icon
    b.TextColor3=C.white;b.TextSize=11;b.Font=Enum.Font.GothamBold;b.BorderSizePixel=0;corner(5,b)
    b.MouseEnter:Connect(function() tw(b,.08,{BackgroundTransparency=0}) end)
    b.MouseLeave:Connect(function() tw(b,.08,{BackgroundTransparency=0.2}) end)
    return b
end
local closeBtn=mkTopBtn("x",-32,Color3.fromRGB(160,36,36))
local minBtn=mkTopBtn("-",-60,C.bg3)

local sidebar=Instance.new("Frame",clip)
sidebar.Size=UDim2.new(0,105,1,-40);sidebar.Position=UDim2.new(0,0,0,40)
sidebar.BackgroundColor3=C.bg2;sidebar.BackgroundTransparency=B2T;sidebar.BorderSizePixel=0
local sdiv=Instance.new("Frame",clip)
sdiv.Size=UDim2.new(0,1,1,-40);sdiv.Position=UDim2.new(0,105,0,40)
sdiv.BackgroundColor3=C.accent;sdiv.BackgroundTransparency=0.78;sdiv.BorderSizePixel=0
local sLL=Instance.new("UIListLayout",sidebar)
sLL.SortOrder=Enum.SortOrder.LayoutOrder;sLL.Padding=UDim.new(0,2);pad(8,0,2,2,sidebar)

local content=Instance.new("Frame",clip)
content.Size=UDim2.new(1,-113,1,-48);content.Position=UDim2.new(0,111,0,46)
content.BackgroundTransparency=1;content.ClipsDescendants=true

local ver=Instance.new("TextLabel",clip)
ver.Size=UDim2.new(0,36,0,14);ver.Position=UDim2.new(1,-40,1,-16);ver.BackgroundTransparency=1
ver.Text="v1";ver.TextColor3=C.textDim;ver.TextSize=9;ver.Font=Enum.Font.Gotham;ver.TextXAlignment=Enum.TextXAlignment.Right

local panels={};local allRows={}

local function newPanel(name)
    local p=Instance.new("ScrollingFrame",content);p.Name=name;p.Size=UDim2.new(1,0,1,0)
    p.BackgroundTransparency=1;p.BorderSizePixel=0;p.ScrollBarThickness=2;p.ScrollBarImageColor3=C.accent
    p.CanvasSize=UDim2.new(0,0,0,0);p.AutomaticCanvasSize=Enum.AutomaticSize.Y;p.Visible=false
    local ll=Instance.new("UIListLayout",p)
    ll.SortOrder=Enum.SortOrder.LayoutOrder;ll.Padding=UDim.new(0,4);pad(6,10,8,8,p)
    panels[name]=p;return p
end

local function secHead(parent,text,order)
    local f=Instance.new("Frame",parent);f.LayoutOrder=order;f.Size=UDim2.new(1,0,0,20);f.BackgroundTransparency=1
    local l=Instance.new("TextLabel",f);l.Size=UDim2.new(1,-4,1,0);l.Position=UDim2.new(0,4,0,0)
    l.BackgroundTransparency=1;l.Text=text;l.TextColor3=C.accent;l.TextSize=10;l.Font=Enum.Font.GothamBold;l.TextXAlignment=Enum.TextXAlignment.Left
    local line=Instance.new("Frame",f)
    line.Size=UDim2.new(1,-4,0,1);line.Position=UDim2.new(0,4,1,-1)
    line.BackgroundColor3=C.accent;line.BackgroundTransparency=0.65;line.BorderSizePixel=0
end

local function mkRow(parent,labelText,order,h)
    h=h or 34
    local row=Instance.new("Frame",parent);row.LayoutOrder=order;row.Size=UDim2.new(1,0,0,h)
    row.BackgroundColor3=C.row;row.BackgroundTransparency=0.1;row.BorderSizePixel=0;row.Name=labelText;corner(6,row)
    local lbl=Instance.new("TextLabel",row);lbl.Size=UDim2.new(0.52,0,1,0);lbl.Position=UDim2.new(0,10,0,0)
    lbl.BackgroundTransparency=1;lbl.Text=labelText:gsub("##.+","")
    lbl.TextColor3=C.text;lbl.TextSize=11;lbl.Font=Enum.Font.Gotham;lbl.TextXAlignment=Enum.TextXAlignment.Left
    local ghost=Instance.new("TextButton",row)
    ghost.Size=UDim2.new(1,0,1,0);ghost.BackgroundTransparency=1;ghost.Text="";ghost.ZIndex=2
    row.MouseEnter:Connect(function() tw(row,.08,{BackgroundColor3=C.rowHov,BackgroundTransparency=0}) end)
    row.MouseLeave:Connect(function() tw(row,.08,{BackgroundColor3=C.row,BackgroundTransparency=0.1}) end)
    table.insert(allRows,{row=row,label=labelText:gsub("##.+",""):lower(),panel=parent.Name})
    return row,ghost
end

local function mkToggle(parent,label,getV,setV,order)
    local row,ghost=mkRow(parent,label,order)
    local track=Instance.new("Frame",row)
    track.Size=UDim2.new(0,34,0,17);track.Position=UDim2.new(1,-44,0.5,-8.5)
    track.BackgroundColor3=getV() and C.accentD or C.bg3;track.BorderSizePixel=0;corner(99,track)
    local thumb=Instance.new("Frame",track);thumb.Size=UDim2.new(0,13,0,13)
    thumb.Position=getV() and UDim2.new(1,-15,0.5,-6.5) or UDim2.new(0,2,0.5,-6.5)
    thumb.BackgroundColor3=getV() and C.accent or C.textDim;thumb.BorderSizePixel=0;corner(99,thumb)
    ghost.ZIndex=3
    ghost.MouseButton1Click:Connect(function()
        closeActiveDD()
        setV(not getV());local on=getV()
        tw(thumb,.1,{Position=on and UDim2.new(1,-15,0.5,-6.5) or UDim2.new(0,2,0.5,-6.5),BackgroundColor3=on and C.accent or C.textDim})
        tw(track,.1,{BackgroundColor3=on and C.accentD or C.bg3});autosave()
    end)
    return thumb,track
end

-- mkSlider: uses shared listeners, NO per-slider InputEnded/InputChanged
local function mkSlider(parent,label,getV,setV,min,max,order,fmt)
    local row=Instance.new("Frame",parent);row.LayoutOrder=order;row.Size=UDim2.new(1,0,0,50)
    row.BackgroundColor3=C.row;row.BackgroundTransparency=0.1;row.BorderSizePixel=0;row.Name=label;corner(6,row)
    row.MouseEnter:Connect(function() tw(row,.08,{BackgroundColor3=C.rowHov,BackgroundTransparency=0}) end)
    row.MouseLeave:Connect(function() tw(row,.08,{BackgroundColor3=C.row,BackgroundTransparency=0.1}) end)
    table.insert(allRows,{row=row,label=label:gsub("##.+",""):lower(),panel=parent.Name})
    local lbl=Instance.new("TextLabel",row);lbl.Size=UDim2.new(0.6,0,0,18);lbl.Position=UDim2.new(0,10,0,8)
    lbl.BackgroundTransparency=1;lbl.Text=label:gsub("##.+","")
    lbl.TextColor3=C.text;lbl.TextSize=11;lbl.Font=Enum.Font.Gotham;lbl.TextXAlignment=Enum.TextXAlignment.Left
    local valLbl=Instance.new("TextLabel",row);valLbl.Size=UDim2.new(0.4,-10,0,18);valLbl.Position=UDim2.new(0.6,0,0,8)
    valLbl.BackgroundTransparency=1;valLbl.Text=string.format(fmt or "%.2f",getV())
    valLbl.TextColor3=C.accent;valLbl.TextSize=11;valLbl.Font=Enum.Font.GothamBold;valLbl.TextXAlignment=Enum.TextXAlignment.Right
    local track=Instance.new("Frame",row);track.Size=UDim2.new(1,-20,0,3);track.Position=UDim2.new(0,10,0,36)
    track.BackgroundColor3=C.bg3;track.BorderSizePixel=0;corner(99,track)
    local pct0=math.clamp((getV()-min)/(max-min),0,1)
    local fill=Instance.new("Frame",track);fill.Size=UDim2.new(pct0,0,1,0);fill.BackgroundColor3=C.accent;fill.BorderSizePixel=0;corner(99,fill)
    local knob=Instance.new("Frame",track);knob.Size=UDim2.new(0,11,0,11);knob.Position=UDim2.new(pct0,-5.5,0.5,-5.5)
    knob.BackgroundColor3=C.white;knob.BorderSizePixel=0;corner(99,knob)
    -- only InputBegan on knob — the shared global listeners handle moved/ended
    knob.InputBegan:Connect(function(inp)
        if inp.UserInputType==Enum.UserInputType.MouseButton1 then
            closeActiveDD()
            sliderDragging={
                setV=setV,min=min,max=max,fmt=fmt or "%.2f",
                fill=fill,knob=knob,valLbl=valLbl,
                trackPos=track.AbsolutePosition,
                trackSize=track.AbsoluteSize,
            }
        end
    end)
    return valLbl
end

local function mkDropdown(parent,label,options,getV,setV,order)
    local row,ghost=mkRow(parent,label,order)
    local btn=Instance.new("TextButton",row)
    btn.Size=UDim2.new(0,120,0,22);btn.Position=UDim2.new(1,-130,0.5,-11)
    btn.BackgroundColor3=C.bg3;btn.BackgroundTransparency=0.1;btn.BorderSizePixel=0
    btn.Text=tostring(getV()).." v";btn.TextColor3=C.accent;btn.TextSize=10;btn.Font=Enum.Font.GothamBold;btn.ZIndex=3
    corner(5,btn);stroke(C.accent,1,.7,btn)
    local dd=Instance.new("Frame",ddLayer)
    dd.Size=UDim2.new(0,120,0,#options*26+6)
    dd.BackgroundColor3=C.bg2;dd.BackgroundTransparency=0.05;dd.BorderSizePixel=0;dd.Visible=false;dd.ZIndex=201
    corner(6,dd);stroke(C.accent,1,.55,dd);pad(3,3,4,4,dd)
    local ddl=Instance.new("UIListLayout",dd);ddl.Padding=UDim.new(0,2)
    local function closeDD() dd.Visible=false;if activeDD==dd then activeDD=nil end end
    local function openDD()
        closeActiveDD()
        local abs=btn.AbsolutePosition;local sz=btn.AbsoluteSize
        dd.Position=UDim2.new(0,abs.X,0,abs.Y+sz.Y+4);dd.Visible=true;activeDD=dd
    end
    for i,opt in ipairs(options) do
        local ob=Instance.new("TextButton",dd);ob.LayoutOrder=i;ob.Size=UDim2.new(1,0,0,24)
        ob.BackgroundColor3=opt==tostring(getV()) and Color3.fromRGB(55,13,13) or Color3.fromRGB(20,20,28)
        ob.BackgroundTransparency=0;ob.BorderSizePixel=0;ob.Text=opt;ob.ZIndex=202
        ob.TextColor3=opt==tostring(getV()) and C.accent or C.textDim;ob.TextSize=10;ob.Font=Enum.Font.Gotham;corner(4,ob)
        ob.MouseEnter:Connect(function() tw(ob,.06,{BackgroundColor3=Color3.fromRGB(40,13,18)}) end)
        ob.MouseLeave:Connect(function() tw(ob,.06,{BackgroundColor3=ob.Text==tostring(getV()) and Color3.fromRGB(55,13,13) or Color3.fromRGB(20,20,28)}) end)
        ob.MouseButton1Click:Connect(function()
            setV(opt);btn.Text=opt.." v";closeDD();autosave()
            for _,o2 in dd:GetChildren() do
                if o2:IsA("TextButton") then
                    o2.BackgroundColor3=o2.Text==opt and Color3.fromRGB(55,13,13) or Color3.fromRGB(20,20,28)
                    o2.TextColor3=o2.Text==opt and C.accent or C.textDim
                end
            end
        end)
    end
    btn.MouseButton1Click:Connect(function() if dd.Visible then closeDD() else openDD() end end)
    ghost.ZIndex=1;return btn
end

local function mkKeyPicker(parent,label,getV,setV,order)
    local row,ghost=mkRow(parent,label,order)
    local function kn(k) return tostring(k):gsub("Enum%.KeyCode%.","") end
    local btn=Instance.new("TextButton",row)
    btn.Size=UDim2.new(0,110,0,22);btn.Position=UDim2.new(1,-120,0.5,-11)
    btn.BackgroundColor3=C.bg3;btn.BackgroundTransparency=0.1;btn.BorderSizePixel=0
    btn.Text=kn(getV());btn.TextColor3=C.accent;btn.TextSize=10;btn.Font=Enum.Font.GothamBold;btn.ZIndex=3
    corner(5,btn);stroke(C.accent,1,.7,btn)
    local listening=false;local conn
    btn.MouseButton1Click:Connect(function()
        closeActiveDD()
        if listening then return end;listening=true;btn.Text="Press key...";btn.TextColor3=C.white
        conn=UserInputService.InputBegan:Connect(function(inp,gpe)
            if gpe then return end
            if inp.UserInputType==Enum.UserInputType.Keyboard then
                setV(inp.KeyCode);btn.Text=kn(inp.KeyCode);btn.TextColor3=C.accent
                listening=false;conn:Disconnect();autosave()
            end
        end)
    end)
    ghost.ZIndex=1;return btn
end

-- mkColorPicker: shared listener for drag too
local function mkColorPicker(parent,label,getV,setV,order)
    local row,ghost=mkRow(parent,label,order)
    local swatch=Instance.new("Frame",row)
    swatch.Size=UDim2.new(0,50,0,20);swatch.Position=UDim2.new(1,-60,0.5,-10)
    swatch.BackgroundColor3=getV();swatch.BorderSizePixel=0;corner(4,swatch)
    local popup=Instance.new("Frame",ddLayer)
    popup.Size=UDim2.new(0,180,0,86);popup.BackgroundColor3=C.bg2
    popup.BackgroundTransparency=0.05;popup.BorderSizePixel=0;popup.Visible=false;popup.ZIndex=201
    corner(8,popup);stroke(C.accent,1,.55,popup);pad(6,6,8,8,popup)
    local pll=Instance.new("UIListLayout",popup);pll.Padding=UDim.new(0,4)
    local rgb={getV().R,getV().G,getV().B}
    local function updateColor()
        local c3=Color3.new(rgb[1],rgb[2],rgb[3]);setV(c3);swatch.BackgroundColor3=c3
    end
    for idx,ch in ipairs({{"R",1,0,0},{"G",0,1,0},{"B",0,0,1}}) do
        local row2=Instance.new("Frame",popup);row2.Size=UDim2.new(1,0,0,18);row2.BackgroundTransparency=1;row2.LayoutOrder=idx
        local lbl2=Instance.new("TextLabel",row2);lbl2.Size=UDim2.new(0,14,1,0);lbl2.BackgroundTransparency=1
        lbl2.Text=ch[1];lbl2.TextColor3=Color3.fromRGB(ch[2]*200+55,ch[3]*200+55,ch[4]*200+55);lbl2.TextSize=10;lbl2.Font=Enum.Font.GothamBold
        local tr=Instance.new("Frame",row2);tr.Size=UDim2.new(1,-20,0,3);tr.Position=UDim2.new(0,18,0.5,-1)
        tr.BackgroundColor3=C.bg3;tr.BorderSizePixel=0;corner(99,tr)
        local fi=Instance.new("Frame",tr);fi.Size=UDim2.new(rgb[idx],0,1,0)
        fi.BackgroundColor3=Color3.fromRGB(ch[2]*255,ch[3]*255,ch[4]*255);fi.BorderSizePixel=0;corner(99,fi)
        local kn2=Instance.new("Frame",tr);kn2.Size=UDim2.new(0,10,0,10);kn2.Position=UDim2.new(rgb[idx],-5,0.5,-5)
        kn2.BackgroundColor3=C.white;kn2.BorderSizePixel=0;corner(99,kn2)
        kn2.InputBegan:Connect(function(inp)
            if inp.UserInputType==Enum.UserInputType.MouseButton1 then
                colorDragging={
                    idx=idx,rgb=rgb,fi=fi,kn=kn2,
                    updateFn=updateColor,
                    trackPos=tr.AbsolutePosition,
                    trackSize=tr.AbsoluteSize,
                }
            end
        end)
    end
    ghost.ZIndex=3
    ghost.MouseButton1Click:Connect(function()
        if popup.Visible then popup.Visible=false;if activeDD==popup then activeDD=nil end;return end
        closeActiveDD()
        local abs=swatch.AbsolutePosition
        popup.Position=UDim2.new(0,abs.X-130,0,abs.Y+26);popup.Visible=true;activeDD=popup
    end)
end

local function mkButton(parent,label,onClick,order)
    local row=Instance.new("Frame",parent);row.LayoutOrder=order;row.Size=UDim2.new(1,0,0,32)
    row.BackgroundColor3=C.accentD;row.BackgroundTransparency=0.1;row.BorderSizePixel=0;corner(6,row)
    row.MouseEnter:Connect(function() tw(row,.08,{BackgroundColor3=Color3.fromRGB(90,20,20),BackgroundTransparency=0}) end)
    row.MouseLeave:Connect(function() tw(row,.08,{BackgroundColor3=C.accentD,BackgroundTransparency=0.1}) end)
    local lbl=Instance.new("TextLabel",row);lbl.Size=UDim2.new(1,0,1,0);lbl.BackgroundTransparency=1
    lbl.Text=label;lbl.TextColor3=C.accent;lbl.TextSize=11;lbl.Font=Enum.Font.GothamBold;lbl.TextXAlignment=Enum.TextXAlignment.Center
    local btn=Instance.new("TextButton",row);btn.Size=UDim2.new(1,0,1,0);btn.BackgroundTransparency=1;btn.Text=""
    btn.MouseButton1Click:Connect(function() closeActiveDD();onClick() end);return row
end

-- ══ Player list ══
local function buildPlayerList(panel,startOrder,dict,headerText)
    secHead(panel,headerText,startOrder)
    local searchRow=Instance.new("Frame",panel);searchRow.LayoutOrder=startOrder+1
    searchRow.Size=UDim2.new(1,0,0,34);searchRow.BackgroundColor3=C.row;searchRow.BackgroundTransparency=0.1;searchRow.BorderSizePixel=0;corner(6,searchRow)
    local sinp=Instance.new("TextBox",searchRow)
    sinp.Size=UDim2.new(1,-16,0,24);sinp.Position=UDim2.new(0,8,0.5,-12)
    sinp.BackgroundColor3=C.bg3;sinp.BackgroundTransparency=0.2;sinp.BorderSizePixel=0
    sinp.Text="";sinp.PlaceholderText="Search...";sinp.PlaceholderColor3=C.textDim
    sinp.TextColor3=C.text;sinp.TextSize=11;sinp.Font=Enum.Font.Gotham;sinp.ClearTextOnFocus=false
    corner(5,sinp);pad(0,0,6,6,sinp)
    local listFrame=Instance.new("Frame",panel);listFrame.LayoutOrder=startOrder+2
    listFrame.Size=UDim2.new(1,0,0,0);listFrame.AutomaticSize=Enum.AutomaticSize.Y;listFrame.BackgroundTransparency=1
    local ll=Instance.new("UIListLayout",listFrame);ll.Padding=UDim.new(0,4)
    local function refresh()
        local query=sinp.Text:lower()
        for _,ch in listFrame:GetChildren() do if not ch:IsA("UIListLayout") then ch:Destroy() end end
        for _,p in Players:GetPlayers() do
            if p==LP then continue end
            if query~="" and not p.DisplayName:lower():find(query,1,true) and not p.Name:lower():find(query,1,true) then continue end
            local row=Instance.new("Frame",listFrame);row.Size=UDim2.new(1,0,0,36)
            row.BackgroundColor3=C.row;row.BackgroundTransparency=0.1;row.BorderSizePixel=0;corner(6,row)
            row.MouseEnter:Connect(function() tw(row,.08,{BackgroundColor3=C.rowHov,BackgroundTransparency=0}) end)
            row.MouseLeave:Connect(function() tw(row,.08,{BackgroundColor3=C.row,BackgroundTransparency=0.1}) end)
            local thumb=Instance.new("ImageLabel",row)
            thumb.Size=UDim2.new(0,24,0,24);thumb.Position=UDim2.new(0,8,0.5,-12);thumb.BackgroundTransparency=1;corner(4,thumb)
            pcall(function() thumb.Image="rbxthumb://type=AvatarHeadShot&id="..p.UserId.."&w=48&h=48" end)
            local nl=Instance.new("TextLabel",row);nl.Size=UDim2.new(1,-80,1,0);nl.Position=UDim2.new(0,38,0,0)
            nl.BackgroundTransparency=1;nl.Text=p.DisplayName;nl.TextColor3=C.text;nl.TextSize=11;nl.Font=Enum.Font.Gotham;nl.TextXAlignment=Enum.TextXAlignment.Left
            local on=dict[p.UserId]==true
            local track=Instance.new("Frame",row);track.Size=UDim2.new(0,34,0,17);track.Position=UDim2.new(1,-44,0.5,-8.5)
            track.BackgroundColor3=on and C.accentD or C.bg3;track.BorderSizePixel=0;corner(99,track)
            local thmb=Instance.new("Frame",track);thmb.Size=UDim2.new(0,13,0,13)
            thmb.Position=on and UDim2.new(1,-15,0.5,-6.5) or UDim2.new(0,2,0.5,-6.5)
            thmb.BackgroundColor3=on and C.accent or C.textDim;thmb.BorderSizePixel=0;corner(99,thmb)
            local gb=Instance.new("TextButton",row);gb.Size=UDim2.new(1,0,1,0);gb.BackgroundTransparency=1;gb.Text="";gb.ZIndex=2
            gb.MouseButton1Click:Connect(function()
                dict[p.UserId]=not (dict[p.UserId]==true);local nowOn=dict[p.UserId]==true
                tw(thmb,.1,{Position=nowOn and UDim2.new(1,-15,0.5,-6.5) or UDim2.new(0,2,0.5,-6.5),BackgroundColor3=nowOn and C.accent or C.textDim})
                tw(track,.1,{BackgroundColor3=nowOn and C.accentD or C.bg3});autosave()
            end)
        end
    end
    sinp:GetPropertyChangedSignal("Text"):Connect(function() refresh() end)
    refresh()
    Players.PlayerAdded:Connect(function() refresh() end)
    Players.PlayerRemoving:Connect(function() task.wait(0.5);refresh() end)
    local allOn=false
    mkButton(panel,"Select All / None",function()
        allOn=not allOn
        for _,p in Players:GetPlayers() do if p~=LP then dict[p.UserId]=allOn end end
        refresh();autosave()
    end,startOrder+3)
    mkButton(panel,"Clear All",function()
        for k in pairs(dict) do dict[k]=nil end
        allOn=false;refresh();autosave()
    end,startOrder+4)
    mkButton(panel,"Refresh",function() refresh() end,startOrder+5)
end

-- ══ BUILD PANELS ══

local combatP   = newPanel("Combat")
local teamP     = newPanel("Team")
local raidP     = newPanel("Raid Focus")
local espP      = newPanel("ESP")
local movP      = newPanel("Movement")
local worldP    = newPanel("World")
local tpP       = newPanel("Teleport")
local sessionP  = newPanel("Session")
local settingsP = newPanel("Settings")

-- COMBAT
secHead(combatP,"AIMLOCK",1)
mkToggle(combatP,"Enabled",function() return CFG.Aimlock.Enabled end,function(v) CFG.Aimlock.Enabled=v end,2)
mkDropdown(combatP,"Mode",{"Hold","Toggle"},function() return CFG.Aimlock.Mode end,function(v) CFG.Aimlock.Mode=v end,3)
mkKeyPicker(combatP,"Key",function() return CFG.Aimlock.Key end,function(v) CFG.Aimlock.Key=v end,4)
mkDropdown(combatP,"Target Bone",{"Head","UpperTorso","HumanoidRootPart"},function() return CFG.Aimlock.Bone end,function(v) CFG.Aimlock.Bone=v end,5)
mkSlider(combatP,"FOV",function() return CFG.Aimlock.FOV end,function(v) CFG.Aimlock.FOV=v end,20,400,6,"%.0f px")
mkSlider(combatP,"Smoothness",function() return CFG.Aimlock.Smoothness end,function(v) CFG.Aimlock.Smoothness=v end,0.01,0.5,7,"%.2f")
mkSlider(combatP,"Prediction",function() return CFG.Aimlock.Prediction end,function(v) CFG.Aimlock.Prediction=v end,0,0.4,8,"%.2f s")
mkToggle(combatP,"Draw FOV",function() return CFG.Aimlock.DrawFOV end,function(v) CFG.Aimlock.DrawFOV=v;AimCircle.Visible=v end,9)
mkToggle(combatP,"Wall Check",function() return CFG.Aimlock.WallCheck end,function(v) CFG.Aimlock.WallCheck=v end,10)
mkToggle(combatP,"Knock Check",function() return CFG.Aimlock.KnockCheck end,function(v) CFG.Aimlock.KnockCheck=v end,11)

-- TEAM
buildPlayerList(teamP,1,CFG.TeamWhitelist,"WHITELIST — ESP shown, aimlock skipped")

-- RAID FOCUS
do
    local infoRow=Instance.new("Frame",raidP);infoRow.LayoutOrder=1;infoRow.Size=UDim2.new(1,0,0,30);infoRow.BackgroundTransparency=1
    local infoLbl=Instance.new("TextLabel",infoRow);infoLbl.Size=UDim2.new(1,0,1,0);infoLbl.BackgroundTransparency=1
    infoLbl.Text="Empty = everyone. Selected = only them get ESP+lock."
    infoLbl.TextColor3=C.textDim;infoLbl.TextSize=10;infoLbl.Font=Enum.Font.Gotham;infoLbl.TextWrapped=true
end
buildPlayerList(raidP,2,CFG.RaidFocus,"RAID FOCUS — restrict ESP+aimlock")

-- ESP
secHead(espP,"ESP",1)
mkToggle(espP,"Enabled",function() return CFG.ESP.Enabled end,function(v) CFG.ESP.Enabled=v end,2)
mkSlider(espP,"Max Distance",function() return CFG.ESP.MaxDistance end,function(v) CFG.ESP.MaxDistance=v end,50,2000,3,"%.0f m")
secHead(espP,"BOX",10)
mkToggle(espP,"Box",function() return CFG.ESP.Box end,function(v) CFG.ESP.Box=v end,11)
mkColorPicker(espP,"Box Color",function() return CFG.ESP.BoxColor end,function(v) CFG.ESP.BoxColor=v end,12)
mkToggle(espP,"Box Fill",function() return CFG.ESP.BoxFill end,function(v) CFG.ESP.BoxFill=v end,13)
mkColorPicker(espP,"Fill Color",function() return CFG.ESP.BoxFillColor end,function(v) CFG.ESP.BoxFillColor=v end,14)
mkSlider(espP,"Fill Transparency",function() return CFG.ESP.FillTransparency end,function(v) CFG.ESP.FillTransparency=v end,0,1,15,"%.2f")
secHead(espP,"NAME",20)
mkToggle(espP,"Names",function() return CFG.ESP.Name end,function(v) CFG.ESP.Name=v end,21)
mkDropdown(espP,"Name Style",{"Default","Monospace","Plex","Antique"},function() return CFG.ESP.NameStyle end,function(v) CFG.ESP.NameStyle=v end,22)
mkColorPicker(espP,"Name Color",function() return CFG.ESP.NameColor end,function(v) CFG.ESP.NameColor=v end,23)
mkColorPicker(espP,"Target Color",function() return CFG.ESP.TargetNameColor end,function(v) CFG.ESP.TargetNameColor=v end,24)
secHead(espP,"OTHER",30)
mkToggle(espP,"Health Bar",function() return CFG.ESP.Health end,function(v) CFG.ESP.Health=v end,31)
mkToggle(espP,"Distance",function() return CFG.ESP.Distance end,function(v) CFG.ESP.Distance=v end,32)
mkToggle(espP,"Bones",function() return CFG.ESP.Bones end,function(v) CFG.ESP.Bones=v end,33)
mkColorPicker(espP,"Bone Color",function() return CFG.ESP.BoneColor end,function(v) CFG.ESP.BoneColor=v end,34)

-- MOVEMENT
secHead(movP,"WALK SPEED",1)
mkToggle(movP,"Enabled##WS",function() return CFG.Movement.WalkSpeedEnabled end,function(v) CFG.Movement.WalkSpeedEnabled=v;if not v then local hum=getHum(getChar(LP));if hum then hum.WalkSpeed=16 end end end,2)
mkSlider(movP,"Speed",function() return CFG.Movement.WalkSpeed end,function(v) CFG.Movement.WalkSpeed=v end,16,255,3,"%.0f")
mkKeyPicker(movP,"Toggle Key",function() return CFG.Movement.WalkSpeedKey end,function(v) CFG.Movement.WalkSpeedKey=v;setupWSKey() end,4)
secHead(movP,"FLY",10)
mkToggle(movP,"Fly",function() return CFG.Movement.Fly end,function(v) CFG.Movement.Fly=v;if v then startFly() else stopFly() end end,11)
mkSlider(movP,"Fly Speed",function() return CFG.Movement.FlySpeed end,function(v) CFG.Movement.FlySpeed=v end,5,200,12,"%.0f")
secHead(movP,"JUMP",20)
mkSlider(movP,"Jump Power",function() return CFG.Movement.JumpPower end,function(v) setJP(v) end,0,500,21,"%.0f")
mkToggle(movP,"Infinite Jump",function() return CFG.Movement.InfiniteJump end,function(v) CFG.Movement.InfiniteJump=v end,22)
secHead(movP,"MISC",30)
mkToggle(movP,"Noclip",function() return CFG.Movement.Noclip end,function(v) CFG.Movement.Noclip=v;if v then startNoclip() else stopNoclip() end end,31)
mkToggle(movP,"360 Spin",function() return CFG.Movement.SpinEnabled end,function(v) CFG.Movement.SpinEnabled=v;if v then startSpin() end end,32)
mkSlider(movP,"Spin Speed",function() return CFG.Movement.SpinSpeed end,function(v) CFG.Movement.SpinSpeed=v end,1,50,33,"%.0f")
mkToggle(movP,"Low Gravity",function() return CFG.Movement.LowGravity end,function(v) CFG.Movement.LowGravity=v;if v then workspace.Gravity=CFG.Movement.Gravity else workspace.Gravity=196.2 end end,34)
mkSlider(movP,"Gravity",function() return CFG.Movement.Gravity end,function(v) CFG.Movement.Gravity=v;if CFG.Movement.LowGravity then workspace.Gravity=v end end,5,196.2,35,"%.1f")

-- WORLD
secHead(worldP,"LIGHTING",1)
mkToggle(worldP,"Fullbright",function() return CFG.World.Fullbright end,function(v) CFG.World.Fullbright=v;applyWorld() end,2)
mkSlider(worldP,"Time of Day",function() return CFG.World.TimeOfDay end,function(v) CFG.World.TimeOfDay=v;if not CFG.World.Fullbright then applyWorld() end end,0,24,3,"%.0f:00")
mkSlider(worldP,"Haze",function() return CFG.World.Haze end,function(v) CFG.World.Haze=v;if not CFG.World.Fullbright then applyWorld() end end,0,2.375,4,"%.2f")
mkSlider(worldP,"Glare",function() return CFG.World.Glare end,function(v) CFG.World.Glare=v;if not CFG.World.Fullbright then applyWorld() end end,0,10,5,"%.1f")
mkToggle(worldP,"Hide Nametags",function() return CFG.World.HideNametags end,function(v) CFG.World.HideNametags=v;applyWorld() end,6)
secHead(worldP,"SKYBOX",10)
mkDropdown(worldP,"Skybox",{"None","Bluesky","Midnight","Sunset","Space","Pink","Foggy","Neon"},function() return CFG.World.Skybox end,function(v) CFG.World.Skybox=v;applySkybox() end,11)
secHead(worldP,"RAIN",20)
mkToggle(worldP,"Rain",function() return CFG.World.Rain end,function(v) CFG.World.Rain=v;if v then startRain() else stopRain() end end,21)
mkToggle(worldP,"Rainbow",function() return CFG.World.RainRainbow end,function(v) CFG.World.RainRainbow=v end,22)
mkSlider(worldP,"Radius",function() return CFG.World.RainRadius end,function(v) CFG.World.RainRadius=v end,10,200,23,"%.0f")
mkSlider(worldP,"Speed",function() return CFG.World.RainSpeed end,function(v) CFG.World.RainSpeed=v end,1,20,24,"%.0f")
mkSlider(worldP,"Amount",function() return CFG.World.RainAmount end,function(v) CFG.World.RainAmount=v end,10,150,25,"%.0f")
mkSlider(worldP,"Length",function() return CFG.World.RainLength end,function(v) CFG.World.RainLength=v end,0.5,10,26,"%.1f")
mkSlider(worldP,"Transparency",function() return CFG.World.RainTransparency end,function(v) CFG.World.RainTransparency=v end,0,1,27,"%.2f")
mkColorPicker(worldP,"Rain Color",function() return CFG.World.RainColor end,function(v) CFG.World.RainColor=v end,28)

-- TELEPORT
secHead(tpP,"SAVED POSITION",1)
local savedTxt;do
    local row=Instance.new("Frame",tpP);row.LayoutOrder=2;row.Size=UDim2.new(1,0,0,28);row.BackgroundTransparency=1
    savedTxt=Instance.new("TextLabel",row);savedTxt.Size=UDim2.new(1,0,1,0);savedTxt.BackgroundTransparency=1
    savedTxt.Text="No position saved";savedTxt.TextColor3=C.textDim;savedTxt.TextSize=11;savedTxt.Font=Enum.Font.Gotham
end
mkButton(tpP,"Save Current Position",function()
    local root=getRoot(getChar(LP));if root then CFG.Teleport.SavedCF=root.CFrame;savedTxt.Text="Saved";savedTxt.TextColor3=C.green end
end,3)
mkButton(tpP,"Teleport to Saved",function()
    local root=getRoot(getChar(LP));if root and CFG.Teleport.SavedCF then root.CFrame=CFG.Teleport.SavedCF end
end,4)
secHead(tpP,"TELEPORT TO PLAYER",10)
local selectedTxt;local tpSinp;do
    local searchRow=Instance.new("Frame",tpP);searchRow.LayoutOrder=11;searchRow.Size=UDim2.new(1,0,0,34)
    searchRow.BackgroundColor3=C.row;searchRow.BackgroundTransparency=0.1;searchRow.BorderSizePixel=0;corner(6,searchRow)
    tpSinp=Instance.new("TextBox",searchRow);tpSinp.Size=UDim2.new(1,-16,0,24);tpSinp.Position=UDim2.new(0,8,0.5,-12)
    tpSinp.BackgroundColor3=C.bg3;tpSinp.BackgroundTransparency=0.2;tpSinp.BorderSizePixel=0
    tpSinp.Text="";tpSinp.PlaceholderText="Search player name...";tpSinp.PlaceholderColor3=C.textDim
    tpSinp.TextColor3=C.text;tpSinp.TextSize=11;tpSinp.Font=Enum.Font.Gotham;tpSinp.ClearTextOnFocus=false
    corner(5,tpSinp);pad(0,0,6,6,tpSinp)
    local resultFrame=Instance.new("Frame",tpP);resultFrame.LayoutOrder=12;resultFrame.Size=UDim2.new(1,0,0,0)
    resultFrame.AutomaticSize=Enum.AutomaticSize.Y;resultFrame.BackgroundTransparency=1
    local rll=Instance.new("UIListLayout",resultFrame);rll.Padding=UDim.new(0,3)
    local selPlayer=nil
    local function buildResults(query)
        for _,ch in resultFrame:GetChildren() do if not ch:IsA("UIListLayout") then ch:Destroy() end end
        query=query:lower()
        for _,pl in Players:GetPlayers() do
            if pl==LP then continue end
            if query~="" and not pl.DisplayName:lower():find(query,1,true) and not pl.Name:lower():find(query,1,true) then continue end
            local rrow=Instance.new("TextButton",resultFrame);rrow.Size=UDim2.new(1,0,0,32)
            local sel=selPlayer==pl;rrow.BackgroundColor3=sel and Color3.fromRGB(55,13,13) or C.row
            rrow.BackgroundTransparency=sel and 0 or 0.1;rrow.BorderSizePixel=0;corner(6,rrow);rrow.Text="";rrow.AutoButtonColor=false
            local th=Instance.new("ImageLabel",rrow);th.Size=UDim2.new(0,22,0,22);th.Position=UDim2.new(0,6,0.5,-11)
            th.BackgroundTransparency=1;corner(4,th)
            pcall(function() th.Image="rbxthumb://type=AvatarHeadShot&id="..pl.UserId.."&w=48&h=48" end)
            local nl=Instance.new("TextLabel",rrow);nl.Size=UDim2.new(1,-36,1,0);nl.Position=UDim2.new(0,34,0,0)
            nl.BackgroundTransparency=1;nl.Text=pl.DisplayName.." (@"..pl.Name..")"
            nl.TextColor3=sel and C.accent or C.text;nl.TextSize=11;nl.Font=Enum.Font.Gotham;nl.TextXAlignment=Enum.TextXAlignment.Left
            rrow.MouseEnter:Connect(function() if selPlayer~=pl then tw(rrow,.08,{BackgroundColor3=C.rowHov,BackgroundTransparency=0}) end end)
            rrow.MouseLeave:Connect(function() if selPlayer~=pl then tw(rrow,.08,{BackgroundColor3=C.row,BackgroundTransparency=0.1}) end end)
            rrow.MouseButton1Click:Connect(function()
                selPlayer=pl;CFG.Teleport.SelectedPlayer=pl
                if selectedTxt then selectedTxt.Text="Selected: "..pl.DisplayName;selectedTxt.TextColor3=C.green end
                buildResults(tpSinp.Text)
            end)
        end
    end
    tpSinp:GetPropertyChangedSignal("Text"):Connect(function() buildResults(tpSinp.Text) end)
    buildResults("")
    Players.PlayerAdded:Connect(function() buildResults(tpSinp.Text) end)
    Players.PlayerRemoving:Connect(function() task.wait(0.3);buildResults(tpSinp.Text) end)
end
do
    local row=Instance.new("Frame",tpP);row.LayoutOrder=13;row.Size=UDim2.new(1,0,0,26);row.BackgroundTransparency=1
    selectedTxt=Instance.new("TextLabel",row);selectedTxt.Size=UDim2.new(1,0,1,0);selectedTxt.BackgroundTransparency=1
    selectedTxt.Text="No player selected";selectedTxt.TextColor3=C.textDim;selectedTxt.TextSize=11;selectedTxt.Font=Enum.Font.Gotham
end
mkButton(tpP,"Teleport to Selected",function()
    if CFG.Teleport.SelectedPlayer then
        local tc=getChar(CFG.Teleport.SelectedPlayer);local tr=getRoot(tc);local root=getRoot(getChar(LP))
        if root and tr then root.CFrame=tr.CFrame+Vector3.new(0,3,0) end
    end
end,14)
mkKeyPicker(tpP,"TP Key",function() return CFG.Teleport.TeleportKey end,function(v) CFG.Teleport.TeleportKey=v end,15)

-- SESSION
secHead(sessionP,"FEATURES",1)
mkToggle(sessionP,"Infinite Zoom",function() return CFG.Session.InfiniteZoom end,function(v) CFG.Session.InfiniteZoom=v end,2)
mkToggle(sessionP,"Anti AFK",function() return CFG.Session.AntiAFK end,function(v) CFG.Session.AntiAFK=v end,3)
mkButton(sessionP,"Copy Server ID",function()
    pcall(function() setclipboard(game.JobId) end)
    pcall(function() game:GetService("StarterGui"):SetCore("SendNotification",{Title="303HD",Text="Server ID copied.",Duration=2}) end)
end,4)

-- SETTINGS
secHead(settingsP,"INTERFACE",1)
mkKeyPicker(settingsP,"Hide UI Key",function() return CFG.Settings.HideKey end,function(v) CFG.Settings.HideKey=v end,2)
mkSlider(settingsP,"FPS Cap",function() return CFG.Settings.FPSCap end,function(v) CFG.Settings.FPSCap=v;applyFPSCap() end,60,1000,3,"%.0f fps")
mkButton(settingsP,"PANIC — Remove All",function()
    CFG.Aimlock.Enabled=false;CFG.ESP.Enabled=false;CFG.Movement.Fly=false
    CFG.Movement.Noclip=false;CFG.Movement.SpinEnabled=false;CFG.World.Rain=false
    CFG.World.Fullbright=false;CFG.Session.InfiniteZoom=false
    stopFly();stopNoclip();stopRain()
    for _,o in pairs(ESPO) do hideESP(o) end
    AimCircle.Visible=false;AimDot.Visible=false
    workspace.Gravity=196.2;Lighting.GlobalShadows=true;Lighting.Brightness=1
    local atm=Lighting:FindFirstChildOfClass("Atmosphere")
    if atm then atm.Density=0.395;atm.Haze=0;atm.Glare=0 end
    local sky=Lighting:FindFirstChildOfClass("Sky");if sky then sky:Destroy() end
    sg:Destroy()
end,4)

secHead(settingsP,"CONFIGS",10)
local configListFrame=Instance.new("Frame",settingsP);configListFrame.LayoutOrder=11
configListFrame.Size=UDim2.new(1,0,0,0);configListFrame.AutomaticSize=Enum.AutomaticSize.Y;configListFrame.BackgroundTransparency=1
local cll2=Instance.new("UIListLayout",configListFrame);cll2.Padding=UDim.new(0,3)
local function refreshConfigList()
    for _,ch in configListFrame:GetChildren() do if not ch:IsA("UIListLayout") then ch:Destroy() end end
    for name,_ in pairs(CFG.Settings.Configs) do
        local crow=Instance.new("Frame",configListFrame);crow.Size=UDim2.new(1,0,0,32)
        crow.BackgroundColor3=name==CFG.Settings.ActiveConfig and Color3.fromRGB(55,13,13) or C.row
        crow.BackgroundTransparency=name==CFG.Settings.ActiveConfig and 0 or 0.1;crow.BorderSizePixel=0;corner(6,crow)
        crow.MouseEnter:Connect(function() if name~=CFG.Settings.ActiveConfig then tw(crow,.08,{BackgroundColor3=C.rowHov,BackgroundTransparency=0}) end end)
        crow.MouseLeave:Connect(function() if name~=CFG.Settings.ActiveConfig then tw(crow,.08,{BackgroundColor3=C.row,BackgroundTransparency=0.1}) end end)
        local nl=Instance.new("TextLabel",crow);nl.Size=UDim2.new(1,-90,1,0);nl.Position=UDim2.new(0,10,0,0)
        nl.BackgroundTransparency=1;nl.Text=name;nl.TextColor3=C.text;nl.TextSize=11;nl.Font=Enum.Font.Gotham;nl.TextXAlignment=Enum.TextXAlignment.Left
        local lb=Instance.new("TextButton",crow);lb.Size=UDim2.new(0,38,0,22);lb.Position=UDim2.new(1,-88,0.5,-11)
        lb.BackgroundColor3=C.accentD;lb.BackgroundTransparency=0.1;lb.BorderSizePixel=0
        lb.Text="Load";lb.TextColor3=C.accent;lb.TextSize=10;lb.Font=Enum.Font.GothamBold;corner(5,lb)
        lb.MouseButton1Click:Connect(function() loadNamedConfig(name);CFG.Settings.ActiveConfig=name;refreshConfigList();autosave() end)
        local db=Instance.new("TextButton",crow);db.Size=UDim2.new(0,38,0,22);db.Position=UDim2.new(1,-46,0.5,-11)
        db.BackgroundColor3=Color3.fromRGB(50,10,10);db.BackgroundTransparency=0.1;db.BorderSizePixel=0
        db.Text="Del";db.TextColor3=C.accent;db.TextSize=10;db.Font=Enum.Font.GothamBold;corner(5,db)
        db.MouseButton1Click:Connect(function()
            deleteNamedConfig(name);if CFG.Settings.ActiveConfig==name then CFG.Settings.ActiveConfig="" end
            refreshConfigList();autosave()
        end)
    end
end
local ni=Instance.new("Frame",settingsP);ni.LayoutOrder=12;ni.Size=UDim2.new(1,0,0,34)
ni.BackgroundColor3=C.row;ni.BackgroundTransparency=0.1;ni.BorderSizePixel=0;corner(6,ni)
local niBox=Instance.new("TextBox",ni);niBox.Size=UDim2.new(1,-16,0,24);niBox.Position=UDim2.new(0,8,0.5,-12)
niBox.BackgroundColor3=C.bg3;niBox.BackgroundTransparency=0.2;niBox.BorderSizePixel=0
niBox.Text="";niBox.PlaceholderText="Config name...";niBox.PlaceholderColor3=C.textDim
niBox.TextColor3=C.text;niBox.TextSize=11;niBox.Font=Enum.Font.Gotham;niBox.ClearTextOnFocus=false
corner(5,niBox);pad(0,0,6,6,niBox)
mkButton(settingsP,"Create & Save Config",function()
    local name=niBox.Text;if name=="" then return end
    saveNamedConfig(name);CFG.Settings.ActiveConfig=name;refreshConfigList();autosave()
end,13)
refreshConfigList()

-- ══ Tabs ══
local tabDefs={
    {name="Combat"},{name="Team"},{name="Raid Focus"},{name="ESP"},
    {name="Movement"},{name="World"},{name="Teleport"},{name="Session"},{name="Settings"}
}
local tabBtns={};local currentTab=""

local function switchTab(name)
    currentTab=name;closeActiveDD()
    for _,p in pairs(panels) do p.Visible=false end
    if panels[name] then panels[name].Visible=true end
    for _,tb in ipairs(tabBtns) do
        local on=tb.name==name
        tw(tb.btn,.1,{BackgroundColor3=on and Color3.fromRGB(45,10,10) or C.bg3,BackgroundTransparency=on and 0 or 0.1})
        tb.lbl.TextColor3=on and C.accent or C.textDim
        local bar=tb.btn:FindFirstChild("Bar")
        if on then
            if not bar then bar=Instance.new("Frame",tb.btn);bar.Name="Bar";bar.Size=UDim2.new(0,2,0.55,0);bar.Position=UDim2.new(0,1,0.225,0);bar.BackgroundColor3=C.accent;bar.BorderSizePixel=0;corner(99,bar) end
            bar.Visible=true
        else if bar then bar.Visible=false end end
    end
end

for i,def in ipairs(tabDefs) do
    local btn=Instance.new("TextButton",sidebar);btn.LayoutOrder=i;btn.Size=UDim2.new(1,-6,0,34)
    btn.BackgroundColor3=C.bg3;btn.BackgroundTransparency=0.1;btn.Text="";btn.BorderSizePixel=0;corner(6,btn)
    local lbl=Instance.new("TextLabel",btn);lbl.Size=UDim2.new(1,-10,1,0);lbl.Position=UDim2.new(0,10,0,0)
    lbl.BackgroundTransparency=1;lbl.Text=def.name;lbl.TextColor3=C.textDim;lbl.TextSize=10
    lbl.Font=Enum.Font.Gotham;lbl.TextXAlignment=Enum.TextXAlignment.Left
    btn.MouseEnter:Connect(function() if currentTab~=def.name then tw(btn,.08,{BackgroundColor3=C.rowHov,BackgroundTransparency=0}) end end)
    btn.MouseLeave:Connect(function() if currentTab~=def.name then tw(btn,.08,{BackgroundColor3=C.bg3,BackgroundTransparency=0.1}) end end)
    btn.MouseButton1Click:Connect(function() switchTab(def.name) end)
    table.insert(tabBtns,{name=def.name,btn=btn,lbl=lbl})
end
switchTab("Combat")

searchBox:GetPropertyChangedSignal("Text"):Connect(function()
    local q=searchBox.Text:lower();closeActiveDD()
    if q=="" then for _,r in ipairs(allRows) do r.row.Visible=true end;switchTab(currentTab);return end
    for _,p in pairs(panels) do p.Visible=false end
    local shown={}
    for _,r in ipairs(allRows) do
        local match=r.label:find(q,1,true);r.row.Visible=match~=nil
        if match and not shown[r.panel] then shown[r.panel]=true;if panels[r.panel] then panels[r.panel].Visible=true end end
    end
end)

local dragOff=nil
top.InputBegan:Connect(function(inp)
    if inp.UserInputType==Enum.UserInputType.MouseButton1 then
        dragOff=Vector2.new(inp.Position.X-win.AbsolutePosition.X,inp.Position.Y-win.AbsolutePosition.Y)
        closeActiveDD()
    end
end)
top.InputEnded:Connect(function(inp) if inp.UserInputType==Enum.UserInputType.MouseButton1 then dragOff=nil end end)
UserInputService.InputChanged:Connect(function(inp)
    if dragOff and inp.UserInputType==Enum.UserInputType.MouseMovement then
        win.Position=UDim2.new(0,inp.Position.X-dragOff.X,0,inp.Position.Y-dragOff.Y)
    end
end)

local minimized=false
closeBtn.MouseButton1Click:Connect(function() win.Visible=false end)
minBtn.MouseButton1Click:Connect(function()
    minimized=not minimized;closeActiveDD()
    tw(win,.15,{Size=minimized and UDim2.new(0,580,0,40) or UDim2.new(0,580,0,440)})
    sidebar.Visible=not minimized;content.Visible=not minimized;sdiv.Visible=not minimized
    minBtn.Text=minimized and "+" or "-"
end)

UserInputService.InputBegan:Connect(function(inp,gpe)
    if gpe then return end
    if inp.KeyCode==CFG.Settings.HideKey then
        CFG.Settings.UIVisible=not CFG.Settings.UIVisible;win.Visible=CFG.Settings.UIVisible
    end
    if inp.KeyCode==CFG.Aimlock.Key and CFG.Aimlock.Enabled then
        if CFG.Aimlock.Mode=="Hold" then
            aimHeld=true
            if not locked then locked=bestTarget(CFG.Aimlock.FOV,CFG.Aimlock.Bone,CFG.Aimlock.Prediction) end
        else
            aimToggleOn=not aimToggleOn
            if aimToggleOn then
                if not locked then locked=bestTarget(CFG.Aimlock.FOV,CFG.Aimlock.Bone,CFG.Aimlock.Prediction) end
            else locked=nil;AimDot.Visible=false end
        end
    end
    if CFG.Teleport.TeleportKey~=Enum.KeyCode.Unknown and inp.KeyCode==CFG.Teleport.TeleportKey then
        if CFG.Teleport.SelectedPlayer then
            local tc=getChar(CFG.Teleport.SelectedPlayer);local tr=getRoot(tc);local root=getRoot(getChar(LP))
            if root and tr then root.CFrame=tr.CFrame+Vector3.new(0,3,0) end
        end
    end
end)

UserInputService.InputEnded:Connect(function(inp)
    if inp.KeyCode==CFG.Aimlock.Key and CFG.Aimlock.Mode=="Hold" then
        aimHeld=false;locked=nil;AimDot.Visible=false
    end
end)

for _,p in Players:GetPlayers() do if p~=LP then mkESP(p) end end
Players.PlayerAdded:Connect(function(p) if p~=LP then mkESP(p) end end)
Players.PlayerRemoving:Connect(function(p)
    rmESP(p)
    if locked and locked.pl==p then locked=nil;AimDot.Visible=false end
end)

applyFPSCap()
task.spawn(function() while task.wait(30) do autosave() end end)

RunService.RenderStepped:Connect(function()
    local vp=Camera.ViewportSize
    local active=(CFG.Aimlock.Mode=="Hold" and aimHeld) or (CFG.Aimlock.Mode=="Toggle" and aimToggleOn)

    if CFG.Session.InfiniteZoom then
        pcall(function() LP.CameraMaxZoomDistance=1e6 end)
        pcall(function() Camera.MaxZoomDistance=1e6 end)
    end

    AimCircle.Visible=CFG.Aimlock.DrawFOV and CFG.Aimlock.Enabled
    AimCircle.Position=Vector2.new(vp.X/2,vp.Y/2);AimCircle.Radius=CFG.Aimlock.FOV
    AimCircle.Color=(active and locked) and Color3.fromRGB(220,50,50) or WHITE

    if active and CFG.Aimlock.Enabled then
        if not locked then
            locked=bestTarget(CFG.Aimlock.FOV,CFG.Aimlock.Bone,CFG.Aimlock.Prediction)
        end
        if locked then
            applyAim(locked)
        else
            AimDot.Visible=false
        end
    else
        AimDot.Visible=false
    end

    if CFG.ESP.Enabled then
        for p,o in pairs(ESPO) do if p~=LP then updESP(p,o) end end
    else for _,o in pairs(ESPO) do hideESP(o) end end
end)