-- generated. do not edit by hand.
return table.freeze({
	schemaVersion = 1,
	project = "game1",
	monsters = table.freeze({
		["gremlin"] = table.freeze({
			slug = "gremlin",
			nameEn = "Gremlin",
			nameRu = "Гремлин",
			status = "PUBLISHED",
			modelAssetId = "87741870449847",
			serverStoragePath = "ServerStorage.monsters.gremlin.model.gremlin",
			skeletonSignature = "0b019afea76580de533c3d0c986c3a87b50ce925b2267c31af65818be2b24185",
			behavior = table.freeze({
				aggressive = true,
				aggroRadiusStuds = 32,
				riseFromGround = true,
				attackRadiusStuds = 10,
			}),
			stats = table.freeze({
				["MaxHP"] = 100,
				["Damage"] = 10,
				["AttackSpeed"] = 100,
				["RunSpeed"] = 50,
				["CritChance"] = 20,
			}),
			textures = table.freeze({
				["gremlin_014_atlas"] = table.freeze({
					assetId = "87088583798417",
					sha256 = "84089adfaf884f69a32918883ffe6ec27df86182d852acaec0c1b6ab77ab2c57",
				}),
			}),
		}),
		["wooden_guardian"] = table.freeze({
			slug = "wooden_guardian",
			nameEn = "Wooden Guardian",
			nameRu = "Деревянный страж",
			status = "PUBLISHED",
			modelAssetId = "134697766203090",
			serverStoragePath = "ServerStorage.monsters.wooden_guardian.model.wooden_guardian",
			skeletonSignature = "e292240d66d0cb7df28996b07825f831ea3e4e4850c0fc56ae5a5c57daf37709",
			behavior = table.freeze({
				aggressive = false,
				aggroRadiusStuds = 16,
				riseFromGround = false,
				attackRadiusStuds = 30,
			}),
			stats = table.freeze({
				["MaxHP"] = 100,
				["Damage"] = 10,
				["AttackSpeed"] = 100,
				["RunSpeed"] = 50,
				["CritChance"] = 0,
			}),
			textures = table.freeze({
			}),
		}),
	}),
})
