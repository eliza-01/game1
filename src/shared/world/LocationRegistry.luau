-- generated from assets/manifests/locations.json. do not edit by hand.
-- client-readable polygon location registry.
local HttpService = game:GetService("HttpService")

local data = HttpService:JSONDecode([==[{"project":"game1","records":[],"schemaVersion":1,"sourceDigest":"4f53cda18c2baa0c0354bb5f9a3ecbe5ed12ab4d8e11ba873c2f11161202b945"}]==])

return table.freeze(data)
