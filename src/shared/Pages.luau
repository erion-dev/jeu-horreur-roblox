--[[
	Les pages de l'internat (pages à collectionner, NoteService / NoteController) : l'histoire
	de Moui Barley et des anciens élèves, racontée en 8 pages éparpillées dans l'internat.
	Chaque joueur garde les pages qu'il a trouvées d'une partie à l'autre (DataStore) et
	peut les relire au parloir.

	Pages[n] = { Titre, Lieu, Texte, Signature? } ; le numéro n est celui de la page posée
	sur la carte (attribut « Numero » du modèle « Page », Builder:page dans Plan.furnish).
	Aucun require : le serveur, le client et les tests Lune s'en servent tels quels.
]]

export type Page = {
	Titre: string,
	Lieu: string,
	Texte: string,
	Signature: string?,
}

local Pages: { Page } = {
	{
		Titre = "Règlement du dortoir",
		Lieu = "Dortoir A",
		Texte = "Article 1. Extinction des feux à 21 h. Aucun élève ne quitte son lit.\n\n"
			.. "Article 2. M. Barley, le surveillant, fait sa ronde toute la nuit.\n\n"
			.. "Article 3. La cuisine et la chambre froide sont interdites aux élèves.\n\n"
			.. "Article 4. Toute faute est punie de retenue. Sans exception.\n\n"
			.. "(Au crayon, en bas de la page :) Il ne dort jamais.",
		Signature = "— Le directeur",
	},
	{
		Titre = "Page de cahier",
		Lieu = "Salle de retenue",
		Texte = "On l'appelle Moui parce qu'il ne dit que ça.\n\n"
			.. "Tu lui demandes à manger : « Moui... ». Tu lui demandes d'écrire à ta mère : "
			.. "« Moui... ». Et il ne fait rien.\n\n"
			.. "Quand il te trouve hors de ton lit, il le dit tout bas, juste derrière toi. "
			.. "« Moui. »\n\nAprès, c'est la cage.",
		Signature = "— Théo, 5e",
	},
	{
		Titre = "Lettre au surveillant",
		Lieu = "Bureau du directeur",
		Texte = "Monsieur Barley,\n\n"
			.. "Les parents de Lucien M. et d'Odile R. réclament des nouvelles. Je leur ai "
			.. "écrit que leurs enfants avaient fugué.\n\n"
			.. "Faites disparaître ces cages avant l'inspection de lundi, et cessez de priver "
			.. "les petits de repas.\n\nLa faim ne rend pas sage. Elle rend fou.",
		Signature = "— Le directeur",
	},
	{
		Titre = "Journal d'un élève",
		Lieu = "Dortoir C",
		Texte = "Quatrième jour de soupe claire.\n\n"
			.. "Barley garde la clé de la chambre froide à sa ceinture, avec celles des cages. "
			.. "Il dit que la faim rend sage.\n\n"
			.. "Cette nuit, Lucien est parti voler du pain. Je l'ai entendu courir dans le "
			.. "couloir. Puis plus rien.\n\nSon lit est toujours vide.",
		Signature = "— Paul",
	},
	{
		Titre = "Fiche de l'infirmerie",
		Lieu = "Infirmerie",
		Texte = "Patient : M. Barley, surveillant.\n"
			.. "Admis après la nuit de l'émeute. Très agité.\n\n"
			.. "Le garder sanglé. Sédatif toutes les 4 heures, masque à oxygène en continu.\n\n"
			.. "Il compte les lits dans son sommeil. Il connaît chaque prénom.\n\n"
			.. "Ne le laissez JAMAIS se réveiller seul.",
		Signature = "— Dr Vasseur",
	},
	{
		Titre = "Registre des sorties",
		Lieu = "Archives",
		Texte = "Lucien M., 11 ans : fugue.\nOdile R., 9 ans : fugue.\n"
			.. "Paul et Jean D., 12 ans : fugue.\nMarthe L., 10 ans : fugue.\n\n"
			.. "Toujours la même écriture. Toujours une nuit d'orage.\n\n"
			.. "Aucun n'est jamais rentré chez lui.",
	},
	{
		Titre = "Prière",
		Lieu = "Chapelle",
		Texte = "Mon Dieu, faites qu'il y ait encore de l'orage cette nuit.\n\n"
			.. "Quand le tonnerre gronde, il n'entend pas nos pas. Et quand l'éclair passe, "
			.. "on le voit au bout du couloir avant qu'il nous voie.\n\n"
			.. "Faites qu'il ne trouve pas Marthe. Elle est cachée là-haut, sous le toit.",
		Signature = "— Odile",
	},
	{
		Titre = "Dernière page",
		Lieu = "Grenier",
		Texte = "Si tu lis ça, c'est que tu as faim, toi aussi.\n\n"
			.. "Il entend tout : marche accroupi, retiens ton souffle dans les placards. Les "
			.. "portes l'arrêtent un moment. Sa clé change de place chaque nuit.\n\n"
			.. "Prends à manger et sauve-toi par la grande porte.\n\n"
			.. "Moi, je reste ici. Je ne peux plus descendre.",
		Signature = "— Marthe",
	},
}

return Pages
