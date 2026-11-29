-- Standalone deterministic regression. Run with Luau CLI from game1 root:
-- luau system/verify/house_elevator_floor_m485.luau
local Policy = require("../../src/shared/world/HouseElevatorPolicy")
local present = {[1] = true, [2] = true, [3] = true}
for current = 1, 3 do
    for _, route in Policy.Options(current, present) do
        assert(route.destination ~= current)
    end
end
assert(Policy.Resolve(1, "F", present) == nil)
assert(Policy.Resolve(2, "F", present).destination == 1)
assert(Policy.Resolve(3, "F", present).destination == 2)
assert(Policy.Resolve(2, "E", {[1] = true, [2] = true}).destination == 1)
print("M485 elevator floor policy: OK")
