--[[Standard triggers library:
   These are all very sensible standard implementations of menial tasks, like managing what happens when you die, change pose, et cetera.
   If you find yourself not needing one of them in your avatar and would like to remove them; they should be safe to comment out unless otherwise noted in the block comment above their section.
]]
local m = require('triggersAPI')

local hostp = host:isHost()

local unpausedp = function()
   return not client:isPaused()
end

-- Add the standard set of triggers derived from the given trigger. Pardon the inconvenience in commenting but this saves a lot of space.
local function derived(trig)
   local host = m.deriveIf('HOST_'..trig.name,trig,hostp,trig)
   m.deriveIf('HOST_'..trig.name..'_UNPAUSED',trig,hostp,host)
   return m.derive(trig.name..'_UNPAUSED',trig,unpausedp)
end
local function ederived(name)
   local fn = function(self,...)
      if client:isPaused() then
	 return
      end
      return self:run(...)
   end
   m.newIf('HOST_'..name,hostp,events[name])
   local un = m.new(name..'_UNPAUSED',events[name],fn,{isDirect=true})
   return m.deriveIf('HOST_'..name..'_UNPAUSED',un,hostp)
end

--[[Host-only unpaused-only and unpaused-host-only versions for various events
   Unfortunately TICK derived triggers have to be handled separately because if they use ederived, the TICK_UNPAUSED trigger can't be direct or it will pass an additional instance of self to the tail-called run function and quickly stack overflow for some insane reason. Literally how?
]]
m.newIf("HOST_TICK",hostp,events.tick)
local tu = m.new('TICK_UNPAUSED',events.tick,
		 function(self)
		    if client:isPaused() then
		       return
		    end
		    return self:run()
		 end,{isDirect=true})
m.deriveIf('HOST_TICK_UNPAUSED',tu,hostp)
ederived('WORLD_TICK')
ederived('RENDER')
ederived('WORLD_RENDER')
ederived('SKULL_RENDER')
ederived('POST_RENDER')
ederived('ITEM_RENDER')
ederived('ARROW_RENDER')
ederived('TRIDENT_RENDER')
ederived('DAMAGE')
--]=]
--[[Triggers for rendering only in each different RenderMode.
   Unfortunately we do need this map because otherwise we can potentially hit some collisions with events like GUI_RENDER.
]]
for name,mode in pairs({
      FIRST_PERSON='FIRST_PERSON',
      THIRD_PERSON='RENDER',
      FIGURA='FIGURA_GUI',
      UI='MINECRAFT_GUI',
      PAPERDOLL='PAPERDOLL',
      WORLD_FIRST_PERSON='FIRST_PERSON_WORLD',
      IN_WORLD='WORLD',
      SHADER='OTHER'}) do
   local r = m.new(name..'_RENDER',events.render,
		   function(self,d,ctx,mat)
		      if ctx ~= mode then return end
		      local x = self:run(d,ctx,mat)
		      return x
   end)
   derived(r)
   derived(m.derive(name..'_POST_RENDER',r,events.post_render))
end
--]=]
--[[Avatar Render: Render once and only once per frame reguardless of context for your avatar. Whichever one comes first
   Many other things depend on this trigger as it is much more efficient than not deliberating on context in events.render.
]]
local avi = m.new('AVATAR_RENDER',
		  events.render,
		  function(self,d,ctx,mat)
		     if d ~= self.last then
			return self:run(d,ctx,mat)
		     end
		  end,
		  function(self,d)
		     self.last = d
		  end,
		  {last=-1})
m.new('AVATAR_RENDER_UNPAUSED',
      events.render,
      function(self,d,ctx,mat)
	 if client:isPaused() then
	    return
	 elseif d ~= self.last then
	    return self:run(d,ctx,mat)
	 end
      end,{isDirect=true})
--]=]
--[[Pose change: Runs on the frame that your avatar changes entity pose
   NEEDS: AVATAR_RENDER
]]
m.new('POSE_CHANGE',
      m.avatar_render,
      function(self)
	 self.pose = player:getPose()
	 if self.pose == self.prev then
	    return
	 end
	 return {self.prev,self.pose}
      end,
      function(self)
	 self.prev = self.pose
      end,
      {prev='STANDING'})
--]=]
--[[Dimension change: This will run every time your dimension changes]]
m.new('DIMENSION_CHANGE',
      events.tick,
      function(self)
	 self.dimension = player:getDimensionName()
	 if self.dimension == self.prev then
	    return
	 end
	 return {self.prev,self.dimension}
      end,
      function(self)
	 self.prev = self.dimension
end)
--[[Death and respawning]]
m.newSequence(
   "DEAD",events.tick,
   function(self)
      if player:isAlive() then return end
      return true
   end,nil,"DEATH","RESPAWN")
m.newSequence(
   "HOST_DEAD",m.host_tick,
   function(self)
      if player:isAlive() then return end
      return player:getDeathTime()
   end,nil,'HOST_DEATH','HOST_RESPAWN',true)
--]=]
--[[Tick Use Item: A less delayed version of the use_item event]]
m.new(
   'TICK_USE_ITEM',events.TICK,
   function(self)
      local itm = player:getActiveItem()
      local run = itm and itm~=self.state
      self.state = itm
      return run and {itm}
end)
--]=]
--[[Chat open]]
m.newIf(
   'CHAT_OPEN',hostp,events.tick,
   function(self)
      if host:isChatOpen() then
	 return true
      end
end)
--]=]
--[[Idle]]
derived(
   m.new(
      'IDLE',events.tick,
      function(self)
	 if player:isMoving() then
	    self.time = 0
	    return
	 end
	 return self:run(self.time)
      end,
      function(self)
	 local t = self.time
	 self.time = self.time+1
	 return t
      end,{isDirect=true,time=0}))
--]=]
--[[Driving/Riding vehicle sequence: Unfortunately these ALL need eachother]]
m.new('MOUNT')
m.new('DISMOUNT')
m.new('DRIVE')
m.new("RIDE")
m.new('RIDING',events.tick,
      function(self)
	 local ride = player:getVehicle()
	 if not ride then
	    if self.time > 0 then
	       self.time = 0
	       m.DISMOUNT(self.vehicle,self.time)
	    end
	    return
	 end
	 local drive = player:getControlledVehicle()
	 local t = self.time
	 if t == 0 then
	    if drive then
	       m.DRIVE(drive)
	    else
	       m.RIDE(ride)
	    end
	    m.MOUNT(ride,drive==ride)
	 end
	 self.vehicle = drive or ride
	 self.time = self.time+1
	 return {self.vehicle,t,self.vehicle==drive}
      end, {time=0}):addChildren(m.MOUNT,m.DISMOUNT,m.RIDE,m.DRIVE)
--]=]
--[[Getting looked at:
   This makes it much easier to manage things like showing and hiding pronouns on your nameplate or look back at them.
]]
m.newSequence("looked_at",events.tick,function()
		 if client:isPaused() then return end
		 local peeker = client:getViewer():getTargetedEntity()
		 if peeker and peeker:getUUID() == player:getUUID() then
		    return peeker
		 end
end)

return m
