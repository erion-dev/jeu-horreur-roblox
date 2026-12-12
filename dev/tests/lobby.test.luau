-- Salle d'attente (src/shared/Lobby.luau). Lancer : lune run dev/tests/lobby.test.luau
local Check = require("./lib/check")
local load = require("./lib/load")

local Config = load("src/shared/Config.luau")
local Lobby = load("src/shared/Lobby.luau")
local check, near = Check.check, Check.near
local A = Config.Attente

check("réglages cohérents", A.Compte > 0 and A.AttenteMax > A.Compte and A.Fondu <= A.Compte)

-- Avance le temps par pas de 0,2 s (comme LobbyService) ; rend la phase et l'heure.
local function run(lobby, t: number, seconds: number, ready: { boolean }): (string, number)
	local phase = lobby.phase
	local stop = t + seconds
	while t < stop - 1e-9 do
		t += 0.2
		phase = lobby:update(t, ready)
		if phase == "Partie" then
			break
		end
	end
	return phase, t
end

-- Personne n'a signé : on attend indéfiniment.
local l = Lobby.new(A)
local phase, t = run(l, 0, 300, { false, false })
check("personne n'a signé : on attend", phase == "Attente" and l.departAt == nil and l.forceAt == nil)
check("sans joueurs : on attend", l:update(t, {}) == "Attente")

-- Seul, il signe : départ après le compte à rebours.
l = Lobby.new(A)
check("signature : compte à rebours", l:update(10, { true }) == "Depart")
near("départ prévu", l.departAt :: number, 10 + A.Compte)
phase, t = run(l, 10, A.Compte + 1, { true })
check("seul : la partie part", phase == "Partie")
near("au bout du compte à rebours", t, 10 + A.Compte, 0.21)
check("une seule fois", l:update(t + 1, { true }) == "Partie")
l:reset()
check("reset : retour à l'attente", l.phase == "Attente" and l:update(t + 2, { false }) == "Attente")

-- À trois : il faut que tout le monde signe.
l = Lobby.new(A)
phase = l:update(0, { true, false, false })
check("un sur trois : on attend", phase == "Attente" and l.departAt == nil)
near("heure limite posée", l.forceAt :: number, A.AttenteMax)
phase = l:update(5, { true, true, true })
check("tous signés : compte à rebours", phase == "Depart")
-- Quelqu'un raye sa signature : le départ s'arrête.
phase = l:update(6, { true, false, true })
check("signature rayée : départ annulé", phase == "Attente" and l.departAt == nil)
-- Un nouveau joueur arrive pendant le compte à rebours.
l:update(7, { true, true, true })
phase = l:update(8, { true, true, true, false })
check("nouveau joueur : départ annulé", phase == "Attente")

-- Un joueur absent ne bloque pas les autres : départ à l'heure limite.
l = Lobby.new(A)
phase, t = run(l, 0, A.AttenteMax + 2, { true, false })
check("départ forcé", phase == "Partie")
near("à l'heure limite", t, A.AttenteMax, 0.21)
l = Lobby.new(A)
run(l, 0, A.AttenteMax - A.Compte + 0.5, { true, false })
check("forcé : compte à rebours affiché", l.phase == "Depart" and l.departAt == l.forceAt)
phase = l:update(A.AttenteMax - A.Compte + 1, { true, false })
check("forcé : il ne s'arrête plus", phase == "Depart")
phase = l:update(A.AttenteMax - A.Compte + 1.5, { false, false })
check("plus personne n'a signé : on attend", phase == "Attente" and l.forceAt == nil)

Check.finish("Salle d'attente")
