-- generated from assets/manifests/locations.json. do not edit by hand.
-- client-readable volumetric zone registry.
local HttpService = game:GetService("HttpService")

local data = HttpService:JSONDecode([==[{"project":"game1","records":[{"locationId":"location-5f0d3cdad961439cb9791a4e4379c849","name":"Main Square","parts":[{"shape":"Block","size":[340.58636474609375,52.52836227416992,264.5541076660156],"worldCFrame":[355.80023193359375,-37.094444274902344,-259.255615234375,0.7507504224777222,0.0,-0.6605860590934753,0.0,1.0,0.0,0.6605860590934753,0.0,0.7507504224777222]}],"placeId":0}],"schemaVersion":2,"sourceDigest":"79bde281919e3306d7791b0fadc925abf8fe6bbbf6b3ca2de3069fbe6d5c7cc8"}]==])

return table.freeze(data)
