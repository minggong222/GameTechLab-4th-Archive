-- Run from the repository root with Lua 5.4+.
-- Exercise the real EnemyCore against capsule-clearance and navigation-state doubles.
package.preload["GAS/AbilitySystem"] = function() return {} end
package.preload["GAS/Combat"] = function() return {} end
local Vec = {}
Vec.__index = Vec
function FVector(x, y, z) return setmetatable({x=x, y=y, z=z}, Vec) end
function Vec.__add(a,b) return FVector(a.x+b.x,a.y+b.y,a.z+b.z) end
function Vec.__sub(a,b) return FVector(a.x-b.x,a.y-b.y,a.z-b.z) end
function Vec.__mul(a,b) return FVector(a.x*b,a.y*b,a.z*b) end
function Vec:Dot(b) return self.x*b.x+self.y*b.y+self.z*b.z end
function Vec:Length() return math.sqrt(self:Dot(self)) end
function Vec:Normalize() local n=self:Length(); return n>0 and self*(1/n) or FVector(0,0,0) end
function FRotator(p,y,r) return {pitch=p,yaw=y,roll=r} end

local Core = assert(loadfile("DefaultProject/Content/Scripts/Enemy/EnemyCore.lua"))()
Core.DEBUG = false
Core.BarrierFor = function() return nil end
NavPathStatus = {Success=1}
local walls, allies, nav, requests, cancels, stops, input, overrideProbe
local radius = 0.85
obj = {UUID=2, Name="MovementTest"}
function FindActorsInRadius(point, distance)
    local result={}
    for _,a in ipairs(allies) do if (a.Location-point):Length()<=distance then result[#result+1]=a end end
    return result
end
function obj:ProbeMovementObstacle(direction, distance)
    local dir=direction:Normalize()
    if overrideProbe then return overrideProbe(dir,distance) end
    for _,w in ipairs(walls) do
        local into=dir:Dot(w.normal)
        local clearance=(self.Location-w.point):Dot(w.normal)-radius
        if into < -0.0001 and clearance < -into*distance then return w.normal end
    end
    for _,a in ipairs(allies) do
        local to=a.Location-self.Location
        local t=math.max(0,math.min(distance,to:Dot(dir)))
        if (to-dir*t):Length()<radius*2 then
            local n=(self.Location-a.Location):Normalize()
            if dir:Dot(n)<-0.0001 then return n end
        end
    end
end
function obj:AddMovementInput(dir, scale) input=input+dir*scale end
function obj:IsOnGround() return true end
function obj:StopMovement() stops=stops+1 end
function obj:IsNavigationMoving() return nav=="following" end
function obj:IsNavigationBlocked() return nav=="blocked" end
function obj:MoveToLocation() requests=requests+1;nav="following";return NavPathStatus.Success end
function obj:CancelNavigationMove() cancels=cancels+1;nav="cancelled" end
function RaycastGround() return nil end

local function reset(useNav)
    walls,allies,nav,requests,cancels,stops,input,overrideProbe={}, {}, "idle", 0, 0, 0, FVector(0,0,0), nil
    obj.Location=FVector(1.0,0,1);obj.Rotation=FRotator(0,0,0)
    local cfg=Core.Config()
    cfg.useNavigation=useNav;cfg.walkSpeed=400;cfg.separationRadius=2.4;cfg.separationWeight=0.7;cfg.turnRate=0
    Core.ResetMovement()
end
local function tick(goal,dt,direct)
    input=FVector(0,0,0)
    return Core.ChaseTo(goal,dt or 0.1,direct~=false)
end
local function wall(normal,point) walls[#walls+1]={normal=normal,point=point} end
local function safe()
    if input:Length()>0.001 then assert(not obj:ProbeMovementObstacle(input,0.4),"movement points into an obstacle") end
end
local count=0
local function check(name,fn) reset(false);fn();count=count+1;print("PASS "..name) end

check("open ground preserves pursuit",function()
    tick(FVector(10,0,1));assert(input.x>0.99 and math.abs(input.y)<0.001)
end)
check("crowd separation beside a wall remains safe",function()
    obj.Location=FVector(0.9,0,1)
    wall(FVector(1,0,0),FVector(0,0,0))
    allies={{UUID=3,Location=FVector(2.55,0,1)}}
    for _=1,30 do tick(FVector(1,10,1));safe() end
    assert(input:Length()>0.5,"an open escape direction should still be used")
end)
check("capsule width catches a corner missed by the center ray",function()
    wall(FVector(1,0,0),FVector(0,0,0))
    tick(FVector(-5,5,1));safe();assert(input:Length()>0.1)
end)
check("cached direction is rejected when an ally steps in",function()
    tick(FVector(10,0,1),0.016)
    allies={{UUID=3,Location=FVector(2.75,0,1)}}
    tick(FVector(10,0,1),0.016);safe()
    assert(input.x<0.99,"must invalidate the cached forward direction")
end)
check("fully enclosed enemy waits without unchecked reverse input",function()
    overrideProbe=function(dir) return dir*-1 end
    tick(FVector(10,0,1));assert(input:Length()==0 and stops>0)
end)
check("dense crowd can trigger a clear sideways escape",function()
    allies={{UUID=3,Location=FVector(-0.8,0,1)}}
    local escaped=false
    for _=1,15 do tick(FVector(10,0,1));escaped=escaped or math.abs(input.y)>0.9 end
    assert(escaped,"crowd separation must not disable unsticking")
end)
check("strafe validates the direction after separation",function()
    obj.Location=FVector(0.9,0,1)
    wall(FVector(1,0,0),FVector(0,0,0))
    allies={{UUID=3,Location=FVector(2.55,0,1)}}
    for _=1,10 do
        input=FVector(0,0,0);Core.StrafeTo(FVector(0,1,0),0.1);safe()
    end
    assert(input:Length()==0 and stops>0)
end)
check("moving target does not reset the engine blocked timeout early",function()
    Core.Config().useNavigation=true
    for i=1,8 do tick(FVector(i*3,10,1),0.1,false) end
    assert(requests==1,"must retain a request for at least the 0.75s blocked timeout")
end)
check("engine blocked state switches to local escape immediately",function()
    Core.Config().useNavigation=true
    tick(FVector(10,0,1),0.1,false);nav="blocked"
    local onPath=tick(FVector(10,0,1),0.1,false)
    assert(not onPath and requests==1 and input:Length()>0.5)
    for _=1,5 do tick(FVector(10,0,1),0.1,false) end
    assert(requests==1,"blocked path needs a recovery interval")
    for _=1,10 do tick(FVector(10,0,1),0.1,false) end
    assert(requests>=2,"path following must resume after recovery")
end)
check("stationary nav goal still allows periodic updates",function()
    Core.Config().useNavigation=true
    for _=1,13 do tick(FVector(10,0,1),0.1,false) end
    assert(requests==2)
end)
check("arrival cancels navigation and clears drift",function()
    Core.Config().useNavigation=true
    tick(FVector(10,0,1),0.1,false)
    tick(obj.Location,0.1,false)
    assert(cancels==1 and stops==1 and input:Length()==0)
end)
check("overlap still permits movement out of the obstacle",function()
    overrideProbe=function() return FVector(1,0,0) end
    tick(FVector(10,0,1));assert(input.x>0.99)
end)
print(string.format("%d enemy movement regression checks passed",count))
