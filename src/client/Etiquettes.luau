--[[
	Objets étiquetés (CollectionService), sans jamais fouiller la carte : chercher dans ses vingt
	mille objets fige l'image un instant.

	  Etiquettes.first("Moui") → le premier objet étiqueté (ou nil), tenu à jour tout seul : on peut
	    l'appeler à chaque image ;
	  Etiquettes.watch(étiquette, arrivé, parti?, parImage?) → `arrivé` pour chaque objet, présent
	    ou à venir ; avec `parImage`, seulement tant d'objets par image (préparer cent halos d'un
	    coup se verrait).
]]

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local Etiquettes = {}

local lists: { [string]: { Instance } } = {}

function Etiquettes.watch(tag: string, added: (Instance) -> (), removed: ((Instance) -> ())?, perFrame: number?)
	local queue: { Instance } = {}
	local head = 1
	local running = false
	local function run()
		while head <= #queue do
			for _ = 1, perFrame or 1 do
				local instance = queue[head]
				if not instance then
					break
				end
				head += 1
				if instance.Parent then
					added(instance)
				end
			end
			RunService.Heartbeat:Wait()
		end
		table.clear(queue)
		head = 1
		running = false
	end
	local seen: { [Instance]: boolean } = {}
	local function arrive(instance: Instance)
		if seen[instance] then
			return
		end
		seen[instance] = true
		if not perFrame then
			added(instance)
			return
		end
		table.insert(queue, instance)
		if not running then
			running = true
			task.defer(run)
		end
	end
	CollectionService:GetInstanceAddedSignal(tag):Connect(arrive)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(function(instance)
		seen[instance] = nil
		if removed then
			removed(instance)
		end
	end)
	for _, instance in CollectionService:GetTagged(tag) do
		arrive(instance)
	end
end

function Etiquettes.first(tag: string): Instance?
	local list = lists[tag]
	if not list then
		local new: { Instance } = {}
		lists[tag] = new
		Etiquettes.watch(tag, function(instance)
			table.insert(new, instance)
		end, function(instance)
			local at = table.find(new, instance)
			if at then
				table.remove(new, at)
			end
		end)
		list = new
	end
	return (list :: { Instance })[1]
end

return Etiquettes
