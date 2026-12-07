-- generated. do not edit by hand.
return table.freeze({
	schemaVersion = 1,
	project = "game1",
	npcs = table.freeze({
		["guard_02"] = table.freeze({
			slug = "guard_02",
			speciesSlug = "guard",
			modelSlug = "guard_02",
			modelVariant = 2,
			nameEn = "Guard",
			nameRu = "Охранник",
			status = "PUBLISHED",
			modelAssetId = "85467038493846",
			serverStoragePath = "ServerStorage.npcs.guard.model.guard_02",
			skeletonSignature = "79541ae8f29e13ecc54b3d091bf6882582e94e16a2a80610aef941f139b4a3f7",
			behavior = table.freeze({
				retaliateWhenAttacked = true,
				attackRadiusStuds = 10,
			}),
			stats = table.freeze({
				["MaxHP"] = 100,
				["Damage"] = 10,
				["AttackSpeed"] = 180,
				["RunSpeed"] = 200,
				["CritChance"] = 20,
			}),
			textures = table.freeze({
				["atlas"] = table.freeze({
					assetId = "121111101046810",
					sha256 = "5c9930aba1b78f18551c2df4d9c250d0a7d72eafa6ca72d0d856aec62124ed04",
				}),
			}),
		}),
		["warsmith"] = table.freeze({
			slug = "warsmith",
			speciesSlug = "warsmith",
			modelSlug = "warsmith_01",
			modelVariant = 1,
			nameEn = "Warsmith",
			nameRu = "Кузнец",
			status = "PUBLISHED",
			modelAssetId = "94000088091746",
			serverStoragePath = "ServerStorage.npcs.warsmith.model.warsmith_01",
			skeletonSignature = "f72cbdcfa8c465b044b58822eabafb11531387e0188b62cfd0ca9c34a90ec692",
			behavior = table.freeze({
				retaliateWhenAttacked = true,
				attackRadiusStuds = 10,
			}),
			stats = table.freeze({
				["MaxHP"] = 1000,
				["Damage"] = 10,
				["AttackSpeed"] = 200,
				["RunSpeed"] = 110,
				["CritChance"] = 20,
			}),
			textures = table.freeze({
				["warsmith_01_armature_color"] = table.freeze({
					assetId = "82960443952213",
					sha256 = "cd854af79dd67d0bddfd5400e43f734477176c3cd0893fbc9ae3957cdc903041",
				}),
			}),
		}),
		["guard_01"] = table.freeze({
			slug = "guard_01",
			speciesSlug = "guard",
			modelSlug = "guard_01",
			modelVariant = 1,
			nameEn = "Guard",
			nameRu = "Гвард",
			status = "PUBLISHED",
			modelAssetId = "102352964220583",
			serverStoragePath = "ServerStorage.npcs.guard.model.guard_01",
			skeletonSignature = "cd30e10f85635d9532b6223beeb86086030f09fe8d19daab9cc3c6b6f4cf8922",
			behavior = table.freeze({
				retaliateWhenAttacked = true,
				attackRadiusStuds = 10,
			}),
			stats = table.freeze({
				["MaxHP"] = 3000,
				["Damage"] = 10,
				["AttackSpeed"] = 300,
				["RunSpeed"] = 80,
				["CritChance"] = 20,
			}),
			textures = table.freeze({
				["helmet_guard_armature_color"] = table.freeze({
					assetId = "138600883246534",
					sha256 = "2d33b2d7e1ae367aa858938a1b5a8acb31844d2191bc035e70a17dba09a51cf6",
				}),
			}),
		}),
	}),
})
