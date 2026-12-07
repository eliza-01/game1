-- generated. do not edit by hand.
return table.freeze({
	schemaVersion = 1,
	project = "game1",
	monsters = table.freeze({
		["gremlin"] = table.freeze({
			slug = "gremlin",
			speciesSlug = "gremlin",
			modelSlug = "gremlin_01",
			modelVariant = 1,
			nameEn = "Gremlin",
			nameRu = "Гремлин",
			status = "PUBLISHED",
			modelAssetId = "87741870449847",
			serverStoragePath = "ServerStorage.monsters.gremlin.model.gremlin_01",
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
		["mandragora"] = table.freeze({
			slug = "mandragora",
			speciesSlug = "mandragora",
			modelSlug = "mandragora_01",
			modelVariant = 1,
			nameEn = "Mandragora",
			nameRu = "Мандрагора",
			status = "PUBLISHED",
			modelAssetId = "109651600926851",
			serverStoragePath = "ServerStorage.monsters.mandragora.model.mandragora_01",
			skeletonSignature = "02f562a68ff7c89216ba5bd8408bc2618bebc79afcad99eadd89658a83556442",
			behavior = table.freeze({
				aggressive = false,
				aggroRadiusStuds = 16,
				riseFromGround = false,
				attackRadiusStuds = 3,
			}),
			stats = table.freeze({
				["MaxHP"] = 100,
				["Damage"] = 10,
				["AttackSpeed"] = 100,
				["RunSpeed"] = 50,
				["CritChance"] = 0,
			}),
			textures = table.freeze({
				["mandragora_01_64x64_atlas"] = table.freeze({
					assetId = "135100741696746",
					sha256 = "e3b9d072661cae89870a01cdc3ae6fa3a99ba5ddd3df25c2a24e530105e39c07",
				}),
				["shared_atlas_71"] = table.freeze({
					assetId = "82028913618222",
					sha256 = "36f836bb558cd32692a65f322a4b9718fef4d2d0eac26ffa1fe120fe5f7c39d1",
				}),
			}),
		}),
		["wooden_guardian"] = table.freeze({
			slug = "wooden_guardian",
			speciesSlug = "wooden_guardian",
			modelSlug = "wooden_guardian_01",
			modelVariant = 1,
			nameEn = "Wooden Guardian",
			nameRu = "Деревянный страж",
			status = "PUBLISHED",
			modelAssetId = "134697766203090",
			serverStoragePath = "ServerStorage.monsters.wooden_guardian.model.wooden_guardian_01",
			skeletonSignature = "162fb30e778949796c6c86ae783df017a91a6f28008ed73c52c95a1a43085ed4",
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
				["wooden_guardian_01_128x64_atlas"] = table.freeze({
					assetId = "133512610670109",
					sha256 = "93f8ea5d7463f62a6f44d629af68ddf87c12fa46a50b5cbb877a6fb19f7c9115",
				}),
			}),
		}),
	}),
})
