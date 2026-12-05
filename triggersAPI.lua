--[[ Core triggers library:
   This provides all of the functionality to be able to register and manage new triggers
]]
local events = events

local m = {
   __VERSION = '2.0.0'
}

-- All registered triggers
local triggersAPI = {}

local _m = {
   __name = "TriggersAPI",
   __type = "TriggersAPI",
   __index = function(self,key)
      return rawget(triggersAPI, (type(key) == 'string' and string.upper(key)) or key) or rawget(m,key)
   end,
   __newindex = function(self, key, val)
      return rawset(self,key,val)
   end
}

-- Metatable of each trigger
local trigger = {
   __name = 'Trigger',
   __type = 'Trigger',
}

-- Register a new function onto a trigger just like you can register one onto an event. If the trigger has multiple events it acts on, ALL of those events must not have the function registered on it. Returns self for chaining.
--@param self Trigger
--@param func function
--@param name string?
--@return self
function trigger:register(func, name)
   if name == nil then name = #self.names+1 end
   if not self.override then
      for k,n in ipairs(self.names) do
	 if n == name then
	    error(self.name..' already has a registered function named '..name..' at index '..k..': function '..tostring(self.funcs[k]))
	 end
      end
   end
   table.insert(self.funcs,func)
   table.insert(self.names,name)
   local event = self.event
   if not event or self.required or event:getRegisteredCount(self.id) ~= 0 then
      return self
   end
   event:register(function(...)
	 return self:try(...)
   end, self.id)
   return self
end

-- Remove an entry from the trigger and optionally if applicable update the event it is associated with.
--@param self Trigger
--@param name string
--@param noUpdate boolean?
--@return 0
function trigger:remove(name,noUpdate)
   for k,v in ipairs(self.names) do
      if v == name then
	 table.remove(self.funcs,k)
	 table.remove(self.names,k)
      end
   end
   if not self.event or noUpdate or self.required then
      return 0
   elseif #self.funcs == 0 then
      self.event:remove(self.id)
   end
   return 0
end

-- Clear the trigger's functions. If noUpdate is not set, then it will also un-register the trigger from it's parent event/trigger if any.
--@param self Trigger
--@param noUpdate boolean?
function trigger:clear(noUpdate)
   self.funcs={}
   self.names={}
   if self.event and not (noUpdate or self.required) then
      self.event:remove(self.id)
   end
end

-- Require a trigger to have its event registered. This can be undone with trigger:unrequire
--@return self
function trigger:require()
   if not self.event or self.required then return end
   self.required=true
   if self.event:getRegisteredCount(self.id) == 0 then
      self.event:register(function(...)
	    return self:try(...)
      end,self.id)
   end
   return self
end

-- Un-requires a trigger to be always registered to an event
function trigger:unrequire()
   if not self.event or not self.required then return end
   self.required = false
   if #self.funcs == 0 then
      self.event:remove(self.id)
   end
end

-- Add the given trigger as a child of this trigger and set up the child're register function to require this trigger.
--@param child Trigger
--@return self
function trigger:addChildren(...)
   local _reg = trigger.register
   self.children = self.children or {}
   for i,child in ipairs({...}) do
      if child.parent then
	 error('Bad argument #'..i..". Attempt to assign "..child.name.." as a child of multiple triggers. Previously a child of "..child.parent)
      end
      child.parent = self
      table.insert(self.children,child)
      child.register = function(this, func, name)
	 self:require()
	 for _,c in pairs(this.parent.children) do
	    c.register = nil
	 end
	 return _reg(this,func,name)
      end
   end
   return self
end
      

-- Try to run a trigger by checking its predicate and if successful, run it. This is how triggers are automatically ran from events.
--@param self
--@return any?
function trigger:try(...)
   -- Note that (when using new) triggers without a predicate already set the try method to just run the trigger
   local args = self:predicate(...)
   if args then
      return self:run(table.unpack(args))
   end
end

-- Dummy finalizer function to avoid having to check if methods have them. It saves only a couple of instructions but every bit adds up.
function trigger:final(self,...) end

-- Run a trigger regardless of its predicate passing any arguments (except the self used to call the method) to each registered function. This is useful for calling triggers from other events or calling them like regular functions. Note that this can easily be a footgun if you directly run triggers that are registered with m.newIf.
--@param self Trigger
function trigger:run(...)
   for _,fn in ipairs(self.funcs) do
      fn(...)
   end
   return self:final(...)
end

trigger.__index = trigger
-- This will allow you to call trigger:run by implicitly calling your trigger.
trigger.__call = trigger.run

-- Return if the trigger is being set up and ran on an event. Note that this does not return true just because you call the trigger from an arbitrary event. It must be set up with it as a parent.
--@param self Trigger
--@return boolean
function trigger:hasEvent()
   return self.event == nil
end

-- Get the trigger's event
--@param self Trigger
--@return Event|Trigger?
function trigger:getEvent()
   return self.event
end

-- Return whether the trigger has a predicate
--@param self Trigger
--@return boolean
function trigger:hasPredicate()
   return self.predicate ~= nil
end
trigger.isConditional = trigger.hasPredicate

-- Return the trigger's predicate
--@param self Trigger
--@return function
function trigger:getPredicate()
   return self.predicate
end
trigger.getCondition = trigger.getPredicate

-- Return the names of the trigger's functions
--@param self Trigger
--@return table of strings
function trigger:getNames()
   return self.names
end

-- Return the list of the trigger's functions
--@param self
--@return table of functions
function trigger:getFunctions()
   return self.funcs
end

-- Get all registered functions for this trigger. Returns a table mapping the function names to their definitions followed by the trigger's final function if present.
--@param self
--@return table<string,function>,function?
function trigger:getRegistered()
   local names = self.names
   local funcs = self.funcs
   local out = {}
   for i,name in ipairs(names) do
      out[name]=funcs[i]
   end
   return out,self.final
end

-- Return the trigger's final function
--@param self Trigger
--@return function?
function trigger:getFinalizer()
   return self.final
end

-- Return a function from the list of trigger functions if it exists. Followed by it's name and the index it is registered at.
--@param self Trigger
--@param index number|string
--@return function?,string?,number?
function trigger:getFunction(index)
   local names = self.names
   local funcs = self.funcs
   local name = nil
   local num = nil
   if type(name) == 'number' then
      name = names[index]
      num = index
   else
      name = index
      for n,fname in ipairs(names) do
	 if fname == index then
	    num = n
	    break
	 end
      end
   end
   if name and num then
      return funcs[num],name,num
   end
   return nil
end

-- Get the trigger's event function if any. Returns nil if the trigger has no event. Returns false followed by its event if it has an event but the event function to run the trigger isn't registered. Returns true followed by the event and the name of the function if it is set up to an event function.
--@param self Trigger
--@return boolean,Event|Trigger?
function trigger:getSetOn()
   if not self.event then return nil end
   if self.event:getRegisteredCount(self.id) > 0 then
      return true, self.event
   end
   return false, self.event
end

-- Return whether or not this is a direct trigger
--@return boolean
function trigger:isDirect()
   if rawget(self,'try') then
      return true
   end
   return false
end

-- If a name is given, get whether or not a function with that name is registered on the trigger. Unlike this method for events, this will only return 0 or 1 to be compatible. If there is no name given it will return a count of how many functions are registered on the trigger.
--@param self Trigger
--@param name string?
--@return number
function trigger:getRegisteredCount(name)
   if name ~= nil then
      local names = self.names
      for _,thisname in ipairs(names) do
	 if thisname == name then
	    return 1
	 end
      end
      return 0
   end
   return #self.names
end

-- Internal function to initialize the new soon to be trigger
--@param this table
--@return Trigger
function init(this)
   setmetatable(this,trigger)
   if this.event and this.required then
      this.event:register(function(...)
	    return this:try(...)
      end,this.id)
   end
   rawset(triggersAPI,this.name,this)
   return this
end

-- Make a new trigger at the lowest possible level. This function does nothing that it does not need to do and will not in any way stop you from doing something nonsensical. Should you choose to call this in your own code, you have been warned.
--@param name string
--@param this table
--@return Trigger
local function make(name,this)
   name=name:upper()
   if triggersAPI[name] then
      error("A trigger named "..name..' has already been registered')
   end
   this.id = 'trigger:'..name
   this.name = name
   this.names = this.names or {}
   this.funcs = this.funcs or {}
   this.override = this.override or false
   this.required = this.required or false
   return init(this)
end
m.make = make

-- Derive a new trigger from an existing one. This essentially acts like make, but gets missing definitions from a different existing trigger
--@param name string
--@param from Trigger
--@param this table
--@return Trigger
local function copy(name, from, this)
   name = name:upper()
   this.name = name
   this.id = 'trigger:'..name
   for k,v in pairs(from) do
      if this[k] == nil then
	 this[k] = v
      end
   end
   if #this.funcs ~= #this.names then
      error("The functions and names tables were made out of sync when copying trigger "..from.name..' to '..name)
   end
   return init(this)
end
m.copy = copy
   

-- Register a new normal trigger. Note that all functions registered to the trigger receive their arguments from the return value of the predicate OR the arguments specified when calling the trigger:run method or the trigger itself. Running through trigger:try effectively passes arguments to the predicate like an event funciton would
--@param name string
--@param event Event|Trigger? If this is set, it will automatically be added to the event or trigger.
--@param first function(self,...)|table? If it is a function, that function must expect to take at least self as an argument plus the arguments of whatever environment it is being called in. Depending on whether the trigger is a normal or direct mode trigger it should return a table of arguments to be passed (for normal triggers) or a call to the function you wish to use to run the triggers functions. Usually self:run. Note that calling it as self(...) in this context may result in pinged triggers to silently decide not to run the trigger's functions. If this is a table however it is shifted to being the vars argument.
--@param final function(self,...)|table? If this is a function it should expect to take in the same arguments that the first function takes in. It can return whatever value you desire. If it is a table however it will be shifted to the vars argument.
--@param vars table? Other state variables initial values. They must not conflict with the standard pre-defined fields. There are two special keys that can be in this table. alwaysRegistered and isDirect. alwaysRegistered ensures that if there is an event associated with it, then the event will always have a function that runs trigger:try on it regardless of if the trigger has no body functions. If isDirect is true, then the parameter first becomes this trigger's trigger:try method instead of its predicate and designates the trigger a direct trigger.
--@return Trigger
function m.new(name,event,first,final,vars)
   if type(first) == 'table' then
      vars = first
      final = nil
      first = nil
   elseif type(final) == 'table' then
      vars = final
      final = nil
   end
   vars = vars or {}
   if vars.isDirect then
      vars.isDirect=nil
      vars.try = first
   elseif first == nil then
      vars.try = function(self,...)
	 return self:run(...)
      end
   else
      vars.predicate = first
   end
   vars.final = final
   vars.event = event
   return make(name,vars)
end

-- Register a trigger which is only set up on an event if the given condition is true. Otherwise it registers an eventless dummy version so it is usable if necessary outside the given context. This isn't strictly necessary, but it is a bit clearer than using just new but anding the event with a condition.
--@param name string
--@param condition any If it is a function it must take 0 arguments. Otherwise it is just checked for truthiness
--@param event Event|Trigger
--@param first function(self,...)?
--@param final function(self,...)|table? if it is a table and the vars field is empty this data will represent that field
--@param vars table
--@return Trigger
function m.newIf(name,condition,event,first,final,vars)
   if not event then
      error("Attempt to conditionally create a trigger with no event to assign it to when the precondition is true")
   end
   if (type(condition) == 'function' and condition()) or condition then
      return m.new(name,event,first,final,vars)
   end
   return m.new(name,nil,first,final,vars)
end

-- Create 3 new triggers, one to run at the start of when the predicate returns true, one the whole time, and one to run when the predicate stops returning true.
--@param name string  Name of the main trigger
--@param event Event|Trigger
--@param predicate function(self,...)
--@param final function(self)?
--@param starter string? The name of the trigger ran at the start of the predicate returning true. Defaults to 'START_'..name. If it is a boolean it will become the withResult parameter
--@param stopper string? Name of the trigger ran at the end of the predicate returning true. Defaults to 'STOP_'..name
--@param withResult boolean If this is set, the result of the predicate will be the first argument passed to the start and main triggers.
--@return Trigger,Trigger,Trigger
function m.newSequence(name,event,predicate,final,starter,stopper,withResult)
   if not predicate then
      error('Trigger sequence '..name..' requires a predicate function')
   elseif not event then
      error('Trigger sequence '..name..' must be associated with an event')
   end
   if starter == nil then
      starter = 'START_'..name
   end
   if stopper == nil then
      stopper = 'STOP_'..name
   end
   -- the start and stop triggers have no event because they are ran from the predicate in a mildly hasky display of insanity and thus technically inherit their event
   local start = m.new(starter)
   local stop = m.new(stopper)
   local try -- TODO: make this less redundant
   if withResult then
      try = function(self,...)
	 local now = predicate(self,...)
	 if now == nil then
	    if self.state then
	       self.state = false
	       return stop:run(...)
	    end
	    return
	 end
	 if not self.state then
	    self.state = true
	    start:run(...)
	 end
	 return self:run(now,...)
      end
   else
      try = function(self,...)
	 local now = predicate(self,...)
	 if now == nil then
	    if self.state then
	       self.state = false
	       return stop:run(...)
	    end
	    return
	 end
	 if not self.state then
	    self.state = true
	    start:run(...)
	 end
	 return self:run(...)
      end
   end
   local this = m.new(name,event,try,final,
		      {state=false,
		       children={start,stop},
		       isDirect=true})
   this:addChildren(start,stop)
   return this,start,stop
end

-- Create a new trigger copying all data from a pre-existing trigger and overriding the specified fields.
--@param name string
--@param from string|Trigger|Event Strings will result in the old trigger being looked up in the table of registered triggers. Trying to derive a trigger from an event will either result in just creating a new trigger as normal or an error if the tied field is set because Event.__newindex does not track the registered functions in nearly the same way
--@param event Event|Trigger|false? If you want to set the event of a derived trigger to nil, set this argument to false.
--@param first function(self, ...) returns boolean?
--@param final function(self)?: This will override the final funciton
--@param vars any?
--@return Trigger
function m.derive(name,from,event,first,final,vars)
   vars = vars or {}
   local try = first
   if first ~= nil then
      local og = from.try and from.try or from.predicate
      if og then
	 try = function(self,...)
	    if first(...) then
	       return og(...)
	    end
	 end
      end
   end
   if from.try then
      vars.try = try
   else
      vars.predicate = try
   end
   vars.final = final
   -- This has to be done to allow clearing the event for a derived trigger
   local this = copy(name,from,vars)
   if event == false then
      this.event = nil
   end
   return this
end

-- Conditional form of m.derive to match m.newIf. Additionally takes a condition as the second argument that only sets the event if it is not false
--@param new string
--@param from string|Trigger|Event Strings will result in the old trigger being looked up in the table of registered triggers. Trying to derive a trigger from an event will either result in just creating a new trigger as normal or an error if the tied field is set because Event.__newindex does not track the registered functions in nearly the same way
--@param condition any
--@param event Event|Trigger?
--@param first function(self, ...)
--@param final function(self)? Unlike m.new and m.newIf, this does not support putting anything but a function or nil in this field
--@param vars any?
--@return Trigger
function m.deriveIf(name,from,condition,event,first,final,vars)
   if type(from) ~= 'Trigger' then
      error("Attempt to derive a trigger from a "..type(from)..' value')
   elseif not (from.event or event) then
      error("Attempt to conditionally create a trigger with no event to assign it to when the precondition is true")
   end
   vars = vars or {}
   if (type(condition) == 'function' and condition()) or condition then
      return m.derive(name,from,event,first,final,vars)
   end
   return m.derive(name,from,false,first,final,vars)
end

-- Create an alias for a trigger or event. Note that aliasing an event does not create a trigger. This is the only thing that can potentially cause events to exist in the trigger api, but is there is you really need that performance.
--@param name string
--@param from Event|Trigger
--@return Event|Trigger
function m.alias(name,from)
   name = name:upper()
   if type(from) == 'string' then
      from = triggersAPI[from]
   end
   if type(from) ~= 'Event' and type(from) ~= 'Trigger' then
      error('Attempt to create a trigger alias of '..type(from))
   end
   rawset(triggersAPI,name,from)
   return triggersAPI[name]
end

-- Get all registered triggers. This is to be congruent with EventsAPI
--@return TriggersAPI
function m.getTriggers()
   return triggersAPI
end

-- Internal function for registering a new function on a trigger in a way consistant with the semantics of setting an event to a function. It is definitively less performant than trigger:register though and does not offer the flexibility of setting the function's name.
--@param self TriggersAPI
--@param key string
--@param val function
--@return self
local function newTrigger(self,key,val)
   -- It is an error for the key here not to be a string. Furthermore it must be uppercased to be consistant with the event API
   key = string.upper(key)
   local this = triggersAPI[key]
   if this == nil then
      error("No trigger named "..key..' registered')
   elseif type(val) ~= 'function' then
      error("Can't register a non-function for trigger "..key)
   end
   return trigger.register(this,val)
end

--[[ Ephemeral triggers:
   These allow for scheduling one-shot code to run at at a later time using a parent event and removing the code from the event once it is ran
   A word of warning: These probably will give terrible error messages because of tail call elimination which is used to keep instructions down. Make sure the event or trigger exists
]]

-- Keep track of ephemeral triggers so we can avoid name collisions
local ephemerals = 0

-- Queue up a function to be ran the next time the given event or trigger is ran. This function will remove itself after it finishes.
--@param event Event|Trigger
--@param func function(...)
--@param name string?
function m.onNext(event,func,name)
   ephemerals=ephemerals+1
   if not name then
      name = 'ephemeral:'..client:intUUIDToString(client.generateUUID())
   end
   return event:register(function(...)
	 ephemerals=ephemerals-1
	 event:remove(name)
	 -- Keep this in tail call position
	 return func(...)
   end,name)
end

-- Queue up a list of functions to run on subsequent occurances of the given event
--@param event Event|Trigger
--@param funcs table<function(...)>
--@param name string?
function m.queueNext(event,funcs,name)
   ephemerals=ephemerals+1
   if not name then
      name = 'ephemeral:'..client:intUUIDToString(client.generateUUID())
   end
   local i,q = 1,#funcs
   -- Doing it such that the queue function unregisters itself one run after the last element helps make sure the instruction count doesn't slightly spike on the last invocation. Even if that is only about 2 instructions.
   return event:register(function(...)
	 if i > q then
	    ephemerals=ephemerals-1
	    event:remove(name)
	 else
	    local func = funcs[i]
	    i=i+1
	    return func(...)
	 end
   end,name)
end

-- Queue up a function to run the next time the event or trigger is called until it returns a truthy value. When it returns a truthy value the function will remove itself
--@param event Event|Trigger
--@param func function(...) returning a boolean
--@param ignoreNil boolean? if this is set, the function returning nil or not returning at all will not signal an error. This exists to prevent accidentally making very non-ephemeral ephemeral triggers
--@param name string?
function m.onNextUntil(event,func,ignoreNil,name)
   ephemerals=ephemerals+1
   if not name then
      name = 'ephemeral:'..client:intUUIDToString(client.generateUUID())
   end
   if not ignoreNil then
      return event:register(function(...)
	    local v = func(...)
	    if v == nil then
	       error('Missing return value from ephemeral trigger '..name)
	    end
	    if v then
	       ephemerals=ephemerals-1
	       event:remove(name)
	    end
      end,name)
   end
   return event:register(function(...)
	 if func(...) then
	    ephemerals=ephemerals-1
	    event:remove(name)
	 end
   end,name)
end

-- Queue up a function to be ran the next time during the given event, the given predicate returns true. Then automatically remove this function from the event. If withResult is true, the result of the predicate will be the first argument to the function
--@param event Event|Trigger
--@param pred function(...)
--@param withResult boolean?
--@param name string?
function m.whenNext(event,pred,func,withResult,name)
   ephemerals=ephemerals+1
   if not name then
      name = 'ephemeral:'..client:intUUIDToString(client.generateUUID())
   end
   if withResult then
      return event:register(function(...)
	    local p = pred(...)
	    if p then
	       ephemerals=ephemerals-1
	       event:remove(name)
	       return func(p,...)
	    end
      end,name)
   else
      return event:register(function(...)
	    local p = pred(...)
	    if p then
	       ephemerals=ephemerals-1
	       event:remove(name)
	       return func(...)
	    end
      end,name)
   end
end

-- Run this function for the next n instances of the event or trigger. The timer is passed as the first argument of the function and will run from 1 to n.
--@param n number
--@param event Event|Trigger
--@param func function(timer: number,...)
--@param name string?
function m.forTheNext(n,event,func,name)
   if not name then
      name = 'ephemeral:'..client:intUUIDToString(client.generateUUID())
   end
   local i = 0
   ephemerals=ephemerals+1
   return event:register(function(...)
	 i=i+1
	 if i < n then
	    return func(i,...)
	 end
	 ephemerals=ephemerals-1
	 event:remove(name)
	 return func(n,...)
   end,name)
end
   

-- Run the given function on the next time the event is called after the timer reaches zero
--@param event Event
--@param delay number
--@param func function(...)
--@param name string?
function m.onNextAfter(event,delay,func,name)
   ephemerals=ephemerals+1
   if not name then
      name = 'ephemeral:'..client:intUUIDToString(client.generateUUID())
   end
   return event:register(function(...)
	 if delay > 0 then
	    delay = delay-1
	    return
	 end
	 ephemerals=ephemerals-1
	 event:remove(name)
	 return func(...)
   end,name)
end

-- Get the amount of ephemeral functions being ran (created via m.onNext
--@return number
function m.ephemeralCount()
   return ephemerals
end

setmetatable(triggersAPI,{__newindex = newTrigger})
_m.__newindex = newTrigger

setmetatable(m,_m)

figuraMetatables.TriggersAPI = _m
figuraMetatables.TriggerAPI = trigger
--] =====]
return m--require('triggers.init')
