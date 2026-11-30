local ModuleHandler = require("../ModuleHandler")

local Profiles = ModuleHandler:AddModule("VmProfiles")

-- A VM mode names a profile, and a profile is a module that supplies its own
-- serializer, handler bodies and runtime. Everything the two VMs share lives in
-- the payload format and the orchestrator; everything they do not share is a
-- different module here rather than a boolean in the shared code.
local ProfileLoaders = {
	Bastion = function(): table
		return require("./Profiles/Bastion")
	end,
	Fox = function(): table
		return require("./Profiles/Fox")
	end,
}

local Loaded = {}

function Profiles.Get(Name: string): table?
	local Loader = ProfileLoaders[Name]
	if Loader == nil then
		return nil
	end
	local Profile = Loaded[Name]
	if Profile == nil then
		Profile = Loader()
		Loaded[Name] = Profile
	end
	return Profile
end

-- Resolves the profile for a mode or profile name. An unknown name is not an
-- error: `Config:GetVmMode` already falls back to `VmModes.Default`, so a bad value
-- can never fail a run. A mode whose `Profile` names no module is a broken
-- Config.json, and that is worth failing loudly on.
function Profiles.Resolve(Name: string?): table
	local Direct = Name ~= nil and Profiles.Get(Name) or nil
	if Direct ~= nil then
		return Direct
	end
	local Config = ModuleHandler:GetModule("Config")
	local VmMode = Config:GetVmMode(Name)
	local Profile = Profiles.Get(VmMode.Profile)
	if Profile == nil then
		error("VmProfiles: mode " .. tostring(Name) .. " names unknown profile " .. tostring(VmMode.Profile))
	end
	return Profile
end

function Profiles.List(): {string}
	return { "Bastion", "Fox" }
end

return Profiles
