-- Temporary session-only inventory, not production ownership or persistence.
return table.freeze({
    Enabled = true,
    InventorySlots = 9,
    HotbarSlots = 10,
    StarterTypes = table.freeze({"dagger", "sword", "bigsword", "bow", "axe"}),
    StubLetters = table.freeze({dagger = "d", sword = "s", bigsword = "B", bow = "b", axe = "a"}),
})
