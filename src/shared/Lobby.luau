--[[
	Salle d'attente (le parloir) : quand la partie part-elle ? Module pur, sans require ni
	service : LobbyService (serveur) s'en sert, dev/tests/lobby.test.luau le teste avec Lune.

	  local lobby = Lobby.new(Config.Attente)
	  lobby:update(maintenant, { prêt1, prêt2, ... }) → "Attente", "Depart" ou "Partie"
	  lobby.departAt  : heure du départ (compte à rebours en cours), sinon nil
	  lobby.forceAt   : heure où la partie part même si tout le monde n'a pas signé, sinon nil
	  lobby:reset()   : retour au parloir (nouvelle attente)

	Règles :
	  - personne n'a signé : on attend ;
	  - tout le monde a signé : compte à rebours de `Compte` secondes ; si quelqu'un raye sa
	    signature ou qu'un nouveau joueur arrive, il s'arrête ;
	  - dès la première signature, la partie part au plus tard `AttenteMax` secondes après
	    (un joueur absent ne bloque pas les autres) : le compte à rebours ne s'arrête plus,
	    sauf si plus personne n'a signé ;
	  - à la fin du compte à rebours : « Partie » (une seule fois, jusqu'au prochain reset).
]]

local Lobby = {}
Lobby.__index = Lobby

export type Config = { Compte: number, AttenteMax: number }

export type Lobby = typeof(setmetatable(
	{} :: { config: Config, phase: string, departAt: number?, forceAt: number? },
	Lobby
))

function Lobby.new(config: Config): Lobby
	local self = setmetatable({ config = config, phase = "Attente", departAt = nil, forceAt = nil }, Lobby)
	return self
end

function Lobby.reset(self: Lobby)
	self.phase = "Attente"
	self.departAt = nil
	self.forceAt = nil
end

function Lobby.update(self: Lobby, now: number, ready: { boolean }): string
	if self.phase == "Partie" then
		return self.phase
	end
	local count = 0
	for _, r in ready do
		if r then
			count += 1
		end
	end
	if count == 0 then
		self.departAt, self.forceAt = nil, nil
		self.phase = "Attente"
		return self.phase
	end
	if not self.forceAt then
		self.forceAt = now + self.config.AttenteMax
	end
	local forced = now >= (self.forceAt :: number) - self.config.Compte
	if count == #ready or forced then
		if not self.departAt then
			-- Forcé : le départ tombe à l'heure limite (le compte à rebours s'y termine).
			self.departAt = if count == #ready then now + self.config.Compte else self.forceAt
		end
	else
		self.departAt = nil
	end
	if self.departAt and now >= self.departAt then
		self.phase = "Partie"
		self.departAt = nil
		self.forceAt = nil
	else
		self.phase = if self.departAt then "Depart" else "Attente"
	end
	return self.phase
end

return Lobby
